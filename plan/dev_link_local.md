# Local menu app <-> real DEV billing (why-not-cafe-dev)

Written for: the owner / whoever tests orders end to end on this computer.

## What is connected to what

| Thing | Runs on | Talks to |
|---|---|---|
| **Menu app + admin** | http://localhost:5051 | local **menu emulator** (menu, admin login, history, recovery) |
| Orders placed in the menu app | (same app) | the **real dev billing project** `why-not-cafe-dev` (so they appear in the dev billing app) |
| **Billing app (local build)** | http://localhost:5052 | real **dev** Auth/orders/staff (`why-not-cafe-dev`) + menu read from the **local menu emulator** |
| Billing app on the internet | https://why-not-cafe-dev.web.app | real dev; menu from the real PRODUCTION menu project (read-only) |

So: change the menu in the local admin, Publish, and the local billing app (5052) shows it. Place an order in the local menu app, and it appears in billing, both in the local one (5052) and in https://why-not-cafe-dev.web.app (same dev database). Approve it in billing and the status updates in the menu app's order page.

**Why the hosted dev site (why-not-cafe-dev.web.app) does not show local menu changes:** it reads the real production menu project, which this setup never writes to. Use the local billing build (5052) to see menu changes. Nothing is deployed.

## Switches added (all default OFF, a normal build is unchanged)

* Menu app: `--dart-define=USE_DEV_POS=true` already existed (orders and App Check go to dev). New: it now also wins over `USE_FIREBASE_EMULATOR`, so menu/admin stay local while orders go to dev.
* Billing app: new `--dart-define=USE_LOCAL_MENU=true` (+ `MENU_FIRESTORE_EMULATOR_PORT=8091`): menu read from the local emulator, everything else stays real dev; App Check is off (localhost is not a registered domain; enforcement is "Unenforced", so nothing is lost).
  Files: `billing-cafe/app/lib/config/env.dart`, `firebase_options_menu.dart`, `services/firebase_bootstrap.dart`.

## Build and run (from each project's folder)

```
# 1. emulators (Auth 9108, Firestore 8091) and seed
firebase emulators:start --only auth,firestore --project why-not-cafe-menu-dev    (use a config with those ports)
node tool/seed_local_team.mjs --fs localhost:8091 --auth localhost:9108

# 2. menu app
flutter build web --release --output build/web_local ^
  --dart-define=USE_FIREBASE_EMULATOR=true --dart-define=FIRESTORE_EMULATOR_PORT=8091 ^
  --dart-define=AUTH_EMULATOR_PORT=9108 --dart-define=USE_DEV_POS=true --dart-define=SKIP_APP_CHECK=true

# 3. billing app (D:\dev\billing-cafe\app)
flutter build web --release --output build/web_localmenu ^
  --dart-define=FLAVOR=dev --dart-define=USE_LOCAL_MENU=true --dart-define=MENU_FIRESTORE_EMULATOR_PORT=8091
```
Serve each folder on its own port (5051 and 5052). Do not use 5060 (Chrome blocks it).

## Things to know before testing

* **Orders are written to the shared DEV database.** Treat them as test orders; the cashier on the hosted dev site will see them too.
* The menu items must exist in the menu the billing app reads. Both local apps read the same local emulator, so item ids match. The hosted dev site reads the production menu, whose item ids differ: an order for a local-seed item will show as "unavailable" when claimed on the HOSTED site (same known drift as before). Claim it in the LOCAL billing app (5052).
* Log in to billing with a dev staff account as usual. `localhost` is an authorised domain for Firebase Auth by default.
* The cafe must be "open" in dev billing for the menu app to allow ordering (the app reads it from dev).
* Nothing in this setup writes to the production menu project or production billing.

## Why orders failed at first ("Self-ordering isn't available on this device")

The local Bug Logs showed `PosAppCheck.activate ... already-initialized` then `no token: App Check not active`. On `localhost` the app cannot get an App Check token for the dev project (the dev reCAPTCHA key is registered for the hosted sites), and the menu app refuses to order without a token. Dev billing does not enforce App Check, so the new switch `--dart-define=SKIP_APP_CHECK=true` (honoured only together with `USE_DEV_POS`, so it can never affect a real build) sends the order with no token. Unit tests: `test/skip_app_check_test.dart`.
