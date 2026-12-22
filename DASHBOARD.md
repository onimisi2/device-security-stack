# The Device Grid (central dashboard)

Your "ctOS" — one screen showing every device: online / idle / dark, battery,
Wi-Fi, location, and all of them on a live map. It reads from the same silence
alarm, so there's no new server.

## How it fits together
```
devices  ──heartbeat──▶  Silence alarm (Google Apps Script)  ──data──▶  Device Grid page
```
The tracker already sends a heartbeat. The upgraded script now also stores each
device's location/battery/Wi-Fi and serves it back to the dashboard.

## Steps
1. **Update the script.** Open your Apps Script project, replace the code with
   the new **SilenceAlarm.gs**, and **re-deploy** (Deploy → Manage deployments →
   edit → Version: New version → Deploy). Same URL, new capability.
2. **Update the tracker.** Replace `track.ps1` on the laptop with the new one
   (it now sends location and battery in the heartbeat). No config change needed.
3. **Open the dashboard.** Open `dashboard.html`. The first time,
   it asks for two things:
   - **Web app address** — your `/exec` URL (same as `heartbeatUrl`)
   - **Secret key** — the same `SECRET`
   These are saved in that browser only. Open it on any device on your tailnet.

## Status meaning
- **ONLINE** (green): checked in within 15 minutes
- **IDLE** (amber): quiet, but under the silence threshold
- **DARK** (red): past the silence threshold — this is the one that matters

## Notes
- The live map and data load properly in a **normal browser** (your laptop or
  phone). An in-app preview may block the map tiles — that's just the preview,
  not the page.
- The key sits in the address of the data request. Keep the dashboard link and
  key to yourself; anyone with both can see your device locations.
- To drop an old device from the grid, use the `forgetDevice` function in the
  script (edit the name, Run once).

## Panic mode (lost-device tracking)
Normally the laptop sends a Telegram/email report every **12 hours** (it still
checks in silently every 5 minutes, so the grid and silence alarm stay live).
If the laptop goes missing, press **PANIC** on its card: within 5 minutes it
sends a report, then one every **15 minutes** until you press **STAND DOWN**.
No dashboard to hand? Open this in any browser (bookmark it on your phone):
```
YOUR_WEB_APP_URL?action=panic&device=MY-LAPTOP&on=1&key=YOUR_SECRET   (on=0 to stop)
```
Change the timings with `normalReportHours` / `panicReportMinutes` in `config.json`.
