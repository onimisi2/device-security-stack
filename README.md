# Personal Device Security Stack

A multi-device security system for a personal laptop, phone and tablet —
encrypted networking, intrusion detection, network-level content policy, device
tracking and data protection, with one live dashboard and one place for alerts.

Built as both a practical tool (securing personal devices on untrusted
networks) and a demonstration of applied security engineering across the full
**Identify, Protect, Detect, Respond, Recover** lifecycle.

---

## The problem

Most people own several devices but have no unified way to secure them. The
specific situation this solves:

- Three devices — a Windows laptop, a phone and a tablet — carrying personal
  data.
- Regular use of **shared or public networks** (cafés, hotels, airports), where
  someone else controls the Wi-Fi router and strangers use it. You cannot trust
  the network.
- Two real risks on that kind of network: **someone on the same Wi-Fi snooping
  on or probing your devices**, and **a device being lost or stolen** with no
  way to track it or know quickly that it is gone.
- A secondary goal: enforcing a consistent **content-access policy** across
  every device, everywhere, not just at home.

The built-in tools (per-device, scattered, easy to forget) don't give you one
coherent view or one place for alerts.

## The goal

One security posture that travels with the devices rather than the location:

1. Devices can talk to each other **safely on any network**, trusting each
   other instead of the router.
2. The laptop **watches itself** and alerts the owner immediately if something changes.
3. A single **content-access policy** applies to all three devices anywhere.
4. If a device is lost, the owner can **track it and know fast** — and even if it
   is never recovered, the data on it is unreadable.
5. Everything reports to **one channel** so alerts actually get noticed.

## What it does

| Layer | Component | What it does |
|-------|-----------|--------------|
| **Identify** | Baseline recording | On first run, records the laptop's normal auto-start programs and watched files, so later changes stand out |
| **Protect** | Encrypted mesh network (Tailscale / WireGuard) | Links all devices through an encrypted tunnel so they trust each other, not the shared Wi-Fi |
| **Protect** | Network content policy (filtering Domain Name System) | Applies one blocking policy — malicious domains and chosen categories — to every device, everywhere |
| **Protect** | Disk encryption (BitLocker) + device passcodes | Makes a stolen device's data unreadable |
| **Detect** | Endpoint watchman (`watchdog.ps1`) | Alerts on failed logins, new user accounts, remote logins, new auto-start programs and file changes |
| **Respond** | Alerting pipeline | Sends every event to Telegram (instant) and email (backup log) |
| **Recover** | Tracker (`track.ps1`) + Apple Find My | Reports device location, Wi-Fi, address and battery when online; Apple devices locate via Find My |
| **Recover** | Silence alarm (`SilenceAlarm.gs`) | A free cloud endpoint every device checks in to. If one *stops* reporting (default: 3 hours), it sends an email |
| **Recover** | Device Grid (`dashboard.html`) | Live dashboard: each device's status (online / idle / dark), battery, Wi-Fi and position on one map |
| **Respond** | Panic mode | Switched on from the grid when the laptop goes missing: its reports go from every 12 hours to every 15 minutes, and successful sign-ins raise an alert |

### Supported devices

Anything that can open a web address on a schedule can join the grid.

| Device | How it checks in | Location source |
|--------|------------------|-----------------|
| **Windows laptop** | `track.ps1`, every 5 minutes | Free Windows Location service (Wi-Fi/GPS, no API key), falling back to city-level IP lookup |
| **Android** | An automation app that sends a web request on a schedule | The phone's own location, passed as `lat` and `lon` |
| **iPhone / iPad** | A Shortcuts automation | The device's own location, passed as `lat` and `lon`; Find My for live tracking |

Phones and tablets send the same request as the laptop. `lat`, `lon`, `batt`
and `wifi` are optional, but each check-in replaces the last, so include the
location every time:

```
YOUR_WEB_APP_URL?device=MY-PHONE&key=YOUR_SECRET&lat=LATITUDE&lon=LONGITUDE&batt=80%25
```

**Cross-checking locations:** each device finds its position independently and
all of them appear on the same map. Devices carried together should show up
together, so one that is out of place points to a bad fix or a missing device.
This is a visual check; the grid does not compare positions automatically.

