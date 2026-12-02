# Network Setup (Hotspot, Firewall, Start Scripts)

At the exhibition, **the laptop is the Wi-Fi network.** Windows Mobile Hotspot creates the network `DiaSmart-Expo`, and the laptop always has the address **`192.168.137.1`** on it.
That fixed address is what the firmware, the broker certificate and the dashboard use.

```
   Phone (internet source, optional for the demo itself)
     │  USB tethering, or the laptop joins the phone's Wi-Fi hotspot
     ▼
   Laptop ── Windows Mobile Hotspot "DiaSmart-Expo" (2.4 GHz) ── laptop = 192.168.137.1
     │            ├── Outer unit (ESP32-S3)  → MQTT 8883, NTP 123
     │            ├── Inner unit (ESP32)     → only to lock its Wi-Fi channel
     │            └── Phones / other laptops → http://192.168.137.1/
     └── Docker: postgres · mosquitto · backend · web
```

## One-time setup (each laptop)

Do this once, before the exhibition. It takes about 10 minutes.

1. **Firewall and time server.** Open PowerShell with **Run as administrator**, go to the repo, and run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File local\scripts\setup-laptop.ps1
   ```
   This opens three ports to the hotspot network:

   | Rule | Port | For |
   |---|---|---|
   | `DiaSmart-Web` | TCP 80 (or `WEB_PORT`) | dashboard and API |
   | `DiaSmart-MQTT` | TCP 8883 | MQTT |
   | `DiaSmart-NTP` | UDP 123 | time server |

   It also turns on the laptop's time server. To undo everything, run it again with `-Undo`.
2. **Hotspot name, password and band.** Connect the laptop to an internet source first (for example the phone), then run in a normal PowerShell:
   ```powershell
   powershell -ExecutionPolicy Bypass -File local\scripts\hotspot.ps1 -Configure
   ```
   This sets **`DiaSmart-Expo` / `DiaSmart2026`** on the **2.4 GHz** band.
   ESP32 units can't see 5 GHz networks, and the firmware's local builds expect exactly this name and password.
3. **Turn off hotspot power saving** (Settings app, one time): *Settings → Network & internet → Mobile hotspot* → **Power saving: Off**.
   Otherwise Windows switches the hotspot off when no device is connected, for example while the outer unit reboots.
4. **Check:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File local\scripts\hotspot.ps1 -Status
   ```
   It should show the name `DiaSmart-Expo` and band `TwoPointFourGigahertz`.

The same settings by hand: *Settings → Network & internet → Mobile hotspot* → **Share my connection from** = the phone connection, **Share over** = Wi-Fi, **Edit** → name `DiaSmart-Expo`, password `DiaSmart2026`, band **2.4 GHz**.

## Exhibition-day order

