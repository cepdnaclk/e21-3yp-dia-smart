# Web Dashboard and Android App (Local Hosting)

The dashboard is one React app with two local build modes:

| Build mode | Used for | API address baked in | Env file |
|---|---|---|---|
| `exhibition` | Browser dashboard, served by the Docker `web` service (nginx) | `/api/v1`: same server as the page | `frontend/web-dashboard/.env.exhibition` |
| `exhibition-android` | Android app (Capacitor APK) | `http://192.168.137.1/api/v1` | `frontend/web-dashboard/.env.exhibition-android` |

The normal cloud build (`npm run build`, using `.env`) is unchanged.

## How requests flow

```
Browser at http://localhost/ or http://192.168.137.1/
   └─ GET /api/v1/...  → nginx (web container) → backend:8080

Android app (page runs at https://localhost inside the phone)
   └─ GET http://192.168.137.1/api/v1/...  → nginx (web container) → backend:8080
```

- **The browser build uses a relative path**, so it works on **any** laptop IP and from the laptop itself (`http://localhost/`) with no CORS setup.
  - To allow this, `api.ts` now accepts a path starting with `/`, as well as a full URL.
- **The Android app needs the full laptop address.** Three settings let it call plain `http://` from its `https://localhost` page:
  - `android/app/src/main/res/xml/network_security_config.xml` allows plain-HTTP traffic to `192.168.137.1`.
  - `capacitor.config.ts` turns on `allowMixedContent`, but only when synced with `DIASMART_LOCAL=1`. Cloud builds stay as before.
  - The backend's local CORS list includes the app's origin `https://localhost`.

## Build the web dashboard

Needed before `docker compose up` when `WEB_BUILD=runtime-prebuilt` (the default):

```bash
bash local/scripts/build-frontend.sh web
# same as: cd frontend/web-dashboard && npm run build -- --mode exhibition
```

Then (re)start the `web` container so it picks up the new `dist/`:

```bash
docker compose -f local/docker-compose.yml --env-file local/.env up -d --build web
```

Open `http://localhost/` on the laptop, or `http://192.168.137.1/` from a phone or laptop on the hotspot.

## Build the Android app (APK)

> **Status: deferred.** The team decided the mobile app isn't required for now; the browser dashboard covers the demo.
> Everything below is ready to use when needed. The code and config changes are in place; only the build hasn't been run.

Requirements: Android SDK (Android Studio), Java 21, and Node.
**The first build downloads Android libraries (roughly 50–150 MB).** Use a non-mobile connection, or copy the finished APK from a teammate.

```bash
bash local/scripts/build-frontend.sh android
```

The script:
1. builds the web bundle in `exhibition-android` mode
2. runs `DIASMART_LOCAL=1 npx cap sync android`
3. runs `./gradlew assembleDebug`
4. copies the APK to **`local/dist/diasmart-exhibition.apk`** (ignored by git)
5. rebuilds the normal web `dist/` for Docker

### Install on a phone

- **USB:** `adb install -r local/dist/diasmart-exhibition.apk`
- **Or copy the APK to the phone** and open it (allow "Install unknown apps" for the file manager).

**Things to know:**
- **The app ID is the same as the cloud app** (`com.diasmart.app`), so it **replaces** it on the phone.
- **"App not installed" error:** debug APKs built on different laptops are signed with different keys. Uninstall the old Dia-Smart app first.
- **"No internet" warning:** the phone must join the **`DiaSmart-Expo`** hotspot. If Android warns that this network has no internet, choose **Stay connected / Keep Wi-Fi**. Otherwise it may switch to mobile data and can't reach the laptop.

## Changing the laptop IP

| Build | What to change |
|---|---|
| Browser dashboard | Nothing (relative path) |
| Android app | `VITE_API_URL` in `.env.exhibition-android`, and the IP in `network_security_config.xml`. Then rebuild the APK. |
| Backend CORS | Comes from `LAN_IP` in `local/.env` (via `docker-compose.yml`) |

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Blank page / 404 at `http://localhost/` | `dist/` missing or built in the wrong mode. Run `build-frontend.sh web`, then `up -d --build web`. |
| Login says network error (browser) | Backend not running. Check `docker compose ... ps` and `logs backend`. |
| Android app: network error on login | Phone not on `DiaSmart-Expo`, or the APK wasn't built with `build-frontend.sh android` (check mixed content and the IP). Test by opening `http://192.168.137.1/` in the phone's browser. |
| Android app: CORS error in logs | `https://localhost` missing from `APP_CORS_ALLOWED_ORIGINS` (it's in `docker-compose.yml` by default) |
| `VITE_API_URL is not configured` | Built without a mode. Use the script or `--mode exhibition`. |

## How it was checked

When this was written (Phase 6):
- **Web build:** `npm run build -- --mode exhibition` (including the TypeScript check) passed and bakes in `/api/v1`.
- **Android bundle:** the `exhibition-android` build bakes in `http://192.168.137.1/api/v1`, and `DIASMART_LOCAL=1 npx cap sync android` writes `allowMixedContent: true`.
- **APK:** **not built yet.** Gradle needs Android libraries that weren't cached on the development laptop.
- **Existing unit tests:** all 16 `vitest` files fail to load, both before and after these changes (`Cannot read properties of undefined (reading 'config')`). It's an existing test-setup problem, not caused by local hosting.
