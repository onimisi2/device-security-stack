# ===========================================================================
#  deploy.ps1  -  copy the laptop scripts to a locked-down folder
#  The scheduled tasks run as SYSTEM, so the scripts they run must not be
#  editable by your normal account (or by anything running as you).
#  This:
#    - creates C:\Tools\sysreport
#    - makes Administrators the owner; SYSTEM + Administrators full control,
#      ordinary Users read/run only (no write)
#    - copies the scripts and config.example.json there
#    - registers the location helper task (setup-location.ps1), which runs as you
#    - keeps config.json (if present) readable by Administrators/SYSTEM only
#  Safe to re-run after editing the scripts here: never touches config.json
#  contents or state\. Elevates itself.
# ===========================================================================
param([string]$Target = 'C:\Tools\sysreport')

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
if (-not $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Target `"$Target`""
    exit
}

$ErrorActionPreference = 'Stop'
$src  = Split-Path -Parent $MyInvocation.MyCommand.Definition
$root = Split-Path -Parent $Target
if (-not $root -or $root.Length -le 3) { throw "Target must be at least two folders deep (e.g. C:\Tools\sysreport)." }

foreach ($d in @($root, $Target)) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d | Out-Null } }
Start-Transcript -Path (Join-Path $Target 'deploy.log') -Force | Out-Null

# Lock the top folder; everything below inherits from it.
icacls $root /setowner '*S-1-5-32-544' /T /C | Out-Null
icacls $root /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null

foreach ($f in @('install.ps1','track.ps1','getlocation.ps1','setup-location.ps1','watchdog.ps1','config.example.json')) {
    Copy-Item (Join-Path $src $f) (Join-Path $Target $f) -Force
    Unblock-File (Join-Path $Target $f)
    Write-Host "Copied $f"
}

# Make sure every file/folder below just inherits the locked ACL...
icacls $Target /reset /T /C | Out-Null
# ...except the secrets file, which normal users must not even read.
$cfg = Join-Path $Target 'config.json'
if (Test-Path $cfg) { icacls $cfg /inheritance:r /grant:r '*S-1-5-18:F' '*S-1-5-32-544:F' | Out-Null; Write-Host "config.json re-locked" }

# After the reset above, which would wipe the location folder's own permissions.
& (Join-Path $Target 'setup-location.ps1')

Write-Host "`nPermissions on ${root}:"; icacls $root
Write-Host "Deployed to $Target" -ForegroundColor Green
Stop-Transcript | Out-Null
