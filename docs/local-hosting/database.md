# Local Database and Demo Data

The local PostgreSQL database is created automatically the first time the stack starts.
It contains the full Dia-Smart schema plus a ready-made demo patient with two weeks of history, so the dashboard has real-looking data from the first login.

## Demo logins

Password for **all** accounts: **`DiaSmart@2026`**

| Email | Role | What to show with it |
|---|---|---|
| `patient@diasmart.local` | Patient (Sunil Perera, 74, Type 2) | Own dashboard, doses, glucose, reminders |
| `caregiver@diasmart.local` | Caregiver (Nimali Perera, daughter) | Monitoring a parent, acknowledging alerts |
| `doctor@diasmart.local` | Doctor (Dr. Kumari Fernando) | Viewing the patient, editing the prescription and schedule |
| `admin@diasmart.local` | Admin | Device kits, buyers, device health, users |

These are local demo accounts only; the password is public in this repo. Never reuse it anywhere real.

## What the demo data contains

Everything is relative to **the moment the database was created**: the last 14 days, up to "now", in Sri Lanka time.

| Data | Details |
|---|---|
| Patient | `patient_id = 1`. The firmware sends `PATIENT_ID 1`, so this must stay patient 1. Target glucose 70–180 mg/dL. |
| Access | Patient (self), caregiver and doctor are all linked to patient 1. The doctor can edit prescriptions. Accepted relationship requests are included. |
| Prescription | *Mixtard 30 Penfill*, premixed insulin, twice a day |
| Dose schedule | Morning 07:30 (16 U, window 06:30–09:30) and Evening 19:30 (18 U, window 18:30–21:30) |
| Dose history | 14 days from the pen unit. Mostly on time, with one **late** dose (5 days ago, morning), one **early** dose (9 days ago, evening) and one **missed** dose (2 days ago, evening). |
| Glucose | Fasting each morning, before dinner each evening, bedtime every other day. One **low** (64 mg/dL, 6 days ago) and one **high** (248 mg/dL, 3 days ago). |
| Insulin storage | Inner-unit temperature every 30 minutes (4–6 °C). A **warm spell to ~9 °C** yesterday 14:00–15:30. The door opens at dose times. |
| Insulin left | New cartridge 7 days ago, now about **18 % left** (LOW) |
| Device health | Battery, signal strength and online status for the four kit devices over the last 2 days |
| Alerts | Low glucose (resolved), high glucose (acknowledged), missed dose (acknowledged), storage too warm (resolved), **insulin running low (open)** |

### Device kits

| Kit | Devices | State | Use |
|---|---|---|---|
| `KIT-DEMO-0001` | `DS-OUTER-0001`, `DS-INNER-0001`, `DS-CAP-0001`, `DS-GLU-0001` | **Activated** for patient 1 | The real hardware. Live data from the units joins the demo history. |
| `KIT-DEMO-0002` | `DS-OUTER-0002`, `DS-INNER-0002`, `DS-CAP-0002`, `DS-GLU-0002` | Not activated (buyer John Silva) | Shows **kit activation** live. |

**Live activation demo:** register a new patient account in the app, open device activation, and enter the four `…-0002` device IDs.

## Reset before the exhibition

The demo history ends at the moment the database was created. If you create it a week early, the charts end a week ago.
**Reset the database on the morning of the exhibition** (or the evening before):

```bash
docker compose -f local/docker-compose.yml --env-file local/.env down -v
docker compose -f local/docker-compose.yml --env-file local/.env up -d
```

`down -v` deletes **all** local data, including anything recorded during rehearsals. The schema and demo data reload on the next start, which takes a few seconds.

## Looking at the data

SQL shell:

```bash
docker compose -f local/docker-compose.yml --env-file local/.env exec postgres psql -U postgres -d diasmart
```

Useful queries:

```sql
SELECT email, role, is_active FROM app_users;
SELECT device_uid, device_type, status, patient_id, last_seen_at FROM devices ORDER BY device_uid;
SELECT measured_at, glucose_value_mg_dl, meal_context FROM glucose_readings ORDER BY measured_at DESC LIMIT 10;
SELECT injected_at, dose_units, dose_status FROM dose_events ORDER BY injected_at DESC LIMIT 10;
SELECT alert_type, status, title FROM alerts ORDER BY first_detected_at DESC;
```

**pgAdmin / DBeaver:** connect to host `localhost`, port `5433` (`POSTGRES_PORT` in `local/.env`; not 5432, which a locally installed PostgreSQL may already use), database `diasmart`, user `postgres`, with the password from `POSTGRES_PASSWORD` in `local/.env`.
The database port is only open on the laptop itself, not on the hotspot network.

## How it's built

On the first start (empty `pgdata` volume), the `postgres` container runs, in order:

| Order | File | Contents |
|---|---|---|
| 01 | `database/diasmart_rds_final_schema.sql` | Full schema (also inserts buyer *John Silva*) |
| 02–05 | `database/manual_rds/part1` … `part4` | Kit model, activation security, Wi-Fi commands, provisioning acks. Safe to rerun: every change is guarded. |
| 90 | `local/db/seed.sql` | Demo users, patient, kits, devices and history |

- **Passwords:** hashed inside PostgreSQL with `crypt(..., gen_salt('bf', 10))`. That is BCrypt, the same algorithm and cost the backend's `BCryptPasswordEncoder` uses.
- **Repeatable:** the seed calls `setseed(...)`, so the "random" variation is the same on every reset.
- **If a script fails,** PostgreSQL stops and the container exits. Check `docker compose ... logs postgres`, fix the script, then reset.

## Changing the demo data

- **Edit `local/db/seed.sql`, then reset the database.** Keep patient 1 and the `…-0001` device IDs: the firmware depends on them.
- **Changing a password:** replace `'DiaSmart@2026'` in the `crypt(...)` calls, and update the table at the top of this file.
- **Adding a user:** it's easier to register through the app. Doctor accounts start **inactive** and need an admin to activate them.

## Timezone

The backend container runs in `Asia/Colombo` (`APP_TIMEZONE` in `local/.env`). The dose-schedule code decides what "today" means using the server's timezone, and Docker's default is UTC, which would roll the day over at 05:30 Sri Lanka time.
Timestamps in the database are stored with their timezone, so nothing is lost either way.
