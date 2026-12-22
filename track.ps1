# ===========================================================================
#  Personal device tracker  -  anti-theft heartbeat for YOUR OWN laptop
#  When online it: (1) pings the silence alarm so it knows the device is alive,
#  and (2) reports location, Wi-Fi, public IP and battery to Telegram + email.
#  Reads all settings/secrets from config.json next to this file.
#
#  Reporting cadence (the heartbeat itself always goes out every run):
#    normal mode : Telegram/email report every normalReportHours  (default 12)
#    panic mode  : Telegram/email report every panicReportMinutes (default 15)
#  Panic mode is a switch held by the silence alarm (flip it from the Device
#  Grid). A report is also sent the moment the mode changes.
#  Run with -Force to send a report right now regardless.
# ===========================================================================
param([switch]$Force)

$ErrorActionPreference = 'SilentlyContinue'

# --- Load config -----------------------------------------------------------
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$cfgPath   = Join-Path $scriptDir 'config.json'
if (-not (Test-Path $cfgPath)) { exit }
$cfg = Get-Content $cfgPath -Raw | ConvertFrom-Json

$stateDir = Join-Path $scriptDir 'state'
if (-not (Test-Path $stateDir)) { New-Item -ItemType Directory -Path $stateDir | Out-Null }
$modeFile = Join-Path $stateDir 'mode.txt'
$lastFile = Join-Path $stateDir 'last_report.txt'

$normalHours = 12; if ($cfg.normalReportHours)  { $normalHours = [double]$cfg.normalReportHours }
$panicMins   = 15; if ($cfg.panicReportMinutes) { $panicMins   = [double]$cfg.panicReportMinutes }

$prevMode = 'normal'
if (Test-Path $modeFile) { $t = (Get-Content $modeFile -Raw); if ($t) { $prevMode = $t.Trim() } }
$mode = $prevMode    # if the silence alarm can't be reached, keep the last known mode

# --- Wait for internet (up to 5 min) ---------------------------------------
function Test-Online {
    try {
        Invoke-WebRequest -Uri 'https://www.google.com/generate_204' `
            -UseBasicParsing -TimeoutSec 10 | Out-Null
        return $true
    } catch { return $false }
}
$tries = 0
while (-not (Test-Online)) {
    if ($tries -ge 30) { exit }   # give up after ~5 min; next run tries again
    Start-Sleep -Seconds 10
    $tries++
}

$hostname = $env:COMPUTERNAME
$hbAuth   = "device=$([uri]::EscapeDataString($hostname))&key=$([uri]::EscapeDataString([string]$cfg.heartbeatKey))"

# --- Heartbeat to the silence alarm (do this first, it is the critical one) -
#     The reply also says whether panic mode is on for this device.
if ($cfg.heartbeatUrl -and $cfg.heartbeatUrl.Trim().Length -gt 0) {
    try {
        $r = Invoke-RestMethod -Uri "$($cfg.heartbeatUrl)?$hbAuth" -TimeoutSec 15
        if ($r -is [string]) { $r = $r | ConvertFrom-Json }
        if ($r -and $r.ok) { $mode = if ($r.panic) { 'panic' } else { 'normal' } }
    } catch {}
}

# --- Gather basic facts ----------------------------------------------------
$now = Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'

$ssid = ''
try {
    $iface = netsh wlan show interfaces
    $m = $iface | Select-String '^\s*SSID\s*:\s*(.+)$'
    if ($m) { $ssid = $m.Matches[0].Groups[1].Value.Trim() }
} catch {}

$battery = ''
try {
    $b = (Get-CimInstance Win32_Battery -ErrorAction Stop).EstimatedChargeRemaining
    if ($b) { $battery = "$b%" }
} catch {}

# --- Location --------------------------------------------------------------
#  1. Windows Location fix from the helper task in the signed-in user's session
#  2. Windows Location asked directly from here (usually denied for SYSTEM)
#  3. Google geolocation, only if a key is configured
#  4. ipapi.co public-IP lookup (city-level): works before anyone signs in
$fixFile = Join-Path $scriptDir 'location\fix.json'
$fixTask = 'SystemLocationFix'

# Turn JSON into a trusted fix, or $null. fix.json is writable by a normal user
# and we run as SYSTEM, so accept nothing from it except in-range numbers.
function ConvertTo-Fix([string]$json, [int]$maxAgeSec) {
    try {
        if (-not $json -or $json.Length -gt 2000) { return $null }
        $f = $json | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $f.lat -or $null -eq $f.lon -or $null -eq $f.accuracy -or $null -eq $f.time) { return $null }
        $fLat = [double]$f.lat; $fLon = [double]$f.lon; $fAcc = [double]$f.accuracy
        $age = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$f.time
        if (-not ($fLat -ge -90 -and $fLat -le 90 -and $fLon -ge -180 -and $fLon -le 180)) { return $null }
        if ($age -gt $maxAgeSec -or $age -lt -120) { return $null }
        # Windows can itself fall back to IP or a preset place: no better than ipapi.
        if (@('WiFi','Satellite','Cellular') -notcontains [string]$f.source) { return $null }
        if (-not ($fAcc -gt 0 -and $fAcc -le 5000)) { return $null }
        return @{ lat = $fLat; lon = $fLon; accuracy = [int]$fAcc; source = [string]$f.source }
    } catch { return $null }
}
function Read-Fix([int]$maxAgeSec) {
    if (-not (Test-Path $fixFile)) { return $null }
    return ConvertTo-Fix ([string](Get-Content $fixFile -Raw)) $maxAgeSec
}

function Get-UserSessionFix {
    $fix = Read-Fix 120
    if ($fix) { return $fix }
    # Ask the helper for a fresh one. With nobody signed in it never starts.
    try {
        Start-ScheduledTask -TaskName $fixTask -ErrorAction Stop
        for ($i = 0; $i -lt 35; $i++) {
            Start-Sleep -Seconds 1
            $fix = Read-Fix 120
            if ($fix) { return $fix }
            if ($i -ge 3 -and (Get-ScheduledTask -TaskName $fixTask).State -ne 'Running') { break }
        }
    } catch {}
    return Read-Fix 600    # slightly old still beats city-level
}

# Separate process with a hard time limit, so a stuck location call can never
# hold up the check-in.
function Get-DirectFix {
    $p = $null
    try {
        $si = New-Object System.Diagnostics.ProcessStartInfo
        $si.FileName  = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        $si.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$(Join-Path $scriptDir 'getlocation.ps1')`" -TimeoutSec 10"
        $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.RedirectStandardOutput = $true
        $p = [System.Diagnostics.Process]::Start($si)
        if (-not $p.WaitForExit(20000)) { $p.Kill(); return $null }
        return ConvertTo-Fix $p.StandardOutput.ReadToEnd() 120
    } catch { return $null }
}

