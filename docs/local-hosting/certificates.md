# Local MQTT Certificates

In the cloud, AWS IoT Core only accepted devices that presented a certificate AWS had issued.
The local Mosquitto broker works the same way, but with our **own certificate authority (CA)** instead of Amazon's.
One script creates everything.

## Step-by-step for each team member

**Every team member creates their own certificates on their own laptop.** Each laptop then has its own CA, and its own broker that only trusts it.
It takes about a minute.

1. **Get the branch:**
   ```bash
   git fetch origin
   git switch local-exhibition
   git pull
   ```
2. **Open Git Bash** in the repo root. On Windows: right-click the repo folder → *Open Git Bash here*.
3. **Check that OpenSSL is available:**
   ```bash
   openssl version          # should print OpenSSL 1.1.x or 3.x
   ```
4. **(Optional) Set your laptop IP.** If you use the standard Windows hotspot setup, skip this step: the default `192.168.137.1` is right.
   Otherwise, set `LAN_IP` in `local/.env` first (`cp local/.env.example local/.env`).
5. **Generate:**
   ```bash
   bash local/certs/generate-certs.sh
   ```
   You should see `Creating local CA ...`, three `Issuing ...` lines, and `Certificates ready`.
6. **Check the result:**
   ```bash
   ls local/certs/generated/                          # ca, broker, backend, outer (.crt + .key), broker.ip
   ls firmware/outer-unit/src/config/local_certs.h    # firmware header
   git status                                         # neither should appear (both are ignored)
   ```
7. **Done.** Start or restart the stack (see [README.md](README.md)).
   If you will connect the real outer unit to **your** laptop, flash it with **your** `local_certs.h` (see `firmware.md`).

> Already have certificates? Don't run with `--all` unless you mean to. It creates a new CA, and every outer unit flashed for your laptop then needs re-flashing.

## Who has which certificates

| Laptop | Certificates | Status |
|---|---|---|
| Arnikan's laptop | Generated (CA created 2026-12-02, broker for `192.168.137.1`) | Ready |
| Other members | Each generates their own (steps above) | Pending |

Add your row when you've generated yours.

## What gets created

`bash local/certs/generate-certs.sh` writes to `local/certs/generated/` (ignored by git):

| File | What it is | Used by |
|---|---|---|
| `ca.crt` / `ca.key` | Local certificate authority. Signs everything else. | All (`ca.key` only by the script) |
| `broker.crt` / `broker.key` | Broker's server certificate. Valid for the laptop IP, `mosquitto`, `localhost` and `127.0.0.1`. | `mosquitto` container |
| `backend.crt` / `backend.key` | Backend's client certificate (`CN=diasmart-backend`) | `backend` container |
| `outer.crt` / `outer.key` | Outer unit's client certificate (`CN=DS-OUTER-0001`) | Outer unit firmware |
| `broker.ip` | The IP the broker certificate was issued for | The script |

It also writes **`firmware/outer-unit/src/config/local_certs.h`** (ignored by git).
It has the same layout and variable names as `aws_certs.h` (`AWS_CERT_CA`, `AWS_CERT_CRT`, `AWS_CERT_PRIVATE`), so the local firmware build only swaps which file it includes (see `firmware.md`).

| Item | Value |
|---|---|
| Key type | RSA 2048, traditional `BEGIN RSA PRIVATE KEY` format. The backend's `MqttConfig` requires it. |
| CA validity | 10 years |
| Other certificates | 5 years |

## How to run it

Use **Git Bash** on Windows (it includes `openssl`), or a terminal on macOS or Linux. Run from the repo root:

```bash
bash local/certs/generate-certs.sh            # create whatever is missing (safe to rerun)
bash local/certs/generate-certs.sh --broker   # re-issue only the broker certificate
bash local/certs/generate-certs.sh --all      # delete everything and start over
```

The laptop IP comes from `LAN_IP` in `local/.env` (default `192.168.137.1`).

No `openssl` available? Run the script inside a container. The first run downloads about 10 MB.

```bash
docker run --rm -v "$PWD:/repo" -w /repo alpine:3.20 \
  sh -c "apk add --no-cache bash openssl >/dev/null && bash local/certs/generate-certs.sh"
```