1. **Internet source:** connect the laptop to the phone (USB tethering is the most reliable; the phone's Wi-Fi hotspot also works).
2. **Hotspot on:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File local\scripts\hotspot.ps1 -Start
   ```
3. **Stack up:** start Docker Desktop is optional, since the script starts it if needed. Then run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File local\scripts\start-all.ps1
   ```
4. **Power on the units:** outer first, then inner and pen. Watch the dashboard for live data.
5. **Phones and visitors:** join `DiaSmart-Expo` and open `http://192.168.137.1/`.

## Start, stop and status scripts

All run in a normal (non-admin) PowerShell from anywhere in the repo.

| Script | What it does |
|---|---|
| `local\scripts\start-all.ps1` | Checks settings, certificates and builds. Starts Docker Desktop if needed. Runs `docker compose up -d --build`, waits for the services to be healthy, then runs the checks below. |
| `start-all.ps1 -Build` | Also rebuilds the backend jar and the dashboard first |
| `start-all.ps1 -RestartBackend` | Restarts only the backend. Use it when the backend started before MQTT worked. |
| `local\scripts\status.ps1` | Shows the containers and runs the checks. Changes nothing. |
| `local\scripts\stop-all.ps1` | Stops everything. **Data is kept.** |
| `stop-all.ps1 -ResetData` | Stops everything and **deletes all data**. Demo data reloads on the next start. Asks you to type `RESET`. |
| `local\scripts\hotspot.ps1 -Status / -Configure / -Start / -Stop` | Windows Mobile Hotspot control |
| `local\scripts\setup-laptop.ps1 [-Undo]` | One-time firewall and time server setup (admin) |

**Checks run by `start-all` and `status`:**

| Check | Failure means |
|---|---|
| postgres / mosquitto / backend healthy, web running | A container failed. Check `docker compose ... logs <service>`. |
| Dashboard answers at `http://localhost/` | `web` container or build problem |
| **Demo login works** (`patient@diasmart.local`) | The whole web → backend → database path is broken, or the database wasn't seeded |
| Backend log says `connected to MQTT broker` | Certificate problem, or the backend started before the broker. Use `-RestartBackend`. |
| Laptop has `192.168.137.1`, port 8883 reachable | Hotspot off (warning only) |
| Firewall rules, time server | `setup-laptop.ps1` not run yet (warning only) |

## If the Windows hotspot can't be used (fallback)

Some Wi-Fi adapters or company-managed laptops can't run Mobile Hotspot.
In that case, **put everything on the phone's hotspot** (2.4 GHz). The laptop then gets a changing address from the phone, so:

1. **Find the laptop's IP:** connect it to the phone hotspot and run `ipconfig`, for example `192.168.43.120`.
   Optionally set it as a static IP in the Wi-Fi adapter settings, so it doesn't change between sessions.
2. **Update the settings:**
   - set `LAN_IP=<that IP>` in `local/.env`
   - re-issue the broker certificate: `bash local/certs/generate-certs.sh`
   - in `firmware/outer-unit/platformio.ini` (`[env:esp32-s3-local]`), set the broker and first NTP server to that IP, and set the Wi-Fi name and password to the phone hotspot's (also in the inner unit's local build)
3. **Re-flash** the outer and inner units, and restart the stack.

The browser dashboard needs no change, because it uses a relative address.
Note that Android 11+ phones may pick a **new subnet each time** the hotspot starts, which is why this is only the fallback.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `hotspot.ps1`: *No internet connection to share* | Windows only shares an existing connection. Connect to the phone (USB tethering or Wi-Fi) first. |
| Hotspot turns itself off | Power saving is on. Turn it off (setup step 3). |
| ESP32 units don't find `DiaSmart-Expo` | The band is 5 GHz or Auto. Run `hotspot.ps1 -Configure`, or set 2.4 GHz in Settings. |
| Band says 2.4 GHz but ESP32s still don't see the hotspot | The laptop is sharing a **5 GHz Wi-Fi** network (for example campus Wi-Fi on 5 GHz; check with `netsh wlan show interfaces`). One Wi-Fi card runs the hotspot on the same band and channel as the network it's joined to. Share from **phone USB tethering or Ethernet** instead, disconnect the Wi-Fi network, then rerun `hotspot.ps1 -Configure` and `-Start`. |
| Laptop doesn't have `192.168.137.1` while the hotspot is on | Another adapter or VPN uses that range, or Internet Connection Sharing was changed. Disconnect the VPN and restart the hotspot. Last resort: the fallback setup. |
| Phone on the hotspot can't open the dashboard | Firewall rules missing (`setup-laptop.ps1`), or the phone left the Wi-Fi because of "no internet". Choose *Stay connected*. |
| Outer unit: `[NTP] Sync failed` | Time server not enabled (`setup-laptop.ps1`), or UDP 123 is blocked |
| Port 80 already in use | Set `WEB_PORT=8081` in `local/.env`, rerun `setup-laptop.ps1` (firewall), and use `http://192.168.137.1:8081/` |
| `running scripts is disabled on this system` | Run scripts as shown, with `powershell -ExecutionPolicy Bypass -File ...` |

## How it was checked

When these scripts were written (Phase 7):
- **All scripts parse** in Windows PowerShell 5.1.
- **`hotspot.ps1 -Status`** read the real hotspot configuration on the development laptop (including the band).
- **`status.ps1`** correctly reported Docker not running.
- **Not run yet:** `setup-laptop.ps1` (needs admin), `hotspot.ps1 -Configure/-Start` (change the laptop's network), and `start-all.ps1` with Docker. These are part of the Phase 8 end-to-end test.
