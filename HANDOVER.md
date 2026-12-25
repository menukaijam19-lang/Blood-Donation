# Blood Bank: handover

Owner account: **Menukaijam19@gmail.com** (Cloudflare + Neon). Moved from the developer's account on 2026-12-21.

## Live links
| What | Link |
|---|---|
| Download website | https://bloodbank-app.bloodbanknepal.workers.dev |
| API (used by the app) | https://bloodbank-api.bloodbanknepal.workers.dev |
| Latest app | v1.3.0, at the website's /downloads/bloodbank.apk |

## Accounts (all on the owner's Gmail)
- **Cloudflare** (dash.cloudflare.com): runs the API and website as Workers `bloodbank-api` and `bloodbank-app`, on subdomain `bloodbanknepal.workers.dev`.
- **Neon** (console.neon.tech): the PostgreSQL database, project in AWS US East 2 (Ohio). It holds all users, donors and requests.
- **Cloudflare API token `bloodbank-deploy`**: lets the developer publish updates. Delete it under Profile → API Tokens to remove the developer's access.

## Files in this folder that must be kept safe
| File | What it is | If lost |
|---|---|---|
| `bloodbank-release.jks` + `app/android/key.properties` | App signing key | **New versions can't install over the old app.** Every user would have to uninstall first. Keep 2 backups. |
| `SECRETS.txt` | Staff Gmail address(es) (`ADMIN_EMAIL`) + JWT secret | Change `ADMIN_EMAIL` and run `publish.sh` to change staff; a new JWT secret logs everyone out |
| `.neon-url` | Database connection string | Get it again from Neon → Connect |
| `.cf-token-client` | Cloudflare deploy token | Create a new one in Cloudflare |

Never share these files publicly or put them on GitHub.

## Releasing an update
1. Change the code. Bump `version:` in `app/pubspec.yaml`, e.g. `1.3.0+4` → `1.3.1+5`. The number after `+` must always go up.
2. Run: `DATABASE_URL="$(cat .neon-url)" deploy/publish.sh`
3. This updates the database tables, deploys the API, builds the APK and deploys the website. The app's update banner tells users about the new version.

Needs on the computer: Flutter, Node.js, Java (for Android builds).

## Rules for future changes
- The database has real people's data. Never empty or reset tables.
- Privacy: the public donor list shows only "First L.", blood group, district and whether they can donate. A donor's phone is shared only after the donor accepts a request. Keep this.

## Leftovers on the developer's old account (temporary)
- Old API `bloodbank-api.atlassoftware12.workers.dev` now uses the owner's new database, so older app versions keep working.
- Old website `bloodbank-app.atlassoftware12.workers.dev` redirects to the new website and tells old apps that v1.3.0 is out.
- Once nearly everyone is on v1.3.0 or later, delete both old Workers and the old Neon project.