Panic mode changes the reporting rate of the Windows tracker only. Phones and
tablets keep to their own automation schedule.

## Architecture

```mermaid
flowchart TD
    subgraph dev[Protected devices]
      L[Windows laptop]
      P[Phone]
      T[Tablet]
    end
    L --- TS[Tailscale encrypted private network]
    P --- TS
    T --- TS
    TS --> DNS[Filtering DNS - content and threat policy]
    L -->|login, program, file events| W[watchdog.ps1 - detector]
    L -->|location and heartbeat| TR[track.ps1 - tracker]
    W --> AL[Alerts: Telegram + Email]
    TR --> AL
    TR -->|check-in| SA[Silence alarm - cloud endpoint]
    P -->|scheduled check-in| SA
    T -->|scheduled check-in| SA
    SA -->|device went quiet| EM[Email alert]
    SA <-->|status and panic switch| DG[Device Grid dashboard]
    SA -.->|panic mode| TR
    L -.->|BitLocker| ENC[Encrypted disk]
    P -.->|Find My| FM[Apple Find My network]
    T -.->|Find My| FM
```

## Technology used

- **PowerShell** — endpoint monitoring and tracking scripts, Windows Task
  Scheduler for silent scheduled runs
- **Tailscale / WireGuard** — encrypted mesh networking (zero-trust connectivity)
- **Filtering Domain Name System (NextDNS)** — network-level policy enforcement
- **Windows Security event log** — authentication and account-change auditing
- **Windows Location service** — free Wi-Fi/GPS positioning, no API key
- **Google Apps Script** — serverless check-in endpoint and silence alarm
- **HTML, JavaScript, Leaflet** — the Device Grid dashboard and map
- **SHA-256 hashing** — file integrity monitoring
- **Telegram Bot application programming interface + email** — alerting
- **BitLocker, Apple Find My** — data protection and recovery

## Repository structure

```
.
├── README.md             # this file
├── 00-START-HERE.md      # build order and checklist
├── SETUP.md              # laptop tracker + Apple devices
├── SILENCE-ALARM.md      # silence alarm setup
├── DASHBOARD.md          # Device Grid and panic mode
├── WATCHDOG.md           # detector setup and tuning
├── SECURITY.md           # security model and known gaps
├── SilenceAlarm.gs       # cloud endpoint: check-ins, silence alarm, panic switch
├── dashboard.html        # the Device Grid
├── track.ps1             # location / heartbeat tracker
├── getlocation.ps1       # Windows Location fix, runs in your session
├── setup-location.ps1    # registers the location helper task
├── watchdog.ps1          # intrusion detector
├── install.ps1           # guided installer: config, tasks, baseline
├── deploy.ps1            # copies the scripts to a locked-down folder
├── register.ps1          # registers only the tracker task
├── config.example.json   # template — copy to config.json and fill in
└── .gitignore            # keeps real secrets and state out of the repo
```

## Setup

Start with **00-START-HERE.md** for the build order. The pieces are covered in
**SETUP.md** (tracker, Apple devices), **SILENCE-ALARM.md** (cloud endpoint),
**DASHBOARD.md** (grid and panic mode) and **WATCHDOG.md** (detector). In short:
deploy the silence alarm, run `deploy.ps1`, run `install.ps1` from the deployed
folder and enter your details, then open `dashboard.html`.

## Handling secrets

`config.json` holds live tokens and is **never committed** — it is listed in
`.gitignore`. The repository ships only `config.example.json` with blank
placeholders. The running state the scripts create (`state/`) is ignored too.

## Honest limitations

- **No software survives a full drive wipe.** A careful thief who reinstalls the
  operating system erases the scripts. That is why disk encryption and Find My /
  Activation Lock matter just as much — they work regardless.
- This is a **detection and recovery aid, not a shield.** It tells you something
  happened; acting on it is still you.
- Alerts are only as safe as the Telegram and email accounts receiving them —
  both need strong passwords and two-step verification.

## Roadmap

- **Rogue-device detector** — warn when an unknown device joins the local network.
- **Tripwires** — decoy files or logins that alert the moment someone opens them.
- **Wazuh** — aggregate security events from all devices into one view.
