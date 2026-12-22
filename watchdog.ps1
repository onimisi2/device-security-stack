# ===========================================================================
#  watchdog.ps1  -  personal intrusion detector for YOUR OWN laptop
#  Alerts you (via the same Telegram + email set up in config.json) about:
#    - failed login attempts
#    - new user accounts
#    - remote desktop logins
#    - successful interactive logins, but ONLY while panic mode is on
#    - new auto-start programs
#    - changes to folders/files you choose to watch
#  Runs on a schedule. First run quietly records a baseline; later runs
#  compare against it and alert only on what is new.
#  Run it as SYSTEM (the installer does this) so it can read the security log.
# ===========================================================================

$ErrorActionPreference = 'SilentlyContinue'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$cfgPath   = Join-Path $scriptDir 'config.json'
$stateDir  = Join-Path $scriptDir 'state'
if (-not (Test-Path $cfgPath)) { exit }
if (-not (Test-Path $stateDir)) { New-Item -ItemType Directory -Path $stateDir | Out-Null }
$cfg = Get-Content $cfgPath -Raw | ConvertFrom-Json

$hostname = $env:COMPUTERNAME

# --- Alert sender (Telegram + email) ---------------------------------------
function Send-Alert([string]$text) {
    $full = "[SECURITY ALERT] $hostname`n$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`n`n$text"
    if ($cfg.telegramToken -and $cfg.telegramChatId) {
        try {
            Invoke-RestMethod -Uri "https://api.telegram.org/bot$($cfg.telegramToken)/sendMessage" `
                -Method Post -Body @{ chat_id = $cfg.telegramChatId; text = $full } -TimeoutSec 15 | Out-Null
        } catch {}
    }
    if ($cfg.emailFrom -and $cfg.emailTo -and $cfg.emailPassword) {
        try {
            $sec  = ConvertTo-SecureString $cfg.emailPassword -AsPlainText -Force
            $cred = New-Object System.Management.Automation.PSCredential($cfg.emailFrom, $sec)
            Send-MailMessage -From $cfg.emailFrom -To $cfg.emailTo -Subject "Security alert: $hostname" `
                -Body $full -SmtpServer 'smtp.gmail.com' -Port 587 -UseSsl -Credential $cred
        } catch {}
    }
}

# ===========================================================================
#  1) Security log events
# ===========================================================================
$lastFile = Join-Path $stateDir 'last_event.txt'
$now = Get-Date
if (Test-Path $lastFile) {
    $lastRun = [DateTime]::Parse((Get-Content $lastFile -Raw).Trim())
} else {
    # First run: start the clock now, don't scan history.
    $lastRun = $now
}

# Panic mode (device reported missing) is written by track.ps1 from the silence
# alarm every 5 minutes. Only then do successful logons raise an alert, so
# normal daily sign-ins stay quiet.
$panic = $false
$modeFile = Join-Path $stateDir 'mode.txt'
if (Test-Path $modeFile) { $panic = ((Get-Content $modeFile -Raw) -match 'panic') }
# 2 = at the keyboard, 7 = unlocking a locked screen, 11 = cached (offline) sign-in
$interactiveTypes = @{ '2' = 'sign-in at the keyboard'; '7' = 'screen unlock'; '11' = 'offline (cached) sign-in' }
$seenLogons = @{}

try {
    $events = Get-WinEvent -FilterHashtable @{
        LogName = 'Security'; Id = @(4625, 4720, 4624); StartTime = $lastRun
    } -ErrorAction SilentlyContinue

    foreach ($e in $events) {
        $x = [xml]$e.ToXml()
        $d = @{}
        foreach ($item in $x.Event.EventData.Data) { $d[$item.Name] = $item.'#text' }
        switch ($e.Id) {
            4625 { Send-Alert "Failed login attempt.`nAccount tried: $($d['TargetUserName'])`nFrom address: $($d['IpAddress'])" }
            4720 { Send-Alert "NEW USER ACCOUNT created: $($d['TargetUserName'])`nThis is a strong sign of tampering if you didn't do it." }
            4624 {
                $lt = [string]$d['LogonType']
                if ($lt -eq '10') { Send-Alert "Remote desktop login.`nAccount: $($d['TargetUserName'])`nFrom address: $($d['IpAddress'])" }
                elseif ($panic -and $interactiveTypes.ContainsKey($lt) -and ([string]$d['TargetUserSid']) -like 'S-1-5-21-*') {
                    # Real user accounts only (skips DWM-/UMFD- system logons); one alert
                    # per account+type per run (admin sign-ins log two linked events).
                    $k = "$($d['TargetUserSid'])|$lt"
                    if (-not $seenLogons.ContainsKey($k)) {
                        $seenLogons[$k] = $true
                        Send-Alert "SUCCESSFUL LOGIN while PANIC MODE is on.`nAccount: $($d['TargetDomainName'])\$($d['TargetUserName'])`nType: $($interactiveTypes[$lt])`nTime: $($e.TimeCreated)`nSomeone is using the device you reported missing."
                    }
                }
            }
        }
    }
} catch {}
Set-Content -Path $lastFile -Value $now.ToString('o')

