# The silence alarm

The tracker tells you *where* a device is. The silence alarm tells you when a
device has **stopped reporting at all** — switched off, offline, or taken. This
is the "too late before anyone notices" problem, solved: if a device misses its
check-ins for an hour, you get an email automatically.

It runs as a free **Google Apps Script** web app tied to your Gmail. No server.

---

## Part A — Build the cloud endpoint (once, ~15 min)

1. Go to **script.google.com**, click **New project**.
2. Delete the sample code, paste in everything from **SilenceAlarm.gs**.
3. Set two secrets: **Project Settings** (gear icon) → **Script Properties** →
   add two properties:
   - `SECRET`  = a long random string (32+ characters). Generate one in
     PowerShell rather than inventing a word:
     `$b=New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [Convert]::ToBase64String($b).TrimEnd('=').Replace('+','-').Replace('/','_')`
   - `ALERT_EMAIL` = the address that should receive silence alerts
4. **Deploy** → **New deployment** → type **Web app**:
   - Execute as: **Me**
   - Who has access: **Anyone**
   - Click **Deploy**, approve the permissions it asks for.
   - Copy the **Web app URL** it gives you (ends in `/exec`). This is your
     `heartbeatUrl`.
5. Back in the editor, select the **setup** function from the dropdown and click
   **Run** once. This starts the 15-minute checker. (Approve permissions again
   if asked.)

Test it: paste this in a browser, replacing the parts in capitals:
```
YOUR_WEB_APP_URL?device=test&key=YOUR_SECRET
```
You should see `ok test`. If you see `denied`, the key is wrong.

---

## Part B — Point the laptop at it

In `config.json` on the laptop, fill in:
```json
"heartbeatUrl": "https://script.google.com/macros/s/..../exec",
"heartbeatKey": "the SAME secret you set as SECRET"
```
The updated `track.ps1` already sends the heartbeat every time it runs (every 5
minutes). Nothing else to install — it rides on the tracker you already have.

Within a few minutes you'll see your laptop appear. To confirm, open the Apps
Script editor, select the **status** function, Run it, and check **Execution
log** — it lists each device and how long since its last check-in.

---

## Part C (optional) — Give the Apple devices a heartbeat

iPhone and iPad can't run the script, but the **Shortcuts** app can send a
heartbeat on a schedule:

1. Shortcuts app → **Automation** → new **Personal Automation** → **Time of
   Day** (or "When connected to Wi-Fi").
2. Add action **Get Contents of URL**, set it to:
   `YOUR_WEB_APP_URL?device=iphone&key=YOUR_SECRET`
3. Turn **off** "Ask before running" so it fires silently.

Even one check-in a day is enough for the alarm to notice if the device drops
off the map for good. (For live theft tracking the Apple devices still rely on
Find My — this just adds them to your one dashboard of "is everything alive".)

---

## Tuning
- Change how long is "too quiet" by editing `SILENCE_MINUTES` at the top of
  `SilenceAlarm.gs` (default 180). Lower values catch a missing device sooner but
  fire every time a laptop sleeps longer than that.
- The alarm emails you **once** per silent device, then stays quiet until that
  device checks in again — so it won't spam you while a device is off overnight.
  If you expect a device to be off for a long trip, that is worth remembering.
