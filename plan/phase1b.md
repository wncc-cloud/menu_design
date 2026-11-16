# Phase 1b — Team & access (Google login requests, link by role) + Activity history

Status: **BUILT locally (plan v3, 2026-11-16). NOT deployed, NOT committed.** Steps 1b-0 to 1b-7 are done and tested; the browser check on the emulator and the deploy are the owner's call. See section 8 (what was built, deviations, results) and section 9 (part R: menu recovery points, added on the owner's request of 2026-11-16).

Builds on `phase1a.md` (Bug Logs pattern: `clientLogs`, 7-day expiry, "delete old" button). Borrows the **pending-login** idea from the sister project `D:\dev\wncc_ops` (`pending_logins_screen.dart`, `not_set_up_screen.dart`, the `pendingLogins` rule), adapted to this project's flat model (`admins/{uid}`, roles owner / manager / staff, no organisations).

---

## 0. What the owner gets

1. **Someone signs in with Google at `/admin` and has no access** → instead of a dead "Access Denied", the app quietly leaves a *request* (email, name, time, how many times they tried). The owner sees it under **Team & access → Waiting for access** and presses **Link**, picks a role (Owner / Manager / Staff), done. No uid copy-pasting in the Firebase console.
2. **Team list**: every current admin with role, active/off, change role, turn off / on, plus a read-only "what each role can do" table.
3. **Activity history screen**: who did what, where (which screen / which item), and when. Filters by person and area.
4. A **Delete history older than 7 days** button on that screen (same idea as Bug logs).

Not in this phase: per-user custom permissions (roles only, as asked), push/email alerts (no Cloud Functions on Spark), IP / physical location (not available without a server; "where" = the app screen and the item).

---

## 1. How it works today (facts read from the code, 2026-11-16)

| Fact | Where |
|---|---|
| Login = `signInWithPopup(GoogleAuthProvider())`, no account chooser parameter | `auth_service.dart` |
| Access = a document `admins/{uid}` with `role` (`owner`/`manager`/`staff`) and `active`. The app reads **only your own** doc, once per sign-in (keep-alive `currentAdminProvider`) | `auth_provider.dart`, `admin_repository.dart` |
| `AdminGuard` shows `AccessDeniedPage` for: doc missing, `active=false` **and any read error** (e.g. network) | `admin_guard.dart` |
| Nothing in the app creates `admins` docs: the owner adds them by hand in the Firebase console, needing the person's **uid** | grep: no writer |
| Rules: `admins/{uid}` read = own doc only; write = `isOwner()` with **no shape check and no self-protection** | `firestore.rules` |
| `PermissionService` is the single source of role → ability (`canManageItems`, `canPublish`, `canManageAdmins` = owner …) | `permission_service.dart` |
| Admin write seams: `DraftNotifier` in `sections_provider.dart` (12 classic edits, `applyOp`, undo, bulk import, `publishMenu`, `discardDraft`, `setItemAvailableLive`), `AdminBusinessNotifier` (`shared_admin_business_provider.dart`: system sections, promotions, first-load pop-up), `SettingsNotifier.save`, Bug-logs delete | various |
| Bug-logs delete pattern to copy: `countExpired()` (count aggregation) + `deleteExpired()` (batches of 500, cap 2000, "press again if more") | `client_log.dart:279-310` |
| `firestore.indexes.json` is empty; the repo avoids composite indexes | — |
| Some real admin docs have only `active, role, email, name` (the seed script and tests use exactly that); `uid`/`createdAt` may be missing, and `AdminModel.fromJson` then invents `createdAt = now` | `admin_model.dart`, `tool/seed_from_prod.mjs:124` |

---

## 2. Design

### 2.1 New collections (all top level, like `clientLogs`)

**`adminRequests/{uid}`** — "this Google account tried to enter and has no access". Doc id = the person's own uid.

| Field | Meaning |
|---|---|
| `uid`, `email` | From Google. Rules force `uid == doc id` and `email == request.auth.token.email` (nobody can post a note about someone else). |
| `displayName` | optional, ≤ 100 chars |
| `firstAt` | server time of the first try |
| `lastAt` | server time of the latest try |
| `attempts` | 1, then +1 on each later try (rules require exactly +1, cap 999) |

**`adminActivity/{id}`** — one row per meaningful admin action. Random id, **create-only**.

| Field | Meaning |
|---|---|
| `at` | **server** time (rules force `== request.time`) |
| `clientAt` | device time, shown only when it differs from `at` by > 5 min (offline tablet, G11) |
| `actorUid` | rules force `== request.auth.uid` |
| `actorName`, `actorEmail`, `actorRole` | snapshot at the time (display falls back to the live Team list by uid) |
| `action` | short key, e.g. `item.price`, `menu.publish`, `access.link` (table in §2.4) |
| `area` | where in the app: `items`, `sections`, `promotions`, `settings`, `menu`, `access`, `logs`, `session` |
| `summary` | one human sentence ≤ 200 chars: "Changed price of Masala Chai ₹40 → ₹45 (draft)" |
| `targetId`, `targetName` | optional, the item/section/person |
| `device` | short label from the existing user-agent helper, e.g. "Chrome · Windows" (≤ 60 chars) |
| `retainDays` | 7 for everything in v1 (rules also allow 90; see D1) |
| `build`, `schemaVersion` | like Bug logs |

