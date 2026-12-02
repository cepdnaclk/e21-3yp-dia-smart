# Exhibition-Day Checklist

A tick-box routine for running Dia-Smart at the exhibition with no AWS.
Each step links to the guide that explains it.

## One week before (main exhibition laptop)

Do this on a normal Wi-Fi connection. It downloads about 200 MB of Docker images once.

- [ ] Pull the branch: `git switch local-exhibition && git pull`
- [ ] `local/.env` created with random secrets ([README](README.md) step 1)
- [ ] Certificates generated: `bash local/certs/generate-certs.sh` ([certificates.md](certificates.md))
- [ ] Admin PowerShell: `local\scripts\setup-laptop.ps1`, which sets up the firewall and time server ([network-setup.md](network-setup.md))
- [ ] Hotspot configured: `local\scripts\hotspot.ps1 -Configure` (`DiaSmart-Expo`, 2.4 GHz), and **Power saving: Off** in Settings
- [ ] Stack builds and passes all checks: `local\scripts\start-all.ps1 -Build`
- [ ] **Outer unit flashed from this laptop:** `pio run -e esp32-s3-local -t upload` ([firmware.md](firmware.md))
- [ ] **Inner unit flashed:** `pio run -e esp32dev-local -t upload`, or set up with app Wi-Fi provisioning
- [ ] **Full rehearsal with the hardware:**
  - hotspot on, units powered
  - the outer unit's serial log shows `CONNECTED!` and an NTP time
  - live readings appear on the dashboard
- [ ] **Rehearsal with the phone's mobile data OFF:** confirms the hotspot still starts and the units still get the time from the laptop
- [ ] **Backup laptop (optional):** copy `local/certs/generated/` from the main laptop privately, run its own `.env` + `setup-laptop.ps1` + `start-all.ps1 -Build`, and pull the Docker images there too

## Exhibition morning

- [ ] **Laptop clock is correct.** The units take their time from it.
- [ ] **Fresh demo history** (so the charts end today):
  ```powershell
  powershell -ExecutionPolicy Bypass -File local\scripts\stop-all.ps1 -ResetData
  ```

## Setting up at the stand

1. [ ] Laptop on its charger. Phone connected to the laptop: **USB tethering**, or the phone's Wi-Fi hotspot **set to 2.4 GHz**. Never 5 GHz campus or venue Wi-Fi (the laptop's hotspot copies its band).
2. [ ] Hotspot on: `local\scripts\hotspot.ps1 -Start`. Check that it reports the laptop has `192.168.137.1`. Start it again if the laptop changed connection.
3. [ ] Stack on: `local\scripts\start-all.ps1`. All `[OK]`, with no `[WARN]` about the hotspot, firewall or time server.
4. [ ] Power the **outer unit** and wait for `CONNECTED!`. Then the **inner unit**, then the **pen** (so the pen gets the correct time), then the **glucometer**.
5. [ ] **Before each glucometer demo, press the outer unit's reset button** and wait ~20 s. Its Bluetooth loop handles only one glucometer sync per restart ([test findings](test-findings-2026-12-02.md), issue A).
6. [ ] On the laptop, open `http://localhost/` and log in as `caregiver@diasmart.local` / `DiaSmart@2026`.
7. [ ] Trigger one live event (for example a glucose reading or opening the fridge door) and see it on the dashboard.
8. [ ] Optional: a phone or tablet on `DiaSmart-Expo` opens `http://192.168.137.1/` as a second screen.

## Demo script (suggested)

| Who | Log in as | Show |
|---|---|---|
| Patient | `patient@diasmart.local` | Today's doses vs the 07:30 / 19:30 schedule, glucose history with one low and one high, insulin left (18 %, LOW) |
| Caregiver | `caregiver@diasmart.local` | Alerts: missed dose (acknowledged), storage too warm (resolved), insulin running low (**open**, acknowledge it live) |
| Doctor | `doctor@diasmart.local` | Prescription and schedule. Change a dose and send the care plan; the outer unit displays the new plan. |
| Admin | `admin@diasmart.local` | Device kits: `KIT-DEMO-0001` (active, live) and `KIT-DEMO-0002` (spare) |
| Live hardware | any | Inject a dose with the pen, take a glucose reading, open the inner-unit door. Each appears within seconds. |
| Kit activation (optional) | Register a new patient | Activate the spare kit with `DS-OUTER-0002`, `DS-INNER-0002`, `DS-CAP-0002`, `DS-GLU-0002` |

