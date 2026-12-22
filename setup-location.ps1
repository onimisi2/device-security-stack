# ===========================================================================
#  setup-location.ps1  -  register the user-session location helper
#  Called by deploy.ps1 and install.ps1 (needs Administrator). It:
#    - creates location\ , the only folder here your account can write to
#    - registers 'SystemLocationFix' to run getlocation.ps1 as you, with
#      normal (not admin) rights, at logon and every 5 minutes
#  Does not touch the tracker or watchman tasks. Safe to re-run.
# ===========================================================================
param([string]$User = '')

$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Definition

# Default to whoever is signed in at the screen, not the elevated account.
if (-not $User) { $User = (Get-CimInstance Win32_ComputerSystem).UserName }
if (-not $User) {
    Write-Warning 'No signed-in user found: location helper not set up. The tracker will use IP location. Re-run with -User PC\name.'
    return
}
$sid = (New-Object Security.Principal.NTAccount($User)).Translate([Security.Principal.SecurityIdentifier]).Value

$locDir = Join-Path $dir 'location'
if (-not (Test-Path $locDir)) { New-Item -ItemType Directory -Path $locDir | Out-Null }
icacls $locDir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' "*${sid}:(OI)(CI)M" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Could not set permissions on $locDir" }

# conhost --headless: no console window flashing up every 5 minutes.
$ps     = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$script = Join-Path $dir 'getlocation.ps1'
$out    = Join-Path $locDir 'fix.json'
$action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" `
    -Argument "--headless `"$ps`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$script`" -OutFile `"$out`""
$every5 = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5) `
    -RepetitionDuration (New-TimeSpan -Days 3650)
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -StartWhenAvailable -Hidden -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 2)
$principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName 'SystemLocationFix' -Action $action `
    -Trigger @((New-ScheduledTaskTrigger -AtLogOn -User $User), $every5) `
    -Settings $settings -Principal $principal -Force | Out-Null
Write-Host "Scheduled: SystemLocationFix (as $User)" -ForegroundColor Green