# ===========================================================================
#  2) Auto-start programs (persistence spots malware loves)
# ===========================================================================
function Get-Autoruns {
    $items = @()
    $hklm = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce'
    )
    foreach ($k in $hklm) {
        if (Test-Path $k) {
            $p = Get-ItemProperty $k
            foreach ($n in $p.PSObject.Properties.Name) {
                if ($n -notmatch '^PS') { $items += "$k :: $n = $($p.$n)" }
            }
        }
    }
    # Per-user Run keys (works even when running as SYSTEM)
    Get-ChildItem 'Registry::HKEY_USERS' | Where-Object { $_.Name -match 'S-1-5-21' -and $_.Name -notmatch '_Classes$' } | ForEach-Object {
        $rk = "$($_.PSPath)\Software\Microsoft\Windows\CurrentVersion\Run"
        if (Test-Path $rk) {
            $p = Get-ItemProperty $rk
            foreach ($n in $p.PSObject.Properties.Name) {
                if ($n -notmatch '^PS') { $items += "userRun :: $n = $($p.$n)" }
            }
        }
    }
    # Startup folders for all users
    Get-ChildItem 'C:\Users\*\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup\*' -File |
        ForEach-Object { $items += "startup :: $($_.Name)" }
    Get-ChildItem 'C:\ProgramData\Microsoft\Windows\Start Menu\Programs\Startup\*' -File |
        ForEach-Object { $items += "startup(all) :: $($_.Name)" }
    return @($items | Sort-Object -Unique)
}

# The baseline is CUMULATIVE: once an entry has been seen it is remembered for
# good. Running as SYSTEM, per-user Run keys are only visible while that user's
# profile is loaded, so entries come and go from view; overwriting the baseline
# with just the current run would re-alert them every time they reappear.
# Trade-off: an entry removed and later re-added with the SAME name and command
# will not alert again. Delete state\autoruns.json to re-learn from scratch.
$autoFile = Join-Path $stateDir 'autoruns.json'
$current  = @(Get-Autoruns)
if (Test-Path $autoFile) {
    # ForEach-Object unrolls the array: in Windows PowerShell 5.1 ConvertFrom-Json
    # emits a JSON array as ONE object, which made every entry look "new".
    $baseline = @(Get-Content $autoFile -Raw | ConvertFrom-Json | ForEach-Object { $_ })
    $new = @($current | Where-Object { $_ -notin $baseline })
    foreach ($entry in $new) { Send-Alert "New auto-start program detected:`n$entry" }
    $known = @(@($baseline) + $new | Sort-Object -Unique)      # union: old + new
} else {
    $known = $current                                         # first run: silent baseline
}
# -InputObject keeps a one-item or empty list as a JSON array.
ConvertTo-Json -InputObject @($known) | Set-Content $autoFile

# ===========================================================================
#  3) File integrity on folders you choose (config.watchPaths)
# ===========================================================================
if ($cfg.watchPaths -and $cfg.watchPaths.Count -gt 0) {
    function Get-Hashes($paths) {
        $set = @()
        foreach ($p in $paths) {
            if (Test-Path $p) {
                Get-ChildItem $p -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
                    try { $set += "$($_.FullName)|$((Get-FileHash $_.FullName -Algorithm SHA256).Hash)" } catch {}
                }
            }
        }
        return @($set | Sort-Object)
    }
    $fileState = Join-Path $stateDir 'filehashes.json'
    $cur = Get-Hashes $cfg.watchPaths
    if (Test-Path $fileState) {
        $base = @(Get-Content $fileState -Raw | ConvertFrom-Json | ForEach-Object { $_ })
        $added   = $cur  | Where-Object { $_ -notin $base }
        $removed = $base | Where-Object { $_ -notin $cur }
        $addedPaths   = $added   | ForEach-Object { ($_ -split '\|')[0] }
        $removedPaths = $removed | ForEach-Object { ($_ -split '\|')[0] }
        $changed = $addedPaths | Where-Object { $_ -in $removedPaths }
        $brandNew = $addedPaths | Where-Object { $_ -notin $removedPaths }
        $deleted  = $removedPaths | Where-Object { $_ -notin $addedPaths }
        foreach ($f in $changed)  { Send-Alert "Watched file CHANGED:`n$f" }
        foreach ($f in $brandNew) { Send-Alert "New file in watched folder:`n$f" }
        foreach ($f in $deleted)  { Send-Alert "Watched file DELETED:`n$f" }
    }
    $cur | ConvertTo-Json | Set-Content $fileState
}
