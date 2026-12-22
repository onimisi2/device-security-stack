# Layer 2 — The laptop watchman (watchdog.ps1)

This runs on your Windows laptop and alerts you, through the same Telegram and email
you set up for the tracker, when something security-relevant happens.

## What it watches
- **Failed login attempts** — someone guessing your password.
- **New user accounts** — a classic tampering move.
- **Remote desktop logins** — someone connecting in from elsewhere.
- **New auto-start programs** — the places malware hides to survive a reboot.
- **File changes** — any folder you choose to watch (optional).

## How it decides what is "new"
The first time it runs, it quietly records a **baseline** (the programs and
files that are normal right now) and sends no alerts. Every run after that
compares against the baseline and only tells you about changes. So run it once
on a laptop you trust, before you travel — that becomes "normal."

## Install
1. Put `watchdog.ps1` in the **same folder** as `track.ps1` and `config.json`
   (for example `C:\Tools\sysreport\`). It reuses the same config.
2. (Optional) To watch specific folders for changes, add a `watchPaths` line to
   `config.json`, for example:
   ```json
   "watchPaths": ["C:\\Users\\YOU\\Documents\\keys", "C:\\Tools\\sysreport"]
   ```
   Keep the list small — hashing large folders every run is slow. Point it at
   things that should rarely change (certificates, configuration, these scripts).
3. Register it to run every 10 minutes. Open PowerShell **as Administrator** in
   that folder and paste:
   ```powershell
   $p = Join-Path (Get-Location) 'watchdog.ps1'
   $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
       -Argument "-WindowStyle Hidden -NonInteractive -ExecutionPolicy Bypass -File `"$p`""
   $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) `
       -RepetitionInterval (New-TimeSpan -Minutes 10) `
       -RepetitionDuration (New-TimeSpan -Days 3650)
   $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -Hidden -MultipleInstances IgnoreNew
   $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
   Register-ScheduledTask -TaskName 'SystemIntegrityCheck' -Action $action `
       -Trigger $trigger -Settings $settings -Principal $principal -Force
   ```
4. Test it:
   ```powershell
   .\watchdog.ps1          # first run = baseline, silent
   ```
   Then make a harmless change — create a shortcut in your Startup folder — wait
   for the next run, and you should get an alert. Remove the shortcut afterward.

## Turning on login auditing (if failed-login alerts don't fire)
Windows logs failed logins by default on most machines. If yours doesn't, open
an Administrator PowerShell and run:
```powershell
auditpol /set /subcategory:"Logon" /success:enable /failure:enable
```

## Honest notes
- This is a **detector**, not a shield. It tells you something happened; acting
  on it is still you. For a lost-device case, the tracker + BitLocker matter more.
- Alerts are only as safe as your Telegram account — put a strong password and
  two-step verification on Telegram itself.
- It won't survive a full drive wipe (nothing you install will). Pair it with
  BitLocker so a wipe is the *only* thing a thief can do.
