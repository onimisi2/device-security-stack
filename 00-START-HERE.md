# Personal Device Security Stack — build order

This is the map. Each piece has a job; together they cover **Identify, Protect,
Detect, Respond, Recover**. Build them in this order — later pieces depend on
earlier ones. Detailed steps for each are in the file named in brackets.

```
            ┌─────────────────────────────────────────────┐
            │              DEVICE GRID (dashboard)          │  ← one screen, all devices
            └───────────────▲──────────────▲───────────────┘
                            │ data         │ data
                   ┌────────┴───────┐      │
                   │ SILENCE ALARM  │◀─────┘  (cloud, always on)
                   │  (heartbeats)  │
                   └────────▲───────┘
            heartbeat +     │ location/battery
            location        │
   ┌────────────────┬───────┴────────┬─────────────────┐
   │   TRACKER      │   WATCHMAN      │   DATA PROTECT  │   ← on the laptop
   │  (track.ps1)   │ (watchdog.ps1) │ BitLocker/FindMy│
   └────────────────┴────────────────┴─────────────────┘
        all devices joined by  →  TAILSCALE (private network)  +  NEXTDNS (policy)
```

---

## The pieces, in order

### 1. Private network — Tailscale
**What it does:** links all your devices through an encrypted tunnel so they
trust each other, not whatever Wi-Fi you're on. The foundation everything else
rides on. *(Identify/Protect)*

### 2. Content & threat policy — NextDNS
**What it does:** one filtering rule applied to every device, everywhere —
blocks chosen content and known malware/phishing domains. *(Protect)*

### 3. Data protection — BitLocker + Find My + passcodes  (~15 min)
**What it does:** makes a lost device useless to a thief. BitLocker encrypts the
laptop's disk; Find My + Activation Lock protect the iPhone/iPad; strong
passcodes everywhere. This is the piece that matters most if a device is
actually taken. *(Protect/Recover)* — see **SETUP.md**.
> Do this one now; it needs nothing else and protects you immediately.

### 4. Prerequisites for the scripts  (~15 min)
**What it does:** the alert channel the laptop pieces use.
- Make a **Telegram bot** (via @BotFather) → token + chat identifier.
- Make a **Gmail app password** for email alerts.
- On the laptop, make one folder (e.g. `C:\Tools\sysreport\`), put the scripts
  in it, copy `config.example.json` to `config.json`, fill in the Telegram and
  email values. *(All three laptop pieces share this one config.)* — see **SETUP.md**.

### 5. Silence alarm — the cloud hub  (~15 min)
**What it does:** the always-on brain. Devices check in to it; if one goes quiet
too long, it emails you. It also stores each device's location to feed the
dashboard. Build this **before** the tracker so the heartbeat has somewhere to
go. *(Respond/Recover)* — see **SILENCE-ALARM.md**.
- After deploying it, paste its web-app address and secret into `config.json` as
  `heartbeatUrl` and `heartbeatKey`.

### 6. Tracker — location & heartbeat  (~10 min)
**What it does:** when the laptop is online it reports location, Wi-Fi, address
and battery to Telegram/email, and sends the heartbeat to the silence alarm.
Install it with `register.ps1` so it runs hidden at boot and every 5 minutes.
*(Recover)* — see **SETUP.md**.

### 7. Watchman — intrusion detection  (~10 min)
**What it does:** alerts you to failed logins, new user accounts, remote logins,
new auto-start programs, and file changes. First run records "normal" and stays
silent. *(Detect)* — see **WATCHDOG.md**.

### 8. Device Grid — the dashboard  (~5 min)
**What it does:** one live screen showing every device (online/idle/dark),
battery, Wi-Fi, and location on a map. Open it, enter your web-app address and
secret once. *(the single view over everything)* — see **DASHBOARD.md**.

### 9. Kali console — optional
**What it does:** your on-demand operations machine. Over Tailscale it can reach
and administer the computers, and red-team your own stack to prove the alarms
fire. It need not be always-on, so it's a console, not a hub. Join it with `tailscale up --accept-dns=false`.

### 10. Tripwires — optional, high value
**What it does:** a decoy file or login (a "canary token" from canarytokens.org)
that silently alerts you the instant anyone opens it. Great for catching someone
poking around the laptop. *(Detect)*

---

## One-page checklist
- [ ] Devices on Tailscale
- [ ] NextDNS wired into Tailscale DNS
- [ ] BitLocker on the laptop + recovery key saved off-device
- [ ] Find My on iPhone & iPad; strong passcodes everywhere
- [ ] Telegram bot + Gmail app password
- [ ] Scripts folder + `config.json` filled in
- [ ] Silence alarm deployed; URL + key in `config.json`
- [ ] Tracker installed (`register.ps1`)
- [ ] Watchman installed
- [ ] Device Grid connected
- [ ] (optional) Kali joined; tripwire placed
- [ ] Everything pushed to the GitHub repository (secrets excluded)

## How to know it's working
- Telegram gets a check-in within 5 minutes of the tracker running.
- The Device Grid shows the laptop as ONLINE.
- Create a shortcut in your Startup folder → the watchman alerts → remove it.
- Turn the laptop off for over an hour → the silence alarm emails you.
