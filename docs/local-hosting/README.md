# Dia-Smart Local Hosting Guide

This guide runs the whole Dia-Smart system on one laptop, with no AWS, for the exhibition.
Everything runs in Docker. Devices, phones and browsers connect to the laptop over its Wi-Fi hotspot.

> **Branch:** `local-exhibition` (based on `develop`).
> **Status:** tested end to end with the real hardware on 2026-12-02. See [Setup status](#setup-status).
>
> - **Already set up? Starting the system for the day:** [daily-startup.md](daily-startup.md)
> - **Test results, known issues and workarounds:** [test-findings-2026-12-02.md](test-findings-2026-12-02.md)

## What replaces what

| AWS service | Local replacement | Docker service | Port |
|---|---|---|---|
| RDS (PostgreSQL) | PostgreSQL 16 | `postgres` | 5433 (laptop only, `POSTGRES_PORT`) |
| IoT Core (MQTT over TLS) | Mosquitto 2, mutual TLS with a local CA | `mosquitto` | 8883 (hotspot network) |
| EC2 (Spring Boot API) | The same jar in a Java 21 container | `backend` | 8080 (laptop only) |
| Amplify (web dashboard) | nginx serving the built dashboard and forwarding `/api` | `web` | 80 (hotspot network) |

```
 Outer unit (ESP32-S3) ──MQTT/TLS :8883──▶ mosquitto ◀──MQTT/TLS── backend ──▶ postgres
   ▲ ESP-NOW      ▲ BLE                                                ▲
 Inner unit     Pen unit                Browser / Android app ──HTTP :80──▶ web (nginx) ──/api──┘
```

- Only the **outer unit** talks to the network. The inner unit reaches it over ESP-NOW and the pen over BLE.
- Browsers and the Android app use **one address**: `http://192.168.137.1/`. nginx forwards `/api/...` to the backend.
- `192.168.137.1` is the fixed address Windows Mobile Hotspot gives the laptop. See `network-setup.md`.

## Prerequisites

| Tool | Needed for |
|---|---|
| Docker Desktop (running) | Everything |
| Java 21 + Maven (or `mvnw`) | Building the backend jar on the laptop (default, saves data) |
| Node 22 + npm | Building the dashboard on the laptop (default, saves data) |

No Java or Node? Set `BACKEND_BUILD=runtime-source` and `WEB_BUILD=runtime-source` in `local/.env`.
Docker then builds everything itself, but downloads about 600–800 MB more the first time.

## Folder layout

```
local/
├── docker-compose.yml        # the four services
├── .env.example              # copy to .env (ignored by git)
├── docker/                   # backend and web Dockerfiles
├── nginx/default.conf        # dashboard + /api proxy
├── mosquitto/mosquitto.conf  # TLS broker config
├── certs/                    # certificate script; generated/ is ignored by git
├── scripts/                  # start/stop/status, hotspot, laptop setup, frontend build
└── db/seed.sql               # demo data, loaded on first start
```

## Quick start

Run all commands from the **repo root**.

1. **Create your settings file with random secrets.** Run this in Git Bash. It never overwrites an existing `local/.env`.
   ```bash
   [ -f local/.env ] || { R(){ openssl rand -base64 64 | tr -dc 'A-Za-z0-9' | head -c "$1"; }; \
     sed -e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(R 24)|" \
         -e "s|^JWT_SECRET=.*|JWT_SECRET=$(R 48)|" \
         -e "s|^ENCRYPTION_KEY=.*|ENCRYPTION_KEY=$(R 32)|" local/.env.example > local/.env; }
   ```
   Editing by hand instead? `cp local/.env.example local/.env`, then:
   - `JWT_SECRET` must be **at least 32 characters**.
   - `ENCRYPTION_KEY` must be **exactly 32 characters**.

   Changing `POSTGRES_PASSWORD` later only takes effect after a database reset.
2. **Generate your own TLS certificates**, once per laptop. Use Git Bash on Windows. Step-by-step: [certificates.md](certificates.md).
   ```bash
   bash local/certs/generate-certs.sh
   ```
3. **Build the backend jar** (skip if `BACKEND_BUILD=runtime-source`):
   ```bash
   cd backend/spring-api && ./mvnw package -DskipTests && cd ../..
   ```
4. **Build the dashboard** (skip if `WEB_BUILD=runtime-source`). For the Android app, see [web-and-android.md](web-and-android.md).
   ```bash
   bash local/scripts/build-frontend.sh web
   ```
5. **One-time laptop setup** (firewall, time server, hotspot): see [network-setup.md](network-setup.md).
6. **Start everything** (PowerShell). The script also starts Docker Desktop if needed and checks everything works:
   ```powershell
   powershell -ExecutionPolicy Bypass -File local\scripts\start-all.ps1
   ```
   The plain Docker equivalent: `docker compose -f local/docker-compose.yml --env-file local/.env up -d --build`.
7. **Open the dashboard** at `http://localhost/` on the laptop, or `http://192.168.137.1/` from a phone on the hotspot.

## Everyday commands

**Scripts (PowerShell):**

| Task | Command |
|---|---|
| Start + checks | `local\scripts\start-all.ps1` (add `-Build` to rebuild the jar and dashboard first) |
| Status + checks | `local\scripts\status.ps1` |
| Stop (keeps data) | `local\scripts\stop-all.ps1` |
| **Reset the database** | `local\scripts\stop-all.ps1 -ResetData`, then `start-all.ps1` |
| Hotspot | `local\scripts\hotspot.ps1 -Status / -Start / -Stop` |

Run each script as `powershell -ExecutionPolicy Bypass -File <script>`. Details: [network-setup.md](network-setup.md).

**Docker directly.** Shortcut used below, to save typing:

```bash
alias dsl='docker compose -f local/docker-compose.yml --env-file local/.env'
```

| Task | Command |
|---|---|
| Start / update | `dsl up -d --build` |
| Status and health | `dsl ps` |
| Follow logs | `dsl logs -f backend` (or `mosquitto`, `postgres`, `web`) |
| Stop (keeps data) | `dsl down` |
| Restart backend after a new jar | `dsl up -d --build backend` |
| **Reset the database** (deletes all data, reloads schema and seed) | `dsl down -v` then `dsl up -d` |
| Open a SQL shell | `dsl exec postgres psql -U postgres -d diasmart` |

The containers have `restart: unless-stopped`, so they start again by themselves when Docker Desktop starts.

## Backend configuration (`local` profile)

The backend runs with `SPRING_PROFILES_ACTIVE=local`, which uses [application-local.yml](../../backend/spring-api/src/main/resources/application-local.yml).
In Docker, `docker-compose.yml` sets every value from `local/.env`.

| Setting | Environment variable | Docker value |
|---|---|---|
| Database | `DB_URL`, `DB_USERNAME`, `DB_PASSWORD` | `postgres:5432/diasmart` |
| MQTT broker | `MQTT_BROKER` | `ssl://mosquitto:8883` |
| MQTT certificates | `MQTT_CA_CERT`, `MQTT_CLIENT_CERT`, `MQTT_CLIENT_KEY` | `certs/ca.crt`, `certs/backend.crt`, `certs/backend.key` |
| JWT secret / lifetime | `JWT_SECRET`, `JWT_EXPIRATION_MS` | from `.env` / 12 hours |
| Encryption key | `ENCRYPTION_KEY` | from `.env` |
| Allowed web origins (CORS) | `APP_CORS_ALLOWED_ORIGINS` | laptop IP, `localhost`, the Android app |
| Timezone | `APP_TIMEZONE` (sets `TZ` and `-Duser.timezone`) | `Asia/Colombo` |

What changed in the backend code (the cloud setup still works as before):
- `MqttConfig` reads the certificate paths from settings (`mqtt.tls.*`). The defaults are still the AWS file names.
- `CorsConfig` reads the allowed origins from `app.cors.allowed-origins`. The default is still the cloud list.

### Running the backend outside Docker (for development)

1. Start only the database and broker:
   ```bash
   dsl up -d postgres mosquitto
   ```
2. Run the backend from `backend/spring-api` with the database password from `local/.env`:
   ```bash
   SPRING_PROFILES_ACTIVE=local DB_PASSWORD=<from local/.env> \
   JWT_SECRET=<from local/.env> ENCRYPTION_KEY=<from local/.env> ./mvnw spring-boot:run
   ```
   The defaults in `application-local.yml` point to `localhost:5433` (the Docker database), `ssl://localhost:8883` and `local/certs/generated/`.

> **Watch out:** `backend/spring-api/.env` (if you have one) is loaded automatically and may still contain the **AWS** values.
> Variables you set in the terminal take priority over it, but anything you don't set falls back to it.
> Set everything listed above, or rename that file while working locally.
> Docker isn't affected: the `.env` file is never copied into the image.

## How the database is created

On the **first start only** (empty `pgdata` volume), PostgreSQL runs these files in order:

1. `database/diasmart_rds_final_schema.sql`
2. `database/manual_rds/part1` … `part4` (safe to rerun; every change is guarded)
3. `local/db/seed.sql` (demo users, patient and devices)

After a schema or seed change, reset the database (`dsl down -v`, then `dsl up -d`) to apply it.

## Data usage

First setup with the default (laptop-built) mode downloads about **200 MB** of Docker images. After that, nothing is downloaded, and the stack runs fully offline.

To avoid using mobile data, one teammate can export the images to a USB drive:

```bash
docker save postgres:16-alpine eclipse-mosquitto:2 nginx:alpine eclipse-temurin:21-jre-alpine -o diasmart-images.tar
docker load -i diasmart-images.tar   # on the other laptop
```

## Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| `mosquitto` keeps restarting | Certificates missing. Generate them (step 2). |
| `backend` exits on start | Check `dsl logs backend`. Usually a wrong `JWT_SECRET` / `ENCRYPTION_KEY` length, or missing certificates. |
| Backend running but no device data | The backend connects to MQTT only once at start. Restart it after the broker is fixed: `dsl restart backend`. |
| `web` fails: port 80 in use | Set `WEB_PORT=8081` in `local/.env` and open `http://localhost:8081/`. |
| `COPY target/... not found` | Build the jar first (step 3), or use `BACKEND_BUILD=runtime-source`. |
| `COPY dist/ not found` | Build the dashboard first (step 4), or use `WEB_BUILD=runtime-source`. |
| Schema change not applied | Init scripts run only on an empty volume. Reset the database. |

## Setup status

| Phase | Area | Status | Guide |
|---|---|---|---|
| 1 | Docker stack | Done, verified | this file |
| 2 | TLS certificates | Done, verified (broker accepts the device certificate, rejects clients without one) | [certificates.md](certificates.md) |
| 3 | Backend `local` profile, configurable certificates and CORS | Done, verified (187 unit tests pass; MQTT over TLS connects) | [Backend configuration](#backend-configuration-local-profile) |
| 4 | Demo data (seed) | Done, verified (loads on first start; all demo logins work) | [database.md](database.md) |
| 5 | Local firmware builds (outer and inner) and laptop time server | Done, verified on hardware (outer + inner flashed; HTTP time fallback added) | [firmware.md](firmware.md) |
| 6 | Dashboard and Android app | Web done, verified. Android APK **deferred** (setup ready, build not run). | [web-and-android.md](web-and-android.md) |
| 7 | Hotspot, firewall and start scripts | Done, verified (admin setup, hotspot, start/stop/status) | [network-setup.md](network-setup.md) |
| 8 | Exhibition-day checklist and full test | Hardware test done 2026-12-02; doctor care-plan edit and no-internet run still to test | [exhibition-checklist.md](exhibition-checklist.md), [test-findings-2026-12-02.md](test-findings-2026-12-02.md) |

Known issues and workarounds (for example **reset the outer unit before each glucometer demo**): [test-findings-2026-12-02.md](test-findings-2026-12-02.md).
Demo logins: see [database.md](database.md) (password `DiaSmart@2026`).