$lat = $null; $lon = $null; $accuracy = $null
$city = ''; $region = ''; $country = ''; $pubip = ''

try {
    # ipapi.co answers 403 to PowerShell's default User-Agent, so send a plain one.
    $ipinfo = Invoke-RestMethod -Uri 'https://ipapi.co/json/' -TimeoutSec 15 -UserAgent 'sysreport/1.0'
    $pubip = $ipinfo.ip; $city = $ipinfo.city; $region = $ipinfo.region
    $country = $ipinfo.country_name; $lat = $ipinfo.latitude; $lon = $ipinfo.longitude
    $accuracy = 'city-level'
} catch {}
$ipLat = $lat; $ipLon = $lon
$locSource = if ($lat -and $lon) { 'ip' } else { 'none' }

$via = 'user session'
$fix = Get-UserSessionFix
if (-not $fix) { $via = 'direct'; $fix = Get-DirectFix }
if ($fix) {
    $lat = $fix.lat; $lon = $fix.lon
    $accuracy  = "~$($fix.accuracy) m (Windows, $($fix.source))"
    $locSource = "windows/$($fix.source) via $via"
}

if (-not $fix -and $cfg.googleApiKey -and $cfg.googleApiKey.Trim().Length -gt 0) {
    try {
        $aps = @(); $cur = $null
        foreach ($line in (netsh wlan show networks mode=bssid)) {
            if ($line -match 'BSSID\s+\d+\s*:\s*([0-9A-Fa-f:]{17})') { $cur = $Matches[1] }
            elseif ($line -match 'Signal\s*:\s*(\d+)%' -and $cur) {
                $dbm = [int](([int]$Matches[1] / 2) - 100)
                $aps += @{ macAddress = $cur; signalStrength = $dbm }; $cur = $null
            }
        }
        if ($aps.Count -ge 2) {
            $body = @{ considerIp = $true; wifiAccessPoints = $aps } | ConvertTo-Json -Depth 5
            $url  = "https://www.googleapis.com/geolocation/v1/geolocate?key=$($cfg.googleApiKey)"
            $g = Invoke-RestMethod -Uri $url -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 15
            if ($g.location) { $lat = $g.location.lat; $lon = $g.location.lng; $accuracy = "~$([int]$g.accuracy) m"; $locSource = 'google' }
        }
    } catch {}
}

