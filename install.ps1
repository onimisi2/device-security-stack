# ===========================================================================
#  install.ps1  -  one-shot installer for the laptop side of the stack
#  Run this once. It will:
#    - build config.json by asking you each value (secrets hidden as you type)
#    - register the tracker (boot + login + every 5 min) and watchman (every 10 min)
#    - turn on login auditing
#    - run the baseline so the watchman learns "normal"
#    - check BitLocker and tell you what is still left to do by hand
#  Put this in the SAME folder as track.ps1 and watchdog.ps1, then right-click
#  -> Run with PowerShell (it will elevate itself).
# ===========================================================================

# --- Elevate to Administrator if needed ------------------------------------
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
if (-not $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Re-launching as Administrator..." -ForegroundColor Yellow
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Definition
Set-Location $dir

Write-Host "`n=== Personal Device Security Stack installer ===`n" -ForegroundColor Cyan

# --- Check the scripts are here --------------------------------------------
foreach ($f in @('track.ps1','getlocation.ps1','setup-location.ps1','watchdog.ps1')) {
    if (-not (Test-Path (Join-Path $dir $f))) {
        Write-Host "Missing $f in this folder. Put all scripts together and re-run." -ForegroundColor Red
        Read-Host "Press Enter to exit"; exit 1
    }
}

# --- Helpers ---------------------------------------------------------------
function Ask([string]$label, [string]$default='') {
    $hint = if ($default) { " [$default]" } else { "" }
    $v = Read-Host "$label$hint"
    if (-not $v -and $default) { return $default }
    return $v
}
function AskSecret([string]$label) {
    $s = Read-Host "$label (hidden; Enter to skip)" -AsSecureString
    if ($s.Length -eq 0) { return '' }
    return [System.Net.NetworkCredential]::new('', $s).Password
}

# --- Build config.json -----------------------------------------------------
$cfgPath = Join-Path $dir 'config.json'
$build = $true
if (Test-Path $cfgPath) {
    if ((Read-Host "config.json already exists. Rebuild it? (y/N)") -notmatch '^[Yy]') { $build = $false }
}

if ($build) {
    Write-Host "`n--- Alert settings (shared by tracker and watchman) ---" -ForegroundColor Cyan
    $tgTok = AskSecret "Telegram bot token"
    $tgId  = Ask       "Telegram chat id"
    $mFrom = Ask       "Gmail address to send FROM" "youraddress@gmail.com"
    $mTo   = Ask       "Email address to send TO (can be the same)" $mFrom
    $mPwd  = AskSecret "Gmail 16-char app password"

    Write-Host "`n--- Silence alarm (leave blank if not deployed yet) ---" -ForegroundColor Cyan
    $hbUrl = Ask       "Silence-alarm web app address (/exec)"
    $hbKey = AskSecret "Silence-alarm secret"

    Write-Host "`n--- Optional ---" -ForegroundColor Cyan
    $gKey  = AskSecret "Google geolocation API key (not needed; Windows Location is used first)"
    $wp    = Ask       "Folders to watch for changes, comma-separated (optional)"
    $watch = @()
    if ($wp) { $watch = $wp.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ } }

    $cfg = [ordered]@{
        telegramToken  = $tgTok
        telegramChatId = $tgId
        emailFrom      = $mFrom
        emailTo        = $mTo
        emailPassword  = $mPwd
        googleApiKey   = $gKey
        watchPaths     = $watch
        heartbeatUrl   = $hbUrl
        heartbeatKey   = $hbKey
        normalReportHours  = 12
        panicReportMinutes = 15
    }
    $cfg | ConvertTo-Json | Set-Content -Path $cfgPath -Encoding UTF8
    # Secrets live here: only SYSTEM and Administrators may read or change it.
    icacls $cfgPath /inheritance:r /grant:r '*S-1-5-18:F' '*S-1-5-32-544:F' | Out-Null
    Write-Host "config.json written (readable by Administrators/SYSTEM only)." -ForegroundColor Green
}

# --- Register scheduled tasks ----------------------------------------------
function Register-StackTask($name, $scriptFile, $triggers) {
    $p = Join-Path $dir $scriptFile
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-WindowStyle Hidden -NonInteractive -ExecutionPolicy Bypass -File `"$p`""
    $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -Hidden -MultipleInstances IgnoreNew
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    Register-ScheduledTask -TaskName $name -Action $action -Trigger $triggers `
        -Settings $settings -Principal $principal -Force | Out-Null
    Write-Host "Scheduled: $name" -ForegroundColor Green
}

$every5  = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5)  -RepetitionDuration (New-TimeSpan -Days 3650)
$every10 = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 10) -RepetitionDuration (New-TimeSpan -Days 3650)
$atBoot  = New-ScheduledTaskTrigger -AtStartup
$atLogon = New-ScheduledTaskTrigger -AtLogOn

Write-Host "`n--- Registering tasks ---" -ForegroundColor Cyan
Register-StackTask 'SystemHealthReport'   'track.ps1'    @($atBoot, $atLogon, $every5)
Register-StackTask 'SystemIntegrityCheck' 'watchdog.ps1' @($every10)
& (Join-Path $dir 'setup-location.ps1')

# --- Turn on login auditing ------------------------------------------------
Write-Host "`n--- Enabling login auditing ---" -ForegroundColor Cyan
auditpol /set /subcategory:"Logon" /success:enable /failure:enable | Out-Null
Write-Host "Login auditing on." -ForegroundColor Green

# --- Baseline run ----------------------------------------------------------
Write-Host "`n--- Running baseline (first watchman run records 'normal') ---" -ForegroundColor Cyan
try { & (Join-Path $dir 'watchdog.ps1') } catch {}
try { & (Join-Path $dir 'track.ps1') -Force } catch {}
Write-Host "Baseline done. Check Telegram/email for a test check-in." -ForegroundColor Green

# --- BitLocker status ------------------------------------------------------
Write-Host "`n--- Disk encryption ---" -ForegroundColor Cyan
try {
    $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
    if ($bl.ProtectionStatus -eq 'On') {
        Write-Host "BitLocker is ON for $($env:SystemDrive)." -ForegroundColor Green
    } else {
        Write-Host "BitLocker is OFF. Turn it on (search 'BitLocker' in Start), and save the" -ForegroundColor Yellow
        Write-Host "recovery key to your Microsoft account, NOT on this laptop." -ForegroundColor Yellow
    }
} catch {
    Write-Host "Could not read BitLocker status (may need Pro edition). Check it manually." -ForegroundColor Yellow
}

# --- What is left to do by hand --------------------------------------------
Write-Host "`n=== Installed. Still to do by hand (can't be scripted) ===" -ForegroundColor Cyan
Write-Host "  - Telegram bot + Gmail app password (if you skipped them above)"
Write-Host "  - Deploy the silence alarm (SilenceAlarm.gs), then re-run this to add its URL/key"
Write-Host "  - Open the Device Grid and enter the same URL + secret"
Write-Host "  - Find My on the iPhone & iPad"
Write-Host "`nTo change settings later: re-run this installer, or edit config.json.`n" -ForegroundColor Cyan
Read-Host "Press Enter to finish"
