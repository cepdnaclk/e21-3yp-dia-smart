# Daily Startup Guide (laptop already set up)

The routine for starting the local Dia-Smart system **on a laptop that has already been set up once**: certificates generated, `local/.env` created, `setup-laptop.ps1` run, hotspot configured, units flashed.
It was written from the full test on 2026-12-02. First-time setup is in [README.md](README.md).

**Time needed:** about 10 minutes.
**Run every command from the repo root** (`E:\3YP\e21-3yp-dia-smart`) in a normal PowerShell, unless it says admin.

## What persists, and what you redo each time

| Thing | Persists? | Redo each day? |
|---|---|---|
| Certificates, `local/.env`, demo data, recorded data | Yes | No |
| Firewall rules and time server (`setup-laptop.ps1`) | Yes | No |
| Hotspot name / password / band (`DiaSmart-Expo`, 2.4 GHz) | Yes | No, but **start** it each time |
| Docker containers | Restart by themselves when Docker Desktop starts | Just check them |
| Firmware on the outer and inner units | Yes | No |

## 1. Laptop network (do this first)

1. **Connect the laptop to the phone hotspot, not campus Wi-Fi.**
   - The laptop's Wi-Fi card runs `DiaSmart-Expo` on the **same band and channel** as the network it's joined to.
   - Campus Wi-Fi (`UoP-WiFi`) is **5 GHz**, which the ESP32 units can't see.
   - The phone hotspot must be set to **2.4 GHz** (on the phone: Mobile Hotspot → Band → 2.4 GHz).
   - USB tethering or Ethernet also work, and are even better.
2. **Check the band:**
   ```powershell
   netsh wlan show interfaces | Select-String 'SSID|Band|Channel'
   ```
   It must say **Band : 2.4 GHz**.
3. **Start the exhibition hotspot.** It switches off whenever the laptop changes its internet connection, so start it **after** step 1:
   ```powershell
   powershell -ExecutionPolicy Bypass -File local\scripts\hotspot.ps1 -Start
   ```
   Expect `[OK] Laptop has 192.168.137.1`.

## 2. Server stack

1. **Fresh demo data (optional)?** This deletes yesterday's test readings and reloads the demo history so it ends today:
   ```powershell
   powershell -ExecutionPolicy Bypass -File local\scripts\stop-all.ps1 -ResetData
   ```
   - It asks you to type `RESET`.
   - **Do this before a demo**, not in the middle of testing.
   - It also removes the two fake glucose readings (123 / 131) and the wrong-time pen doses from 2026-12-02.
2. **Start and check everything.** The script also starts Docker Desktop if needed:
   ```powershell
   powershell -ExecutionPolicy Bypass -File local\scripts\start-all.ps1
   ```
   **All lines must be `[OK]`**, including the hotspot, firewall and time-server lines.
3. **Open the dashboard:** `http://localhost/`, logging in as `caregiver@diasmart.local` / `DiaSmart@2026`.

## 3. Devices: this order matters

| # | Device | How | Wait for |
|---|---|---|---|
| 1 | **Outer unit** | USB to the laptop (or its own power) | Serial log: `CONNECTED!` and `[TIME] Time: <today>`. About 20 s. |
| 2 | **Inner unit** | Battery (doesn't need the laptop) | New temperature / door readings on the dashboard within ~10 s |
| 3 | **Pen unit** | Switch on **after** the outer unit is connected | Pen gets the correct time from the outer unit. Doses then show the right time. |
| 4 | **Glucometer** | Just switch it on (it fetches its latest stored reading automatically) | New reading on the dashboard |

**Watching the outer unit's log (optional):**
```powershell
pio device monitor -b 115200 -p COM15
```
Close it again before re-flashing.

**On the tested laptop:** outer unit = **COM15**, inner unit = **COM8** (when on USB). Your ports may change if you use a different USB socket.

## 4. Known quirks (no code fixes yet; work around them)

| Quirk | What you see | Do this |
|---|---|---|
| **Glucometer syncs once per outer-unit restart** | The first glucometer sync after a restart works. After that, the outer unit stops making new Bluetooth connections, and the pen keeps re-sending its last dose. | **Press the outer unit's reset button** before each glucometer demo, wait ~20 s, then switch on the glucometer. |
| `[NTP] Sync failed` in the outer unit's log | Normal on this laptop (the firewall blocks the Windows time server). | Nothing. The next line, `[TIME] Clock set from http://192.168.137.1/`, sets the clock. |
| Dashboard's "latest" dose or glucose isn't the newest | The dashboard picks the item with the **latest timestamp**. A device with a wrong clock can produce "future" items that stay on top. | Start the outer unit before the pen. Clear test data with `stop-all.ps1 -ResetData`. |
| Many "Storage temperature too high" alerts | The inner unit is at room temperature (~28 °C), outside 2–8 °C. | Correct behaviour. Put the inner unit somewhere cool, or acknowledge the alerts. |
| Alert text shows `Â°C` | A small character-encoding bug in the backend's alert message | Cosmetic; ignore. |

## 5. Quick checks during the day

```powershell
powershell -ExecutionPolicy Bypass -File local\scripts\status.ps1
```

Live MQTT traffic (optional, in a second window):
```powershell
docker compose -f local/docker-compose.yml --env-file local/.env exec mosquitto mosquitto_sub -h localhost -p 8883 --cafile /mosquitto/certs/ca.crt --cert /mosquitto/certs/backend.crt --key /mosquitto/certs/backend.key -t "diasmart/#" -v
```

Latest readings straight from the database:
```powershell
docker compose -f local/docker-compose.yml --env-file local/.env exec postgres psql -U postgres -d diasmart -c "SELECT measured_at, glucose_value_mg_dl FROM glucose_readings ORDER BY created_at DESC LIMIT 3;"
```

## 6. Still to test

- [ ] **Doctor → care plan:** log in as `doctor@diasmart.local`, change a dose, send the care plan. The outer unit's log should show `Care Plan received` / `ACK delivered`, and its screen the new plan.
- [ ] **Caregiver → alerts:** acknowledge the "Insulin running low" alert, and check the status changes.
- [ ] **No-internet rehearsal:** turn off the phone's mobile data. Does `hotspot.ps1 -Start` still work, and do the units still get the time and connect?

## 7. Shutting down

```powershell
powershell -ExecutionPolicy Bypass -File local\scripts\stop-all.ps1
powershell -ExecutionPolicy Bypass -File local\scripts\hotspot.ps1 -Stop
```

Data is kept for next time.