# Record which source won, for troubleshooting.
[ordered]@{
    time = (Get-Date).ToString('o'); source = $locSource; accuracy = $accuracy
    lat = $lat; lon = $lon; ipLat = $ipLat; ipLon = $ipLon
} | ConvertTo-Json | Set-Content (Join-Path $stateDir 'last_location.json')

# --- Rich heartbeat: send location/battery/Wi-Fi to the grid ---------------
if ($cfg.heartbeatUrl -and $cfg.heartbeatUrl.Trim().Length -gt 0) {
    try {
        $q = $hbAuth
        if ($lat -and $lon) { $q += "&lat=$lat&lon=$lon" }
        $q += "&batt=$([uri]::EscapeDataString([string]$battery))"
        $q += "&wifi=$([uri]::EscapeDataString([string]$ssid))"
        $q += "&city=$([uri]::EscapeDataString([string]$city))"
        Invoke-WebRequest -Uri "$($cfg.heartbeatUrl)?$q" -UseBasicParsing -TimeoutSec 15 | Out-Null
    } catch {}
}

# --- Is a Telegram/email report due? ---------------------------------------
$modeChanged = ($mode -ne $prevMode)
$last = [datetime]::MinValue
if (Test-Path $lastFile) {
    try { $last = [datetime]::Parse((Get-Content $lastFile -Raw).Trim(), $null, 'RoundtripKind') } catch {}
}
# Small tolerance so a 5-minute schedule doesn't slip a whole extra cycle.
if ($mode -eq 'panic') { $interval = [timespan]::FromMinutes([math]::Max(1, $panicMins - 1)) }
else                   { $interval = [timespan]::FromHours($normalHours) - [timespan]::FromMinutes(5) }
$due = $Force -or $modeChanged -or (((Get-Date) - $last) -ge $interval)
if (-not $due) { exit }

# --- Build and send the report ---------------------------------------------
$maplink = ''
if ($lat -and $lon) { $maplink = "https://maps.google.com/?q=$lat,$lon" }

if ($mode -eq 'panic') {
    $tag  = "[PANIC MODE - reporting every $panicMins min]"
    $note = "`nPanic mode is ON. Turn it off from the Device Grid when the device is safe."
    $subj = "PANIC: $hostname"
} elseif ($modeChanged) {
    $tag  = "[STAND DOWN - back to every $normalHours h]"
    $note = "`nPanic mode is OFF."
    $subj = "Stand down: $hostname"
} else {
    $tag  = "[DEVICE CHECK-IN]"
    $note = ''
    $subj = "Check-in: $hostname"
}

$msg = @"
$tag $hostname
Time:      $now
Wi-Fi:     $ssid
Battery:   $battery
Location:  $city, $region, $country
Accuracy:  $accuracy
Map:       $maplink
Public IP: $pubip$note
"@

$sent = $false

if ($cfg.telegramToken -and $cfg.telegramChatId) {
    try {
        Invoke-RestMethod -Uri "https://api.telegram.org/bot$($cfg.telegramToken)/sendMessage" `
            -Method Post -Body @{ chat_id = $cfg.telegramChatId; text = $msg } -TimeoutSec 15 -ErrorAction Stop | Out-Null
        $sent = $true
    } catch {}
}

if ($cfg.emailFrom -and $cfg.emailTo -and $cfg.emailPassword) {
    try {
        $sec  = ConvertTo-SecureString $cfg.emailPassword -AsPlainText -Force
        $cred = New-Object System.Management.Automation.PSCredential($cfg.emailFrom, $sec)
        Send-MailMessage -From $cfg.emailFrom -To $cfg.emailTo `
            -Subject "$subj  ($city, $country)" `
            -Body $msg -SmtpServer 'smtp.gmail.com' -Port 587 -UseSsl -Credential $cred `
            -ErrorAction Stop
        $sent = $true
    } catch {}
}

# Only record the report (and the new mode) if something actually got through,
# so a failed send is retried on the next run instead of silently skipped.
if ($sent) {
    Set-Content -Path $lastFile -Value (Get-Date).ToString('o')
    Set-Content -Path $modeFile -Value $mode
} elseif (-not $modeChanged) {
    Set-Content -Path $modeFile -Value $mode
}
