# Blood Bank

Donors register, families post blood requests, compatible donors are matched and called, and blood bank staff manage stock.

| Part | Folder | Tech |
|---|---|---|
| Mobile app | `app/` | Flutter (Android APK) |
| Backend API | `backend/` | Node.js on Cloudflare Workers (`worker.js`) or any server (`server.js`); shared logic in `core.js` |
| Database | Neon | Hosted PostgreSQL (`backend/schema.sql`) |
| Release script | `deploy/publish.sh` | DB setup → API → APK → website in one go (`deploy/vps/` = optional self-hosted VPS setup) |
| Download site | `website/` | Cloudflare Worker (static assets) |
| First prototype | `legacy-web/` | Older single-page web version (not used) |

## Run locally
```bash
cd backend && npm install && npm run dev      # needs PostgreSQL; see backend/.env
cd app && flutter run --dart-define=API_URL=http://10.0.2.2:8080   # Android emulator
```

## Publish everything (server, app, website)
```bash
DATABASE_URL="postgresql://...neon.tech/..." deploy/publish.sh
```
Staff login is in `SECRETS.txt`.

## Build and publish a new app version
1. Bump `version:` in `app/pubspec.yaml`.
2. `cd app && flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64 --dart-define=API_URL=https://<server>`
3. Copy `app-arm64-v8a-release.apk` → `website/public/downloads/bloodbank.apk` and `app-armeabi-v7a-release.apk` → `bloodbank-armv7.apk`, update `version.json`.
4. `cd website && npx wrangler deploy`

## Keep safe (never share or lose)
- `bloodbank-release.jks` + `app/android/key.properties`: the app signing key. Without it you cannot ship updates that install over the old app.
- `SECRETS.txt`: admin phone and password.
- The Neon connection string: it is the database password.

## Roles
- **User:** create account, become a donor, find donors, post requests, offer to donate.
- **Staff (admin):** everything above plus the Bank tab: stock, all donors, record donations, give units from stock.
  Staff can also reset forgotten passwords, make other people staff (Bank tab → account icon) and export the donor list as CSV.

## Releases
- **1.2.0** – privacy: donors are public only as first name + initial, group, district. Users "Ask" a donor;
  phone numbers are shared only after the donor accepts. Family phone and full patient name only for owner, staff and donors who offered.
- **1.1.0** – instant screens with saved data, update alert, share requests, "where my blood can help" filter,
  password reset and staff management, delete account, all 77 districts, old requests hidden, CSV export,
  API placed next to the database (aws:us-east-2) for speed.
- **1.0.0** – first release.