No `expireAt` field: age is judged from the server `at` (avoids a wrong device clock rejecting writes, G10).

### 2.2 Rules (additive; written and tested before any app code)

```
// admins: keep "read my own doc"; ADD owner can list/read all; owner writes get a shape and self-protection.
match /admins/{uid} {
  allow get: if isSignedIn() && request.auth.uid == uid;
  allow get, list: if isOwner();                                   // NEW (Team list)
  allow create: if isOwner() && request.auth.uid != uid
    && newAdminOk(uid);                                            // NEW: see below
  allow update: if isOwner() && request.auth.uid != uid
    && request.resource.data.diff(resource.data).affectedKeys()
         .hasOnly(['role', 'active', 'name', 'updatedAt', 'updatedBy'])
    && request.resource.data.role in ['owner', 'manager', 'staff']
    && request.resource.data.active is bool;
  allow delete: if isOwner() && request.auth.uid != uid;
}
```

* `newAdminOk(uid)`: keys are exactly `uid,email,name,role,active,createdAt,linkedBy,linkedAt`; `uid == doc id`; role in the three; `active == true`; `createdAt == linkedAt == request.time`; `linkedBy == request.auth.uid`; **`email == get(adminRequests/uid).data.email`** (the owner cannot mistype, nor invent someone); and **`!existsAfter(adminRequests/uid)`** (the same batch must delete the request, so a request never lingers after linking).
* **Nobody can edit or delete their own admin doc.** That alone guarantees at least one owner always exists (an owner can only be demoted by *another* owner, who stays an owner; two simultaneous demotions are serialized by Firestore, the second one's author is no longer an owner). No counting needed.
* Update uses the *changed keys* test, not `hasOnly` on the whole doc, so older docs with extra or missing fields still work (G6).

```
match /adminRequests/{uid} {
  allow get, list, delete: if isOwner();
  allow create: if isSignedIn() && request.auth.uid == uid
    && request.auth.token.email_verified == true
    && !exists(/databases/$(database)/documents/admins/$(uid))
    && keys hasOnly [uid,email,displayName,firstAt,lastAt,attempts]
    && uid/email pinned && displayName string <= 100
    && firstAt == request.time && lastAt == request.time && attempts == 1;
  allow update: if same identity && !exists(admins/uid)
    && changed keys hasOnly [lastAt, attempts, displayName]
    && lastAt == request.time && attempts == resource.data.attempts + 1 && attempts <= 999;
}

match /adminActivity/{id} {
  allow get, list: if isOwner();                                   // D2: owner only
  allow create: if isAdmin() && shape (keys hasOnly, sizes capped)
    && request.resource.data.actorUid == request.auth.uid
    && request.resource.data.at == request.time
    && request.resource.data.retainDays in [7, 90];
  allow update: if false;
  allow delete: if isOwner()
    && resource.data.at <= request.time - duration.value(resource.data.retainDays, 'd');
}
```

* **The server enforces the 7 days**: even a hacked or mistaken client cannot delete a fresh entry. (The `duration.value(variable, 'd')` form is verified in the emulator test before relying on it; fallback = two fixed branches `7` / `90`.)
* **Kill switches** (documented in the owner guide): set `create` to `false` on `adminRequests` or `adminActivity` and deploy rules with `--only firestore:rules`. Nothing else in the app depends on either write succeeding.
* `clientLogs`, `menu`, `menuDraft`, `businesses` rules: **not touched**.
* Rules file hygiene (cerebrum 2026-10-21): deploy with `--only firestore:rules`; `firestore.e2e.rules` gets the same blocks so the emulator build behaves like prod.

### 2.3 Access flow

```
Google popup ─► signed in ─► AdminGuard reads admins/{uid}
   ├─ doc exists, active=true ............ page opens (+ "session.start" log, once per app load)
   ├─ doc exists, active=false ........... "Your access was turned off. Contact the owner." (no request, rules refuse it)
   ├─ doc MISSING (server-confirmed) ..... "Access requested" page + request written (create, or attempts+1)
   └─ READ ERROR (offline, quota) ........ "Could not check your access. Try again." + Retry. NEVER writes a request.
```

`AccessDeniedPage` today is one page for all of these; it gets a `reason` (`notSetUp`, `turnedOff`, `checkFailed`). The request is written **only** for `notSetUp`, best-effort (a failure never shows an error). The page also shows the person's email and a **Copy** button ("sign-in note: uid, email"), like wncc_ops, so they can also message the owner.

Also: `signInWithGoogle()` gets `setCustomParameters({'prompt': 'select_account'})` (same fix wncc_ops needed: after "Sign out" Google otherwise silently reuses the same account, so a denied person can never pick another).

### 2.4 Link, role change, turn off (owner only, all in `/admin/team`)

* **Link**: pick role (default **Staff**; each role shows its plain-words abilities from `PermissionService`) → confirm sentence "ravi@gmail.com will be able to … as Manager" → ONE batch: create `admins/{uid}`, delete `adminRequests/{uid}`, create the activity row. All or nothing.
* **Change role / Turn off / Turn on**: a transaction that re-reads the doc and applies only if it still has the role/active the screen showed (else "changed meanwhile, reloaded"), writes `updatedAt/updatedBy`, plus the activity row.
* Own row: no buttons ("You cannot change your own access").
* **Dismiss** deletes the request (they reappear if they try again). **Clear all requests** for spam (G7).
* No hard delete from the UI: "turn off" keeps history meaningful.

Instrumented actions (everything is logged only **after the action succeeded**):

| area | action keys | hook (existing seam) |
|---|---|---|
| session | `session.start` | `AdminGuard` first time the admin is confirmed per app load |
| items | `item.add`, `item.edit`, `item.price`, `item.delete`, `item.availability` (LIVE sold-out), `item.bulk` (move/hide/notes/chef/price/delete: counts + first 3 names), `item.import`, `undo` | `DraftNotifier` methods / `applyOp` / `undoLastOp` / `setItemAvailableLive` / `appendBulkImport` |
| sections | `section.add/edit/delete/reorder/toggle/merge` | `DraftNotifier` |
| menu | `menu.publish` (with change count), `menu.discard` | `publishMenu`, `discardDraft` |
| promotions | `promo.save`, `popup.save`, `systemSections.save` | `AdminBusinessNotifier._run` callers |
| settings | `settings.save` (summary lists the **names** of the changed fields, e.g. "Changed: phone, hours"; values are not copied into the log), `tools.switch` | `SettingsNotifier.save` |
| access | `access.link`, `access.role`, `access.off`, `access.on`, `access.dismiss`, `access.clear` | Team screen repo |
| logs | `logs.bug.delete`, `logs.activity.delete` (count) | the two delete buttons |

Summaries say **(draft)** for draft edits and **LIVE** for sold-out/publish, so "Rahul edited the price" is never mistaken for "customers saw it".

### 2.5 The ActivityLog service (the only new thing touched by many files)

* A lazily created global like `clientLogs` (`activityLog.record(...)`): **never throws, never awaited by callers, no `Ref`** (the `DraftNotifier` is auto-disposed; cerebrum 2026-10-22 forbids `ref`/`state` after an await). The actor (uid, name, email, role) is read **before** the first await by the caller and passed in as a plain value.
* Gate (like `LogGate`): max **300 events per app load**; identical `action+targetId` within **10 s** collapse into one; `section.reorder` collapses within 30 s (a drag fires many saves).
* Failure → console only (`app_log`), exactly like Bug Logs.
* Pure helpers (summary builders, gate, id) live in a Flutter-free file so they can be tested on the VM and compiled with dart2js (cerebrum: `client_log.dart` cannot be loaded by `flutter test --platform chrome`).

### 2.6 Screens

```
/admin/team  (owner only; others see "Only the owner can open this page")
┌ Team & access ─────────────────────────────────┐
│ Waiting for access (2)                         │
│  ravi.k@gmail.com · Ravi K · tried 3×          │
│  last: today 3:42 pm          [Dismiss] [Link] │
│ ─────────────────────────────────────────────  │
│ Team (4)                                       │
│  Jitendra (you)   OWNER    active              │
│  Anita   [Manager ▾]  [on ◉]                   │
│  Rahul   [Staff ▾]    [on ◉]                   │
│  Old Tablet [Staff ▾] [off ○]  (turned off)    │
│ ─────────────────────────────────────────────  │
│ What each role can do        Owner Mgr Staff   │
│  Edit items & sections         ✔    ✔    –     │
│  Publish the menu              ✔    ✔    –     │
│  Sold-out switch               ✔    ✔    ✔     │
│  Promotions & pop-up           ✔    ✔    –     │
│  Settings                      ✔    –    –     │
│  Delete bug logs               ✔    ✔    –     │
│  Team, history                 ✔    –    –     │
└────────────────────────────────────────────────┘

/admin/activity  (owner only)
┌ Activity history ──────────[Person ▾][Area ▾]──┐
│ Today                                          │
│  3:42 pm  Rahul (Staff)  [items]               │
│           Sold out ON: Masala Chai — LIVE      │
│  3:10 pm  Anita (Manager) [menu]               │
│           Published menu (7 changes)           │
│ Yesterday …                                    │
│ [Load more]                                    │
│ ┌ 🗑 Delete history older than 7 days ───────┐ │
│ │ 132 old entries can be deleted.  [Delete]  │ │
│ └────────────────────────────────────────────┘ │
└────────────────────────────────────────────────┘
```

* The "what each role can do" table is **generated from `PermissionService`** (one source of truth, never a second copy to drift).
* Dashboard gets one new card (**Team & access**, owner only, badge = number waiting) and one (**Activity history**, owner only). They live in their own files (the dashboard imports `dart:html`, so it cannot be unit-tested; cerebrum S13 pattern).
* History: newest first, `orderBy('at', desc).limit(100)` + "Load more" (`startAfter`). Person/Area filters work **on the rows loaded** (no composite index, G12). Entries older than 7 days (not yet deleted) are greyed "older than 7 days".
* Delete button: count via `count()` aggregation (`at <= now − 7d`), confirm dialog with the number, batches of 500 up to 2000 per press, "press again if more remain" (same behaviour as Bug logs). Owner only. A `permission-denied` here is shown as "your device clock may be wrong" (G10). The delete itself is logged as `logs.activity.delete` (that row is fresh, so it stays).
* Times shown in India time (UTC+05:30, fixed, no daylight saving). `core/time_format.dart` only has `format12h("HH:mm")`, so a small pure-Dart `formatIst(DateTime)` is added next to it ("16 Nov, 3:42 pm", "Today"/"Yesterday" headers) and unit-tested (midnight rollover, 12 am / 12 pm).
* Team and History pages are gated by the existing `canManageAdmins` (owner) in v1; D2 would add a separate `canViewActivity` getter.

---

## 3. Build order (each step small, tested, revertible)

| Step | What | Done when |
|---|---|---|
| **1b-0** | Safety net: read **one real prod `admins` doc shape** (owner checks the console: fields present?); characterization tests for `AdminModel.fromJson`, `AdminGuard` (loading / error / missing / inactive / active) and the existing `clientlogs_rules_test.mjs` baseline (58 checks) run green BEFORE any change | baseline recorded |
| **1b-1** | Rules + `tool/rules_tests/team_rules_test.mjs` (emulator REST, no npm): every allowed and every refused case in §2.2 incl. self-edit refused, link without request refused, email mismatch refused, update-key whitelist, delete-too-early refused, anonymous refused, `clientLogs` unchanged | test green; **mutation-checked** (remove a rule line, a test must fail) |
| **1b-2** | Data layer: `AdminRequest`, `ActivityEntry` models; `TeamRepository` (watch admins, link batch, role/active transaction, dismiss, clear); `ActivityRepository` (page, count old, delete old); `ActivityLog` service + gate + summary builders; fakes | VM tests green |
| **1b-3** | Access flow: `AccessDeniedPage(reason)`, `AdminGuard` reason split, request write (create / attempts+1), `select_account`, **own-admin-doc listener** that invalidates `currentAdminProvider` when role/active changes (type of the existing provider unchanged) | widget tests: error never writes a request |
| **1b-4** | `/admin/team` screen + dashboard card + route | widget tests per role; browser check on emulator |
| **1b-5** | Instrumentation: hooks in the seams of §2.4, one at a time, each with a test that the action still succeeds when logging throws/denies | existing suite still green after each hook |
| **1b-6** | `/admin/activity` screen + delete-old + dashboard card | widget tests + browser check |
| **1b-7** | Docs: `plan/owner_guide_1b.md`, CHANGELOG, runbook (kill switches, "I locked myself out", "add an owner by hand"), full review pass (§5), `flutter analyze` = baseline, full suite | owner asked about deploy |

**Deploy order (when the owner says so):** rules first (`firebase deploy --only firestore:rules`), then hosting. Old app + new rules is safe (the old app never writes these collections and still reads its own admin doc). New app + old rules would silently lose requests/logs and show an empty Team page, so never the other way round. Never deploy without asking.

**Browser verification** reuses the emulator recipe in `.wolf/cerebrum.md` (2026-10-21/22): sign in once with the Auth-emulator popup to create the uid, seed `admins/<uid>` as owner, then sign in with a **second** emulator Google account to produce a request.

---

## 4. Regression review — "will this break anything existing?"

| # | Existing thing | Risk | Resolution |
|---|---|---|---|
| X1 | Customer menu, checkout, cache, `menu/current`, publish field map, POS app | None | Untouched. No new item field, no customer code, no POS contract. |
| X2 | `clientLogs` rules and the `kCustomerLogSources` allow-list (a test parses the rules) | An edit to the rules file could alter them | New blocks appended; the baseline rules test + `client_log_bounded_test.dart` must stay green. |
| X3 | `AdminGuard` shows Access Denied on a read **error** too | A naive "write request on Access Denied" would record every offline admin as a stranger | Reason split; request written only for a server-confirmed missing doc (§2.3). Test. |
| X4 | `currentAdminProvider` is keep-alive Future, overridden in 6 test files (`overrideWith((ref) async => …)`) | Changing its type breaks them | **Type unchanged.** A separate listener provider invalidates it. |
| X5 | `DraftNotifier` is auto-disposed; `ref`/`state` after `await` throws | Logging inside it could crash an edit | Global service, actor captured before awaits, fire-and-forget, never throws. |
| X6 | Admin edit/publish speed on flaky Wi-Fi | An extra write could delay or fail an edit | Log is separate and not awaited; failure → console only. A test per hook: action succeeds when the log write throws. |
| X7 | Real `admins` docs may lack `uid`/`createdAt`; owner may have added extra fields by hand | A strict `hasOnly` would lock the owner out of editing a real doc | Update rule checks only the **changed** keys. Create rule is strict only for **new** docs. |
| X8 | Rules today let an owner write ANY `admins` doc (incl. own) | New self-protection changes that | Nothing in the app writes `admins` today (grep), so no behaviour is lost; console edits bypass rules as before. |
| X9 | `isAdmin()` costs a read per rule check | Logging adds one `admins` read per event | ~100–300 events/day ≈ well under 1 % of the free 50 k reads/20 k writes shared with customers; gate caps a runaway loop at 300 per app load. |
| X10 | Router: signed-out → `/admin`; signed-in on `/admin` → dashboard | New routes must not change that | New routes are `/admin/team` and `/admin/activity` under the existing `/admin/` prefix; redirect code untouched. Non-owner opening the URL sees a friendly "owner only" page (UI gating + rules). |
| X11 | `firestore.indexes.json` empty | A query needing a composite index fails in prod only | Every query is single-field (`orderBy at`, `at <=`, `lastAt` order); filters are client-side. Emulator does not enforce indexes, so each query shape is listed and checked by eye here. |
| X12 | `dashboard_page.dart` imports `dart:html` (untestable) | New cards untestable | Cards in their own files. |
| X13 | `flutter test` runs on the VM | New files importing `dart:html` won't compile | New files avoid it. |
| X15 | Widget tests build pages with no Firebase initialised (6 test files override `currentAdminProvider`) | `session.start` / hooks would throw on `FirebaseFirestore.instance` | Same rule as `clientLogs`: the service is lazy and **no-ops when Firebase is not ready**; tests inject a fake via a `debugActivityLog` setter. Test: existing admin widget tests pass untouched. |
| X16 | `AdminGuard` has **no tests today** | Changing it with no net | Step 1b-0 adds characterization tests for its 5 states first, then 1b-3 changes it. |
| X14 | Hosting cache | None: `firebase.json` already serves `index.html` and the bootstrap with `no-cache` (the older note about max-age 3600 is out of date). | Unchanged; old build + new rules is safe anyway. |

---

## 5. Edge cases and open gaps (with examples and what to do)

Each item: **example → suggestion**. Items marked **DECIDE** need the owner's word; the plan builds the recommended default meanwhile.

**G1 — 7-day history can't answer an older question. DECIDE (D1).**
Example: Rahul changes a price on Monday; you notice the wrong bill the next Tuesday. The entry is already deletable, and if you pressed the button it is gone.
Suggestion: keep exactly what you asked (everything 7 days) **but** record role/access changes with `retainDays = 90`: they are rare and are the security trail ("who made Rahul a Manager?"). It is one constant in the app; the rules already allow it. Default in v1: **all 7** unless you say 90 for access events.

**G2 — Nobody presses Delete, history just grows.**
Example: 150 entries a day × 60 days = 9,000 old rows. Harmless to customers, but the screen's count looks scary.
Suggestion: the Activity card on the Dashboard shows "N old entries can be deleted". (No auto-delete: no Cloud Functions on Spark. A Firestore TTL policy may exist on Spark; it is not verified, so it is left out until checked in the console.)

**G3 — The log is an honest-mistakes trail, not tamper-proof.**
Example: a staff member with browser developer tools can edit the draft directly and write nothing to the log; rules cannot force "a log row per edit".
Suggestion: accept it (the owner-guide says so plainly). True tamper-proofing needs server code (Blaze/Functions), which CLAUDE.md rules out. Mitigations already in the plan: server timestamps, `actorUid` pinned by rules, rows can't be edited, and nothing fresh can be deleted.

**G4 — Names in the log are copies.**
Example: Anita's name was "Anita" when she acted, you later rename her "Anita S". Old rows still say "Anita".
Suggestion: show the live name from the Team list by `actorUid`, fall back to the stored copy.

**G5 — "Where" is the screen and item, not a physical place.**
Example: you read "Rahul — Items — sold out: Masala Chai" but can't tell if he was in the café or at home.
Suggestion: this needs the IP, which only a server can see. If it matters, tell staff to use the shop tablet; the row stores a short device label ("Chrome · Windows") that at least separates the shop tablet from a phone.

**G6 — Old admin docs may be odd.**
Example: your own doc has no `createdAt`; the Team screen would otherwise say "since today". A hand-typed role "Owner" (capital O) is read as **Staff** by the app.
Suggestion: Team list reads the raw doc: "Added: unknown", and an unknown role is shown in red as "unknown role (treated as Staff)" with a one-tap fix by another owner. Step 1b-0 checks the real shape first.

**G7 — Spam requests.**
Example: someone creates 300 Gmail accounts and signs in to `/admin`, leaving 300 rows.
Suggestion: it takes a real Google sign-in per row, each person gets only one row (attempts +1), a row can't claim another email. **Clear all** button + the kill switch (§2.2) are the answer; accepted risk, low.

**G8 — One person, two Google accounts.**
Example: Ravi tries `ravi.k@gmail.com` today and `ravicafe@gmail.com` tomorrow. Two requests.
Suggestion: Link dialog shows name, email, photo-less but with "first/last try" times so you choose the one you were expecting; dismiss the other. Access follows the **uid**, not the typed email, so Gmail dots/capitals can't confuse it.

**G9 — Changing someone's access while they are using the app.**
Example: you turn Rahul off; his open admin page still looks normal.
Suggestion: Firestore rules apply on his very next save (immediate). The own-doc listener (1b-3) also flips his screen to "access turned off" within seconds. Tested.

**G10 — Wrong device clock.**
Example: the owner's PC clock is 2 days fast; "older than 7 days" then includes 5-day-old rows, rules refuse them, the batch fails.
Suggestion: the app only displays "your device clock may be wrong" on that permission error; nothing is deleted. (Writes are unaffected: `at` is server time, and there is no `expireAt` for a clock to break.)

**G11 — Offline tablet.**
Example: the shop tablet is offline 2 hours; Firestore queues the edits; the log rows get the **reconnect** time.
Suggestion: `clientAt` (device time) is stored and shown in small grey text when it differs by > 5 min: "device time 1:05 pm".

**G12 — Filters only see loaded rows.**
Example: you filter "Rahul" while 100 rows are loaded and none are his; older rows (not loaded) are his.
Suggestion: the screen says "Showing the last 100 — Load more"; when a filter is on, "Load more" keeps loading until 100 matches or the end. A server-side filter would need a composite index; add it later only if the screen feels slow.

**G13 — Two owners editing the same person.**
Example: you and your co-owner both open Anita; you make her Staff, he makes her Manager a second later.
Suggestion: the transaction compares what the screen showed; the second gets "Anita was changed by someone else — reloaded". Both attempts are logged.

**G14 — Owner demotes the other owner.**
Example: two owners; A demotes B.
Suggestion: allowed (it is how an owner is ever removed), needs a confirm dialog "Make B a Staff?", is logged with the 90-day option (D1). Rules guarantee at least one owner remains (nobody can edit themselves).

**G15 — Total lock-out.**
Example: the only owner's Google account is lost.
Suggestion: unchanged recovery: add/restore an `admins/{uid}` doc with `role: owner, active: true` in the Firebase console (bypasses rules). Written into the runbook; same as today.

**G16 — A turned-off person can't re-request.**
Example: Rahul (turned off) signs in again; no new request appears (his doc exists).
Suggestion: he sees "Your access was turned off — contact the owner". To restore him the owner uses **Turn on** in the Team list, so no request is needed.

**G17 — The owner isn't told about a request.**
Example: Ravi tries on Friday; you open the dashboard on Monday.
Suggestion: no push on Spark. The badge on the Dashboard card shows it when you open the app, and Ravi's page has the **Copy** note + "tell the owner you tried". Cheap extra if wanted later: an optional "email me" link prefilled with the note (mailto, no server).

**G18 — A chatty action floods the log.**
Example: dragging a section 10 places fires 10 reorder saves.
Suggestion: the gate collapses same action+target within 10 s (reorder 30 s) and caps 300 per app load.

**G19 — Staff may feel watched.**
Example: staff learn about the log from a screen they can't see.
Suggestion: one line in the owner guide to tell the team that edits are recorded with their name and device label; we store no passwords, no customer data, no IP.

**G20 — Manager visibility. DECIDE (D2).**
Example: a manager wants to see who sold-out an item.
Suggestion: v1 = **owner only** (rules + UI). To let managers read, change one rule line and one permission getter; no data change.

**Decisions (all four ADOPTED on 2026-11-16 as suggested):** D1 access events (who was linked / role changed / turned off) are kept **90 days**, everything else 7 · D2 history, Team and restore are **owner-only** · D3 history shows draft edits and live changes, labelled "(draft)" / "LIVE" · D4 Google account chooser on login.

---

## 6. Test plan summary

* **Rules (emulator REST):** about 40 checks; every refusal, plus mutation checks.
* **VM unit tests:** summary builders, gate (cap, collapse), `AdminModel` oddities, request payload shapes.
* **Widget tests:** guard reasons (error never writes), Team screen per role, link dialog, own row has no buttons, Activity filters/greyed old rows/delete button owner-only, existing `AdminGuard`-based pages still open.
* **Hook tests:** for every instrumented action, the action succeeds and state is unchanged when `activityLog` throws or is denied.
* **Browser (emulator, real SDK):** second Google account creates a request → owner links as Staff → staff signs in, sees only staff abilities → owner turns staff off → staff's screen flips → history shows each step → Delete old (seed an `at` 8 days old with the owner bypass) removes only that row.
* **Before "done":** full `flutter test`, `flutter analyze` = baseline, rules suites (old + new) green, this document re-read against the final code.

---

## 7. Review log (plan checked against the code)

| # | Finding | Fix made in this document |
|---|---|---|
| 1 | The plan said "use the existing time helper", but `core/time_format.dart` only formats `HH:mm` strings. | §2.6 adds a small tested `formatIst`. |
| 2 | G5 promised a device label, but the schema had no field for it. | `device` added to §2.1. |
| 3 | Hooks and `session.start` would run in widget tests with no Firebase and in the 6 tests that override `currentAdminProvider`; `AdminGuard` has no tests. | X15, X16 added; service no-ops without Firebase; guard characterized first. |
| 4 | Confirmed correct, no change: nothing writes `admins` today (so tightening owner writes loses nothing); `currentAdminProvider` type stays; role table matches `PermissionService`; all queries are single-field (no index file change); old app + new rules is safe. | — |

Still to verify at build time (cannot be proven by reading): `duration.value(<field>, 'd')` accepted in the rules compiler (fallback written in §2.2) and `existsAfter()` behaviour inside a batch, both covered by the 1b-1 emulator tests.

---

## 8. As built (2026-11-16)

**Files added:** `lib/core/activity/{activity_core,activity_log}.dart` · `lib/features/shared/models/{team_models,recovery_core}.dart` · `lib/features/shared/repositories/{team,activity,recovery}_repository.dart` · `lib/features/admin/team/{team_page,team_providers,owner_tools_cards}.dart` · `lib/features/admin/activity/activity_page.dart` · `lib/features/admin/recovery/recovery_page.dart` · `tool/rules_tests/team_rules_test.mjs` · tests `phase1b_{core,hooks,screens}_test.dart`.

**Existing files changed (all small):** `firestore.rules` and `firestore.e2e.rules` (new blocks + the `admins` block) · `app_constants.dart` (3 collection names, `kRecoveryDeleterEmail`, `kRecoveryKeepDays`) · `time_format.dart` (IST helpers appended) · `permission_service.dart` (3 getters) · `auth_service.dart` (`select_account`) · `admin_guard.dart` + `access_denied_page.dart` (reasons) · `sections_provider.dart` (hooks) · `shared_admin_business_provider.dart`, `settings_provider.dart` (hooks) · `dashboard_page.dart` (one line: `OwnerToolsCards`) · `router.dart` (3 routes). Customer app, `menu/current`, publish field map, POS contract: **untouched**.

**Deviations from the plan, and why**

| Plan said | Built | Why |
|---|---|---|
| `DraftRepository.publishMenu` returns the published copy for the recovery point | It does NOT change; `RecoveryRepository.savePointFromPublished` reads `menu/lastPublishedDraft` right after the Publish (1 extra read) | `FakeDraftRepository` in the tests `implements DraftRepository`; changing that class's API would have broken existing tests and risked the Publish path |
| Request written with a read-then-write | `set()` first (create); if the rules refuse because it exists, `update(lastAt, attempts: increment(1))` | A stranger is not allowed to READ their own request, so "does it exist?" cannot be asked. Verified with the exact REST shapes in the rules test |
| Repositories built with `FirebaseFirestore.instance` in the providers | Resolved lazily inside each repository | Building the recovery provider in a unit test (no Firebase) broke 6 existing Publish tests; found by the full suite and fixed |
| Activity default key = action + target | action + (target id, or the summary when there is no target) | Two "Added section" rows with different names within 10 s must both be kept |
| Activity page / Recovery page load in `initState` | Load only once the signed-in person is known to be allowed | A manager opening the URL would have fired a read the rules refuse (found by a test) |
| Recovery page reads the draft once | It watches the (auto-disposed) draft stream and the change count while open | Without that, Restore would see "no draft" (found by a test) |
| `ActivityPage` for both the widget and the repository result | Result class renamed `ActivityBatch` | Name clash |

**Results (this machine, 2026-11-16)**

* `flutter test`: **757 passed** (634 existing + 123 new), 0 failed. `dart analyze lib test`: the same 2 baseline infos (`dart:html` deprecations).
* Rules (emulator): `team_rules_test.mjs` **146/146**; existing `clientlogs_rules_test.mjs` **58/58** and `menudraft_tx_test.mjs` **15/15** unchanged. Mutation checks: removing the self-edit guard, the same-batch request deletion, or the single-account delete made the tests fail; disabling the bulk-op log or the guard's error/not-set-up split made 4 hook/screen tests fail. Files restored afterwards.
* `flutter build web --release`: compiles (179 s).
* **Not done:** a browser run on the emulator with the real Firebase SDK (recipe in `.wolf/cerebrum.md`), and any deploy. The SDK-specific paths (`FieldValue.increment`, batch/transaction writes with `serverTimestamp`, `count()`) are covered by the exact REST equivalents in the rules test, not by the real SDK.

---

## 9. Part R — Menu recovery points (added 2026-11-16 on the owner's request)

**Request:** "restore to the last dates: the last 5 change dates can be restored; only `singh.jitendra1620@gmail.com` may delete recovery points older than the last 5 days."

**What it is.** After every successful Publish the app saves an immutable copy of the menu *exactly as published* (the same data as `menu/lastPublishedDraft`, which Discard uses: all sections and items, hidden ones included) in `menuRecovery/{id}`. Admin → **Menu recovery** lists the **last 5 change days** (days with at least one Publish; quiet days do not count), each with its publish times; **Restore** puts that version into the **draft**. The owner reviews it (Items, Menu check) and presses the normal **Publish**. Nothing a customer sees changes until that Publish.

**Why "restore into the draft" and not "straight to live".** It reuses every existing safety: the Menu check, the Publish dialog and **Discard** (returns to what is live now). A restore can therefore never be a one-click mistake on the live menu.

| Topic | Rule |
|---|---|
| When a point is saved | After each successful Publish, best effort (a failure is logged, the Publish is never affected). One point per Publish, so several per day are possible and all are kept. |
| "Day" | India calendar day of the **server** time of the Publish (a wrong device clock cannot move it). |
| Which are restorable | Every point of the 5 newest change days. Older points are shown as a count, greyed, not restorable. |
| Who restores | Owner only (`canRestoreMenu`). Managers can publish (and so create points) but cannot read or restore them. |
| Who deletes | **Only `singh.jitendra1620@gmail.com`**, and only while that account is an owner with a verified e-mail. Enforced in the **rules** (`isRecoveryAdmin()`); the app only hides the button for everyone else. Case-insensitive. A demoted account loses the power. |
| What "Delete older" removes | Points older than the last 5 change days, in batches of 400, and writes one history row. The app never deletes automatically (no server code on the free plan), so old points stay until that account presses the button. |
| Preview | Every point has a **Preview** button: tab **What changes** (every difference against your draft right now, item by item: price old → new, items that come back, items removed, edited fields named, sections renamed/added/removed; sold-out is never listed) and tab **Full menu** (the whole menu at that time, hidden items and sections marked). "Restore into draft" is on the Preview; nothing is written before it. The quick **Restore** button on the row still exists, with a short summary dialog. |
| Restore only SOME changes | On the Preview every change line has a **check box** (all ticked at first). Untick what you do not want, or press **Untick all** and tick the one change you need (for example one price). The button then reads "Restore N selected into draft"; with everything ticked it reads "Restore everything into draft" and does a full restore. Only the ticked changes are written; the rest of the draft, sold-out switches and section order stay exactly as they are. Rules: a ticked item whose section is missing brings that section back (the Preview says so); a ticked section removal is skipped while the section still holds items (the Preview says so). Price and "edited fields" of one item are separate lines. Changing the ORDER of sections is only part of a full restore. History records "Restored N selected changes". |
| Restore and sold-out | Sold-out is a live daily switch, not menu design: an item that still exists keeps its **current** availability; an item that comes back keeps the value it had. Restoring Monday's prices does not bring back Monday's sold-out list. |
| Restore and unpublished work | The dialog shows the count of unpublished changes that will be replaced and says Discard returns to the live menu. |
| What is NOT restored | `businesses/*` (cafe name, phone, hours, promotions, pop-up, special sections). Restoring those wholesale could undo the café's contact details or an active promotion; only the item/section menu is covered. |
| Size | A point holds the whole draft (tens of KB for 100 items; the rules cap items at 1,500, Firestore's limit is 1 MiB per document). 5–10 publishes a day for a week is a few MB, far below the 1 GiB free storage; 1 write + 1 read per Publish. |
| History | Restore and Delete are logged (`menu.restore`, `menu.recovery.delete`, area "Publish / restore"). |

**Edge cases and gaps (explained simply)**

* **R1 — One account can delete, and that is a single point of failure.** *Example:* that Google account is lost; recovery points keep piling up. *Suggestion:* harmless for years at this size; if ever needed, change the e-mail in `isRecoveryAdmin()` and `kRecoveryDeleterEmail` (a test fails if they differ) and deploy the rules.
* **R2 — "Last 5" is enforced by the app, the account by the rules.** *Example:* the named owner could delete the newest points through the console or a modified browser: rules cannot count "the 5 newest". *Suggestion:* accepted; it is the owner's own account and the app never offers it.
* **R3 — The 5-day window counts change days, not calendar days.** *Example:* publishes on 3 Nov and 16 Nov count as 2 days, so a quiet fortnight does not push the old version out. *Suggestion:* this is what "last 5 change dates" means; for calendar days change one function (`keptDays`).
* **R4 — Restoring brings deleted items back with the SAME ids.** *Example:* a customer's saved cart containing an item deleted last week works again. *Suggestion:* fine (carts are re-priced and re-checked at submit already).
* **R5 — A point can fail to save** (offline right after Publish, a huge menu). *Example:* today's Publish has no point. *Suggestion:* the Publish stays valid and the failure goes to Bug logs as `Recovery.save`; the next Publish saves a new point.
* **R6 — Restored prices are the point's prices, even if the cafe raised them on purpose since.** *Example:* restoring last Monday also reverts Tuesday's deliberate price rise. *Suggestion:* the dialog lists "N price(s) change" before anything is written; restore, then re-apply the wanted changes, or pick a newer point.
* **R7 — Two owners restore at once.** *Suggestion:* the second transaction runs on the freshest draft and overwrites; both are in the history with names.
