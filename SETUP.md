# Device anti-theft setup

Two parts: the **laptop script** (built below) and **Find My** for the iPhone
and iPad (no script possible or needed on those).

---

## Part 1 — The Windows laptop (the script)

### What it does
When the laptop is online it sends you a check-in with its location, the Wi-Fi
name it is on, public IP and battery level — via Telegram (instant) and email
(backup log). It runs at boot, at login, and every 5 minutes, with no visible
window.

### Files
- `track.ps1`   — the tracker
- `config.json` — your secrets and settings (fill this in)
- `register.ps1`— one-time installer for the scheduled task

Put all three in one folder, e.g. `C:\Tools\sysreport\`.

### Step 1 — Make a Telegram bot (5 min)
1. In Telegram, message **@BotFather**, send `/newbot`, follow prompts.
2. It gives you a **token** like `8123456:AAF...`. Paste into `telegramToken`.
3. Message your new bot once (say "hi"), then open in a browser:
   `https://api.telegram.org/bot<YOUR_TOKEN>/getUpdates`
   Find `"chat":{"id":123456789` — that number is your `telegramChatId`.

### Step 2 — Email (backup log)
Use a Gmail account with a 16-character **App Password** (Google Account →
Security → 2-Step Verification → App passwords). Put it in `emailPassword`.
Set `emailFrom` and `emailTo` to your address.
> Tip: send to a different address than your phone's main inbox, so a check-in
> stream doesn't bury your normal mail.

### Step 3 — Install
Open PowerShell **as Administrator**, go to the folder, and run:
```
Set-ExecutionPolicy -Scope Process Bypass
.\register.ps1
.\track.ps1            # run once by hand to confirm you get a message
```

### Step 4 — accurate location (free, no API key)
The tracker uses the built-in **Windows Location** service (Wi-Fi/GPS).
1. Settings → Privacy & security → Location: turn on **Location services** and
   **Let desktop apps access your location**.
2. Run `deploy.ps1`. It registers `SystemLocationFix`, a small task that runs as
   you, because Windows ties location permission to a signed-in user.

Before anyone signs in, or if location is denied, the tracker falls back to the
city-level IP lookup, so no check-in is lost. `state\last_location.json` shows
which source was used last.

---

## Honest limits (read this)
- A careful thief who **wipes the drive** erases the script. It only helps
  against someone who doesn't, or before they do — which is often the first
  hours, exactly when you want it.
- That is why the two defences below matter just as much:
  - **Turn on BitLocker** (Settings → Privacy & security → Device encryption,
    or search "BitLocker"). Save the recovery key to your Microsoft account,
    NOT on the laptop. Now a stolen laptop is an unreadable brick.
  - **Turn on Find My Device** (Settings → Privacy & security → Find my device).
    This is Microsoft's own tracker and is harder to remove than a script.
- The real alarm is **silence**: if check-ins stop for a while, assume trouble.
  (A later upgrade can make a small server shout at you when that happens.)

---

## Part 2 — iPhone and iPad (no script — use Find My)
Apple blocks hidden tracking scripts, but Find My is better anyway:

1. On each device: **Settings → [your name] → Find My → Find My iPhone/iPad** →
   turn ON **Find My**, **Find My network** (finds it even when offline), and
   **Send Last Location**.
2. Set a strong passcode and a short auto-lock.
3. **Activation Lock** is on automatically with Find My — a thief can't wipe and
   reuse the device without your Apple ID. This is the single biggest deterrent.
4. Track or erase from **icloud.com/find** or the Find My app on another Apple
   device.

Because your iPhone and iPad are both Apple, each can help locate the other.
