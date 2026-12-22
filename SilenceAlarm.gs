// ===========================================================================
//  Silence alarm + data hub  -  Google Apps Script web app
//  Two jobs:
//   1. Devices check in here. If one goes quiet past SILENCE_MINUTES, you get
//      an email.
//   2. It stores each device's latest location/battery/Wi-Fi and serves it
//      back as data, so the dashboard can show your whole "device grid".
//
//   3. Holds a per-device PANIC switch. The laptop reads it on every check-in:
//      normal = Telegram/email report every 12 h, panic = every 15 min.
//      Flip it from the Device Grid, or from any browser:
//        YOUR_URL?action=panic&device=MY-LAPTOP&on=1&key=SECRET   (on=0 to stop)
//
//  Setup: SILENCE-ALARM.md (endpoint) + DASHBOARD.md (grid). Set Script
//  Properties SECRET and ALERT_EMAIL, deploy as Web app, run setup() once.
// ===========================================================================

var SILENCE_MINUTES = 180;  // alert if a device is quiet longer than this
                            // (high on purpose: a sleeping laptop runs nothing)

// --- Entry point -----------------------------------------------------------
function doGet(e) {
  var props = PropertiesService.getScriptProperties();
  var secret = props.getProperty('SECRET');
  var p = (e && e.parameter) ? e.parameter : {};
  if (!secret || p.key !== secret) { return out_({ error: 'denied' }, p.callback); }

  // ---- Turn panic mode on/off for one device ----
  if (p.action === 'panic') {
    if (!p.device) { return out_({ error: 'device required' }, p.callback); }
    if (p.on === '1') { props.setProperty('panic_' + p.device, String(Date.now())); }
    else { props.deleteProperty('panic_' + p.device); }
    return out_({ ok: true, device: p.device, panic: p.on === '1' }, p.callback);
  }

  // ---- Dashboard asking for the current grid ----
  if (p.action === 'status') {
    var all = props.getProperties();
    var now = Date.now();
    var devices = [];
    for (var k in all) {
      if (k.indexOf('seen_') === 0) {
        var name = k.substring(5);
        var seen = Number(all[k]);
        var data = {};
        try { data = JSON.parse(all['data_' + name] || '{}'); } catch (e2) {}
        devices.push({
          name: name,
          lastSeen: seen,
          minutesAgo: Math.round((now - seen) / 60000),
          lat: data.lat || null, lon: data.lon || null,
          battery: data.batt || '', wifi: data.wifi || '', city: data.city || '',
          panic: !!all['panic_' + name]
        });
      }
    }
    return out_({ devices: devices, now: now, silenceMinutes: SILENCE_MINUTES }, p.callback);
  }

  // ---- A device checking in ----
  var device = p.device || 'unknown';
  props.setProperty('seen_' + device, String(Date.now()));
  props.setProperty('data_' + device, JSON.stringify({
    lat: p.lat || null, lon: p.lon || null,
    batt: p.batt || '', wifi: p.wifi || '', city: p.city || ''
  }));
  props.deleteProperty('alerted_' + device);   // it is alive again
  return out_({ ok: true, device: device,
                panic: !!props.getProperty('panic_' + device) }, p.callback);
}

// Return JSON, or JSONP when a callback is given (lets the dashboard read it
// from a browser without cross-origin problems).
function out_(obj, callback) {
  var json = JSON.stringify(obj);
  if (callback) {
    return ContentService.createTextOutput(callback + '(' + json + ')')
      .setMimeType(ContentService.MimeType.JAVASCRIPT);
  }
  return ContentService.createTextOutput(json)
    .setMimeType(ContentService.MimeType.JSON);
}

// --- Timer job: email about any device gone quiet ---------------------------
function checkSilence() {
  var props = PropertiesService.getScriptProperties();
  var email = props.getProperty('ALERT_EMAIL');
  var all = props.getProperties();
  var now = Date.now();
  for (var k in all) {
    if (k.indexOf('seen_') === 0) {
      var device = k.substring(5);
      var minsQuiet = (now - Number(all[k])) / 60000;
      if (minsQuiet > SILENCE_MINUTES && !props.getProperty('alerted_' + device)) {
        MailApp.sendEmail(email,
          'SILENCE ALARM: ' + device + ' has gone quiet',
          device + ' last checked in ' + Math.round(minsQuiet) + ' minutes ago (' +
          new Date(Number(all[k])) + ').\n\nIt may be off, offline, or lost.');
        props.setProperty('alerted_' + device, String(now));
      }
    }
  }
}

// --- Run ONCE to start the 15-minute checker -------------------------------
function setup() {
  ScriptApp.getProjectTriggers().forEach(function (t) { ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('checkSilence').timeBased().everyMinutes(15).create();
}

// --- Remove a device you no longer want on the grid ------------------------
function forgetDevice() {
  var name = 'OLD_DEVICE_NAME';   // edit this, then Run
  var props = PropertiesService.getScriptProperties();
  props.deleteProperty('seen_' + name);
  props.deleteProperty('data_' + name);
  props.deleteProperty('alerted_' + name);
  props.deleteProperty('panic_' + name);
}