All demo passwords: `DiaSmart@2026`. Details of the demo data: [database.md](database.md).

## During the exhibition

- **Check health at any time** (changes nothing):
  ```powershell
  powershell -ExecutionPolicy Bypass -File local\scripts\status.ps1
  ```
- **Don't let the laptop sleep:** set *Settings → System → Power* so the screen and sleep timers never trigger while it's plugged in.
- **Data is kept** across stops, restarts and reboots. Docker Desktop restarts the containers by itself.

## Quick fixes

| Problem | Fix |
|---|---|
| Dashboard won't load | `status.ps1`. If containers are down: `start-all.ps1`. |
| No live device data | Is the outer unit on `DiaSmart-Expo`? Check its serial log. Then `start-all.ps1 -RestartBackend`. |
| Units can't find the Wi-Fi | Hotspot off or on 5 GHz: `hotspot.ps1 -Start`, `hotspot.ps1 -Status` |
| Hotspot keeps turning off | Settings → Mobile hotspot → Power saving **Off** |
| Outer unit's time is wrong (`1970-...` timestamps) | `[NTP] Sync failed` alone is normal; the `[TIME] Clock set from http://192.168.137.1/` line should follow. If it doesn't, check the web container (`status.ps1`), then reset the unit. Also check the laptop clock. |
| Everything is confused | `stop-all.ps1`, then `start-all.ps1` (data kept). Last resort: `stop-all.ps1 -ResetData` (back to demo data). |

## Shutting down

```powershell
powershell -ExecutionPolicy Bypass -File local\scripts\stop-all.ps1
powershell -ExecutionPolicy Bypass -File local\scripts\hotspot.ps1 -Stop
```

## Packing list

- [ ] Exhibition laptop and charger (plus a backup laptop if prepared)
- [ ] Phone with mobile data, and its **USB cable** for tethering
- [ ] Outer, inner and pen units, the glucometer, and their power supplies or charged batteries
- [ ] USB cables for re-flashing the ESP32 units (just in case)
- [ ] Extension cord / power strip
- [ ] Insulin pen with an **empty or demo** cartridge, and test strips for the glucometer demo
- [ ] Printed copy of this checklist

## Verified so far

On the development laptop (2026-12-02):

| Check | Result |
|---|---|
| Docker stack | `start-all.ps1` brought all four containers to healthy and passed every check |
| Demo data | Seed SQL loaded; all four demo accounts log in and read patient 1's dashboard |
| Device → backend | A `COMBINED_TELEMETRY` message published **with the outer unit's certificate** over MQTT/TLS was processed: 6 rows saved, glucose reading stored |
| Broker security | A client without a certificate was rejected |
| Backend → device | The doctor's *generate and send* care plan arrived on `diasmart/devices/DS-OUTER-0001/care-plan` with both schedules, in `Asia/Colombo` time |
| Broker restart | After restarting Mosquitto, the backend reconnected by itself and kept processing telemetry |
| Persistence | `stop-all.ps1` then `start-all.ps1` kept all data and passed all checks |
| Firmware | Local builds compile with the laptop IP, hotspot and local CA embedded |
| Laptop setup | `setup-laptop.ps1` (admin) and `hotspot.ps1 -Configure/-Start` ran. `status.ps1` all `[OK]` with the hotspot on. |
| Outer unit (hardware) | Flashed; joins `DiaSmart-Expo`, MQTT/TLS `CONNECTED!`, clock from the laptop (HTTP fallback), care plan received and acknowledged |
| Inner unit (hardware, battery) | Flashed; ESP-NOW on the hotspot channel. Temperature, door and weight stored via the outer unit. |
| Pen and glucometer (hardware) | Pen doses stored. Glucometer's latest reading stored (once per outer-unit restart; see findings). |

**Still to do:**
- doctor edits a dose in the dashboard → new care plan on the outer unit
- caregiver acknowledges an alert
- the rehearsal with mobile data off

Full results, problems found and workarounds: [test-findings-2026-12-02.md](test-findings-2026-12-02.md).
