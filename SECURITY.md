# Security model and known limitations

This stack is a **detection and recovery aid** for one person's devices. It
tells you that something happened and roughly where a device is; it does not
stop an attacker. These are the known gaps, stated honestly.

## Detection gaps

| Gap | Why it matters |
|-----|----------------|
| **Up to ~3 hours of silence before the alarm fires** (`SILENCE_MINUTES = 180`) | A device that is switched off, wiped or taken offline is only reported once it has been quiet that long. The threshold is high on purpose: a sleeping laptop (Modern Standby) runs nothing and looks exactly like a stolen one, so a short window means false alarms every time the lid closes. |
| **~10-minute detection latency** | The watchman runs every 10 minutes and the tracker every 5. Anything that happens in between is reported late, and an attacker who acts fast can do a lot in 10 minutes. |
| **Not monitored: scheduled tasks, services, admin-group changes** | The watchman only checks the Run/RunOnce registry keys and Startup folders. Persistence through a new scheduled task, a new service, WMI subscriptions, or adding an account to Administrators is **not** detected. (New user accounts *are*.) |
| **Successful logins only flagged in panic mode** | Interactive sign-ins and screen unlocks raise an alert only while panic mode is on, to keep daily use quiet. Someone who knows the password and signs in before you notice the device is missing goes unreported until you switch panic on. |
| **Cumulative autorun baseline** | Once a startup entry has been seen it is remembered permanently. An entry removed and later re-added with the same name and command does not alert twice. |
| **Content filter can be bypassed** | NextDNS is applied through Tailscale's DNS setting. Anyone who disconnects or quits Tailscale, or sets their own DNS, is no longer filtered. |

## Weak points in the alert chain

- **The scripts can be stopped by an administrator.** They run as SYSTEM from a folder normal users cannot change, but anyone with admin rights (or the password of an admin account) can delete the tasks. The silence alarm then reports the device as quiet, after the window above.
- **No software survives a wipe.** Reinstalling Windows removes everything. BitLocker (laptop) and Find My / Activation Lock (Apple devices) are what protect the data in that case.
- **Power saving pauses everything.** Sleep and Windows Energy Saver (low battery) hold the scheduled tasks, so a low-battery stolen laptop may stop reporting.
- **Failed sends are not logged.** If Telegram or Gmail fails, the scripts carry on quietly; a missing message is the only sign.
- **Location is only accurate while you are signed in.** It comes from Windows Location in your session. Before sign-in, or if Location services are turned off, it falls back to the city-level public IP lookup. The location helper runs as you, so software running as you could fake the position; it never sees the secrets.
- **Alerts are only as safe as the accounts receiving them.** Telegram and both Gmail accounts need strong passwords and two-step verification.

## Secrets

- `config.json` (Telegram token, Gmail app password, heartbeat key) is never committed; it lives only in `C:\Tools\sysreport`, readable by Administrators and SYSTEM.
- The heartbeat key travels in the request URL to the Apps Script and is stored in the Device Grid's browser storage. Anyone with the web-app URL **and** the key can read device locations and toggle panic mode. Rotate the key if it is ever exposed (Script Properties `SECRET`, `config.json`, Device Grid settings).
