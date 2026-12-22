# ===========================================================================
#  One-time installer. Run this ONCE in PowerShell (as Administrator).
#  It registers track.ps1 to run at boot, at login, and every 5 minutes,
#  with no visible window. Re-run it any time to update the schedule.
# ===========================================================================

$scriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Definition
$trackPath  = Join-Path $scriptDir 'track.ps1'
$taskName   = 'SystemHealthReport'   # innocuous name; it is your own laptop

if (-not (Test-Path $trackPath)) {
    Write-Host "track.ps1 not found next to this installer. Aborting." -ForegroundColor Red
    exit 1
}

$action = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-WindowStyle Hidden -NonInteractive -ExecutionPolicy Bypass -File `"$trackPath`""

# Triggers: at startup, at logon, and a repeating check every 5 minutes.
$tStart = New-ScheduledTaskTrigger -AtStartup
$tLogon = New-ScheduledTaskTrigger -AtLogOn
$tRepeat = New-ScheduledTaskTrigger -Once -At (Get-Date) `
    -RepetitionInterval (New-TimeSpan -Minutes 5) `
    -RepetitionDuration (New-TimeSpan -Days 3650)

$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries -StartWhenAvailable -Hidden `
    -MultipleInstances IgnoreNew

# Run as SYSTEM so it works before/without login.
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest

Register-ScheduledTask -TaskName $taskName -Action $action `
    -Trigger @($tStart, $tLogon, $tRepeat) -Settings $settings `
    -Principal $principal -Force

Write-Host "Installed. The tracker will run at boot, at login, and every 5 minutes." -ForegroundColor Green
Write-Host "Test it now with:  Start-ScheduledTask -TaskName '$taskName'"
