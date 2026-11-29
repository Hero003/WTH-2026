# Night Shift

Companion app for a baby monitor. This is a hackathon demo: every number is generated inside the app, so it needs no hardware and no backend.

> Prototype consumer device. Not a medical device. Not for diagnosis.

## Run it

Requirements: Flutter 3.41+ (Dart 3.11) and an Android phone or emulator. iOS builds from the same code on a Mac.

```sh
flutter pub get
flutter run            # pick your device
flutter test           # seed + stats checks
```

On first launch the app:

- seeds 14 days of history that ends right now. That's per-minute heart rate, temperature and breathing, 7 to 9 feeds a day (including night feeds), 2 short breathing pauses, and a doctor visit 10 days ago.
- sets the baby to "Baby Aria", born 6 weeks ago.
- asks for notification permission (required on Android 13+).

On later launches, any gap since the last stored minute is backfilled, so "Today" and "Last feeding" always look live.

## Demo panel

Tap the **Demo** button (bottom right). Each control acts like the monitor itself. It pushes onto the same event and reading streams real hardware uses, so the app handles it exactly as it would a real device.

| Control | What happens |
| --- | --- |
| Simulate double tap | A feeding is logged. You get a snackbar ("Feeding logged at 3:12 AM", with Undo) and a notification. |
| Simulate long press | The emergency screen starts a 5 s countdown with Cancel, then texts every contact (real SMS on Android) and calls the primary. It shows the exact text that was sent. |
| Simulate no breathing | Breathing stops for 20 s. After 10 s (configurable) a full-screen alarm sounds and vibrates until it's dismissed. |
| Simulate fever | Temperature climbs to 38.2 °C over 10 s, holds for a minute, then cools. After 5 s above 37.5 °C the full-screen alarm sounds. |
| Simulate fast heart rate | Heart rate climbs to 185 bpm over 10 s, holds for a minute, then settles. After 5 s above 170 bpm the full-screen alarm sounds. |
| Reset demo data | Rebuilds the same 14-day history (fixed seed). Contacts are kept. |

Turn the panel off in **Settings → Show demo panel**.

**Emergency response** (long press, or an alarm nobody dismisses within 10 s): the app texts every contact (real SMS from your SIM; normal charges apply), then calls the primary. On Android it places the call directly. It asks for call and SMS permission when you add a contact, or at startup if contacts already exist. Texts are confirmed as handed to the phone's SMS service, not as delivered. iOS can't send texts automatically, so on iOS no texts go out. If you deny the permission, or on iOS (which never allows apps to place calls), the dialler opens with the number filled in and you tap **Call**. **Safety:** if the primary is 995 or 999, the app shows "Would call 995" and never dials.

**Alarms:** the full-screen alarm sounds after 10 s without breathing, or after 5 s with heart rate outside 100–170 bpm or temperature outside 36.0–37.5 °C. The 5 s wait stops one noisy reading from waking a parent. You can change all limits in Settings; the defaults are demo values, not clinical advice. A dismissed alarm stays quiet until that vital returns to normal. If something more urgent happens while an alarm is showing, the alarm switches to it. The sound is a bundled pulse pattern in the style of hospital monitor alarms, not the phone's alarm tone.

## 60-second demo script

Before you start, open **Contacts → Add contact → Custom number** and add your own phone number as primary. Add a second contact as a backup.

1. **Live (0:00–0:10).** Breathing pulses at the live rate. Heart rate and temperature update every second, with today's avg/min/max and 30-minute charts. Point out the time since the last feeding.
2. **Double tap (0:10–0:20).** Demo → Simulate double tap. The snackbar reads "Feeding logged at …" and a notification arrives. Open **Feeds**: the new entry is at the top and the per-day count has gone up.
3. **No breathing (0:20–0:35).** Back on Live, tap Demo → Simulate no breathing. The status turns red and counts up; at 10 s the full-screen alarm sounds. Show "Call emergency contact", then tap **Dismiss alarm**.
4. **Long press (0:35–0:48).** Demo → Simulate long press. The countdown runs 5, 4, 3… then **your phone rings** (on Android the app calls the primary directly). Hang up and show the screen listing who was texted, with the message.
5. **Doctor report (0:48–1:00).** **Doctor → Export report** covers everything since the last visit. Scroll the PDF preview: summaries, daily tables, charts, breathing alerts, the full feeding log, and the disclaimer footer. Tap share to send the PDF, or **Share CSV**.

## Screens

- **Live:** breathing status, heart rate and temperature (live value and today's avg/min/max, with warnings below 36.0 or above 37.5 °C), 30-minute charts, last feeding plus Log feeding, battery and signal.
- **Feeds:** log grouped by day. Shows feeds per day and the average gap. Add a feeding, edit its note, or swipe to delete (with Undo).
- **Stats:** Today, 7 days, Since last visit, or Custom. Heart rate and temperature avg/max/min, with when the extremes happened, and a chart for each. Breathing alert count, total duration and list.
- **Doctor:** visits (add or delete), then Export report. The PDF opens in a preview first and is shared through share_plus. CSV export is there too.
- **Contacts:** one primary plus backups. Presets are Doctor, Partner, Relative, 995 Ambulance and 999 Police, or a custom number, or a pick from phone contacts.
- **Settings** (gear icon): data source Demo or ESP32 (with an IP field), baby name and date of birth, alert thresholds, and the demo panel switch.

## Code layout

```
lib/
  main.dart, app.dart          startup (db, seed/backfill, notifications) and the tab shell
  core/                        models, sqflite db, settings, providers, formatting, shared chart
  data/
    monitor_repository.dart    the seam: liveStream(), eventStream(), history()
    fake_monitor_repository.dart   default; demo panel drives it
    esp32_monitor_repository.dart  skeleton, polls the real device
    seed.dart                  deterministic demo history + backfill
  features/
    events/                    DeviceEventRouter: the single place device events become app behaviour
    live/ feeding/ stats/ doctor/ contacts/ settings/ demo/
test/                          seed rules, stats maths, CSV escaping
```

## ESP32 contract (assumed, no firmware yet)

Choose **Settings → Data source → ESP32** and enter the board's IP. The app polls:

- `GET http://<ip>/live` every 1 s, returning
  `{"breathing":true,"breathingRate":38,"heartRate":140,"tempC":36.9,"battery":87,"rssi":-55}`
- `GET http://<ip>/events` every 2 s, returning `[{"id":12,"type":"feeding"}]`. `type` is one of `feeding`, `emergency` or `no_breathing`. Ids must increase. Events already on the device when the app connects are not replayed. The app timestamps events on arrival, because the board may have no clock.

## Known shortcuts

- The PDF charts are drawn with the pdf package's own vector charts, not screenshots of the in-app charts. They use the same data.
- The `image` package is pinned below 4.6, because pdf 3.12 caps `archive` below 4.1.
- Breathing pauses shorter than 5 s are treated as sensor noise and not logged as alerts.
- Dark theme only. The app is meant for a dark room at night.
