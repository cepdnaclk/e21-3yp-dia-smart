# Local Hosting Test Findings (2026-12-02)

Results of the first full test of the local (no-AWS) setup with the real hardware, on one team laptop.
For everyone running the system on their own laptop, or working on the firmware.

**Summary:** the whole system works locally:
- server stack
- outer unit over MQTT/TLS
- inner unit
- pen doses
- glucometer readings
- care-plan delivery to the device

Five setup problems were found and solved; the fixes are already in the repo or the docs.
Three **existing firmware/device issues** were found. They aren't caused by local hosting and are **not fixed yet** (we chose not to change working code close to the exhibition); each has a workaround.

## What was tested

| Area | Result |
|---|---|
| Docker stack (`start-all.ps1`): postgres, mosquitto, backend, web | All healthy, every check `[OK]` |
| Demo data and logins (patient, caregiver, doctor, admin) | Working |
| Simulated device → MQTT/TLS → backend → database | Working |
| Broker security (client without a certificate) | Rejected (correct) |
| Backend → device care plan (`generate-send`) | Arrives on the device topic, in `Asia/Colombo` time |
| Broker restart / full stop-start | Backend reconnects by itself; data kept |
| Phone browser on the hotspot → `http://192.168.137.1/` | Working |
| **Outer unit (real hardware):** Wi-Fi, MQTT/TLS, care plan received + acknowledged | Working |
| **Inner unit (real hardware, on battery) → ESP-NOW → outer unit** | Working; temperature, door and weight stored |
| **Pen unit → BLE → outer unit** | Doses stored |
| **Glucometer → BLE → outer unit** | Latest reading stored (98 mg/dL, with the meter's own measurement time) |
| Doctor edits a dose in the dashboard → outer unit | Not tested yet |
| Run with the phone's mobile data off | Not tested yet |

## Setup problems found and solved

### 1. Port 5432 already taken (a PostgreSQL install on the laptop)
- **Symptom:** `start-all.ps1` failed with `ports are not available ... 127.0.0.1:5432 ... access permissions`.
- **Cause:** a PostgreSQL server installed directly on the laptop already uses 5432.
- **Fix (in repo):** the Docker database is published on **5433** on the laptop side (`POSTGRES_PORT` in `local/.env`). Containers still talk to each other on 5432 inside Docker.
- **For you:** pgAdmin / DBeaver connect to `localhost:5433`.

### 2. Hotspot follows the band of the network the laptop is on
- **Symptom:** the hotspot said "2.4 GHz", but the laptop was on campus Wi-Fi (`UoP-WiFi`, **5 GHz**, channel 48).
- **Cause:** one Wi-Fi card can only use one channel at a time, so it runs `DiaSmart-Expo` on the same band and channel as the network it's joined to. ESP32 units can't see 5 GHz.
- **Fix (in docs):** share a **2.4 GHz** source: a phone hotspot set to 2.4 GHz (tested; channel 1), USB tethering, or Ethernet. Check with `netsh wlan show interfaces` (must say `Band : 2.4 GHz`).
- **Also:** the hotspot switches **off** whenever the laptop changes its internet connection. Run `hotspot.ps1 -Start` again afterwards.

### 3. Windows Firewall blocks the laptop's NTP time server for hotspot devices
- **Symptom:** the outer unit logged `[NTP] Sync failed`, and its timestamps were `1970-01-01...`.
- **What we tried:**
  - an allow rule for UDP 123: no change
  - a rule scoped to the `w32time` service: no change
  - firewall **off**: NTP worked. So the firewall is the cause, even with allow rules (probably Windows service-hardening rules).
- **Also learned:** the ESP32's time client never moves on to `pool.ntp.org` while the first server (the laptop) stays silent.
- **Fix (in repo, local firmware build only):** if NTP gets no answer within 10 s, the outer unit sets its clock from the **`Date` header of the laptop's web server** (`http://192.168.137.1/`, accurate to ~1 s). It works with the firewall on. Log line: `[TIME] Clock set from http://192.168.137.1/ ...`. The AWS build doesn't include this code.

### 4. PowerShell scripts must be run from the repo root
- **Symptom:** `The argument 'local\scripts\hotspot.ps1' to the -File parameter does not exist`.
- **Fix:** `cd E:\3YP\e21-3yp-dia-smart` (your repo path) first. An admin PowerShell starts in `C:\WINDOWS\system32`.

### 5. Saved Wi-Fi on the units
- **What happens:** both the outer and inner units first try the Wi-Fi saved from earlier app provisioning (`Saved credentials failed`), then fall back to the network built into the local firmware (`DiaSmart-Expo`). This adds ~10–20 s to boot, but works.
- **Nothing to fix.** Re-provisioning both units to `DiaSmart-Expo` from the app would make boot faster.

## Existing firmware/device issues (not fixed; workarounds)

### A. Glucometer syncs only once per outer-unit restart (Bluetooth loop freezes)
- **Symptoms:**
  - After the first glucometer session, the outer unit's Bluetooth loop stops. No `Glucometer session finished`, no more scanning, so later glucometer readings aren't fetched.
  - The pen keeps re-sending its last dose, because pen acknowledgements are sent from the same frozen loop. The outer unit ignores the repeats, so only one dose is stored.
  - Pen dose notifications, inner-unit data and MQTT keep working.
- **Likely cause:** with the pen and glucometer connected **at the same time**, a blocking Bluetooth call in the loop (a pen acknowledgement write or `getRssi()`) waits forever. The ESP32 Arduino BLE library waits without a timeout. The repo's `firmware-parallel-ble-glucometer-summary.md` already listed the two-device test as pending.
- **Workaround:** **reset the outer unit** before each glucometer demo, wait ~20 s, then switch on the glucometer. Confirmed working: the reset reconnects Wi-Fi, MQTT, pen and glucometer by itself, and the glucometer's latest reading arrives.
- **Proper fix (later, carefully tested):** add timeouts around the blocking BLE calls in `firmware/outer-unit/src/managers/ble_manager.cpp`, or avoid GATT calls on one client while the other is busy.

### B. Pen unit's clock can be wrong until it connects to the outer unit
- **Symptom:** the first two pen doses were stamped ~20 minutes in the **future**. Later doses were correct (about 40 s before arrival).
- **Cause:** the pen records doses with its own clock. The outer unit corrects that clock when the pen connects (`Pen time sync sent`).
- **Effect:** the dashboard's "latest dose" is the dose with the latest timestamp, so a future-dated test dose stays "latest" and hides newer real doses until that time passes.
- **Workaround:** switch on the **outer unit first** and wait for `CONNECTED!`, **then** the pen. Clear test data with `stop-all.ps1 -ResetData`.

### C. "Latest" items are chosen by device timestamp
The dashboard's latest glucose and latest dose are picked by measurement/injection time, not by arrival time. Old records sent late (for example a stored glucometer reading dated 13 Sept, glucometer record 368) don't show as latest, and wrongly dated ones can. This is expected given the design. Just keep device clocks right (see B).

## Smaller observations

- **Alert text encoding:** alert messages show `28.625Â°C` instead of `28.625°C`. Cosmetic; it's in the backend's alert message text.
- **Many temperature alerts during testing:** the inner unit on a desk reads ~28 °C, so the system correctly raises "Storage temperature too high". Keep the inner unit cool during demos, or acknowledge the alerts.
- **Outer unit log still says "delivered to AWS"** after each MQTT publish. That's just the old log text; it really goes to the laptop broker.
- **Frontend unit tests:** all 16 Vitest files fail to load (`Cannot read properties of undefined (reading 'config')`), **before and after** the local-hosting changes. This is an existing test-setup issue.
- **Android APK:** not built (deferred). It needs a one-time ~50–150 MB Gradle download. The setup is ready (`build-frontend.sh android`).
- **Test data left in the tested laptop's database:** two fake glucose readings (123, 131) and wrong-time pen doses. Cleared by `stop-all.ps1 -ResetData`.

## What each teammate should do

1. Pull `local-exhibition` and follow [README.md](README.md) (first-time setup), using **your own** certificates ([certificates.md](certificates.md)).
2. On the day: follow [daily-startup.md](daily-startup.md).
3. **Use a 2.4 GHz internet source for the hotspot**, never 5 GHz campus Wi-Fi.
4. **Power order:** outer unit → inner unit → pen → glucometer.
5. **Before each glucometer demo, reset the outer unit** (issue A).
6. Report new findings by adding to this file.