After generating, restart the stack so Mosquitto and the backend pick up the files:

```bash
docker compose -f local/docker-compose.yml --env-file local/.env up -d --force-recreate mosquitto backend
```

## Important: the outer unit belongs to one laptop at a time

Each laptop has its **own CA**. The outer unit is flashed with one laptop's CA and client certificate (`local_certs.h`), so it **only connects to that laptop's broker**.

- **Developing or testing without the hardware?** Your own certificates are all you need.
- **Moving the outer unit to another laptop?** Re-flash it from that laptop, which uses that laptop's `local_certs.h`. A unit flashed for laptop A shows `certificate verify failed` on laptop B.
- **Exhibition day:** decide which laptop runs the stack, and flash the outer unit from that laptop before the event.
  - A backup laptop has two options:
    - re-flash the unit on the day (keep the USB cable and PlatformIO ready)
    - or before the event, privately copy the main laptop's whole `local/certs/generated/` folder to the backup and recreate its containers. The flashed unit then works with both laptops.
- **Never commit the `generated/` folder or `local_certs.h`, and never post them in a group chat.** They contain private keys. Both are already ignored by git.

## When to rerun

| Situation | What to do | Re-flash outer unit? |
|---|---|---|
| First setup | `generate-certs.sh` | Yes (first flash) |
| Laptop IP changed | Update `LAN_IP` in `local/.env`, then run `generate-certs.sh`. The broker certificate is re-issued automatically. | **No new certificates needed.** You still re-flash for the new broker IP (see `firmware.md`). |
| Certificates lost or leaked | `generate-certs.sh --all` | Yes |
| A different outer unit ID | `OUTER_CN=DS-OUTER-0002 bash local/certs/generate-certs.sh --all` | Yes |

The CA and client certificates don't depend on the IP. Only the broker certificate does.

## Testing the broker by hand

With the stack running, subscribe to every Dia-Smart topic from inside the broker container:

```bash
docker compose -f local/docker-compose.yml --env-file local/.env exec mosquitto \
  mosquitto_sub -h localhost -p 8883 \
  --cafile /mosquitto/certs/ca.crt --cert /mosquitto/certs/backend.crt --key /mosquitto/certs/backend.key \
  -t 'diasmart/#' -v
```

In a second terminal, publish a test message:

```bash
docker compose -f local/docker-compose.yml --env-file local/.env exec mosquitto \
  mosquitto_pub -h localhost -p 8883 \
  --cafile /mosquitto/certs/ca.crt --cert /mosquitto/certs/backend.crt --key /mosquitto/certs/backend.key \
  -t 'diasmart/test' -m 'hello'
```

The same commands without `--cert` / `--key` must fail. That shows the broker rejects unknown clients.

## Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| `mosquitto` restarts, log says `Unable to load CA certificates` or `server certificate` | `local/certs/generated/` is empty. Run the script, then recreate the containers. |
| Mosquitto log: `certificate verify failed` from the outer unit | The unit was flashed with certificates from a different CA. Re-flash with the current `local_certs.h`, or copy the original `generated/` folder back. |
| Backend log: `ClassCastException ... PEMKeyPair` | Key is in the newer PKCS#8 format (made by hand, not by the script). Regenerate with the script. |
| Backend log: `No subject alternative DNS name matching mosquitto` | Broker certificate is from an old script version. Run `generate-certs.sh --broker`. |
| Outer unit serial log: TLS error `-0x2700` / `X509 - Certificate verification failed` | Broker certificate doesn't include the IP the unit connects to (IP changed): run `generate-certs.sh --broker`. Or the unit's clock is wrong: see the time section in `firmware.md`. |
| Outer unit connects but the backend never sees data | The backend connects to MQTT only once at startup. Run `docker compose ... restart backend`. |

## How it was checked

When the script was written (Phase 2), it was tested on Windows Git Bash with OpenSSL 3.2:

- All certificates verify against the CA.
- A TLS 1.2 handshake with the outer-unit certificate succeeded, including a hostname check for `192.168.137.1`.
- A client with no certificate was rejected.
- Both client keys load with the same BouncyCastle code the backend uses (`PEMParser` → `PEMKeyPair`).
- After a `LAN_IP` change, the script re-issued only the broker certificate, and the firmware header stayed the same.
