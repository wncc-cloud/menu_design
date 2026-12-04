# Cerebrum

> OpenWolf's learning memory. Updated automatically as the AI learns from interactions.
> Do not edit manually unless correcting an error.
> Last updated: 2026-09-07

## User Preferences

<!-- How the user likes things done. Code style, tools, patterns, communication. -->

- **[2026-09-05]** When blocked from testing a real user-facing flow
  locally (here: checkout has no emulator mode, hardcoded to real
  `why-not-cafe-prod`), asked which of 3 real tradeoffs to take (add a
  small reversible local test mode / simulate via seeded data only /
  deploy to real dev and test there) rather than guessing — café owner
  chose adding the local test mode. Confirms: don't silently build new
  test infrastructure into shipped code without asking first, even when
  it seems like the obviously-right engineering call.

- **[2026-09-07]** Real user feedback (café owner, after actually
  clicking through checkout): the per-item note affordance
  (`checkout_page.dart`'s `_CartLineTile`) was too subtle to be usable —
  the "add note" icon (`Icons.note_add_outlined`) looked like a generic
  file icon indistinguishable from other controls, and a SAVED note
  rendered as tiny 12px grey text easy to miss entirely. Fixed by
  switching to `Icons.chat_bubble_outline`/`Icons.chat_bubble` (filled +
  green when a note exists, so the icon itself signals state) and
  replacing the tiny pin text with a full-width, high-contrast green
  chip (same `0xFFE8F5E9`/`0xFF2E7D32` palette as `_CleanupNudge`
  elsewhere on this page, for visual consistency). **Lesson: a
  functionally-correct save (state genuinely updates, verified via
  automated test) is not the same as a discoverable one** — this bug
  report was about visibility/affordance, not the underlying save logic
  (which worked correctly the whole time, confirmed before touching
  anything). When a user says "I can't see X" about something that
  IS being saved, check contrast/size/icon-recognizability before
  assuming a functional bug.

## Key Learnings

- [2026-10-18] `DraftRepository.initFromMenu` is LOSSY: sets section icon '' and active true, and hidden (inactive) items/sections are never in menu/current. Plan L4 `discardDraft()` must NOT reuse it as-is; snapshot the draft at publish time (or keep icon/active in the published doc) or Discard silently deletes hidden items and section icons.
- [2026-10-18] Prototype (plan/phase1_wireframe.html) now models the whole existing app: items/sections are draft+pub (publish keeps only active items in active sections), cart lines freeze price at add time, order status is a state machine (orderView) driven by the Counter simulator, decide() is the single source for which pop-up opens. Plan Part K is the inventory; K.8 maps checks to prototype locations. Real-app quirks recorded in K.7.

- **[2026-09-05] `OrderRequestRepository` (checkout's REST client) can be
  given a `useLocalEmulator` flag that redirects its writes at the local
  Firestore emulator without touching menu *browsing***
  (`FirebaseFirestore.instance`, a separate connection to the real
  `cafe-countryside-menu` project) — only the checkout-submission path
  needed redirecting to safely test locally; menu browsing stayed
  pointed at real prod, read-only, harmless. See `billing_cafe`'s own
  `phase_plan/notes_in_order.md` STATUS.md entry (2026-09-05) for the
  full implementation. **Gotcha found while using it**: claiming a
  real-menu-submitted request on billing_cafe's Counter re-validates
  each line's `menuItemId` against billing_cafe's OWN seeded test menu
  (a different Firebase project, `why-not-cafe-menu-dev`) — since real
  prod's actual item ids don't match `seed.js`'s simplified test ids
  (`menu_pizza`, `menu_tea`, etc.), a claimed real-menu item legitimately
  shows up "unavailable" and the cart pre-fills empty. Not a bug — just
  expected test-data drift between the real menu and the local seed;
  `orderNotes` itself is unaffected either way (it doesn't depend on any
  item match).

## Key Learnings

- **Project:** menu_design
- **`flutter test` runs on the Dart VM, not web** — this app is Flutter Web-only and several files unconditionally `import 'dart:html'` (e.g. `external_link_service.dart`, `dashboard_page.dart`, `bulk_import_page.dart`). Any test file that transitively imports one of these fails to even compile under plain `flutter test` ("Dart library 'dart:html' is not available on this platform"), unless you pass `--platform chrome` (works if Chrome is installed) or the file uses a conditional import (`import 'x_stub.dart' if (dart.library.html) 'x_web.dart'`) with a VM-safe fallback. `external_link_service.dart` was converted to the conditional-import pattern (2026-08-29); the admin-only `dashboard_page.dart`/`bulk_import_page.dart` still import `dart:html` directly and will hit the same wall the day a test imports them.
- **Cross-repo Firestore quota audits (billing_cafe's phase_plan/phaseNN_*.md):** billing_cafe (the POS/billing app) periodically audits this repo's Firestore read patterns since both share the free Spark plan's daily quota across two Firebase projects. Findings land as tasks in billing_cafe's own phase_plan files even though the fix applies here — read the task description handed over rather than assuming this repo's own STATUS.md/phase_plan tracks it independently.
- **`order_status_page.dart`'s poll loop (`lib/features/order/presentation/`, phase_plan/phase11_6.md):** `_pollOnce()`'s only stop condition used to be `linkedOrderNumber != null`; it now also checks `_expiresAt`. When touching this method again, remember both the guard-before-fetch (top of `_pollOnce`) and the guard-before-scheduling (before `Timer.periodic` is created) need to agree, or a poll that comes back already-expired will still schedule one wasted timer tick.
- **`menu_provider.dart`'s `MenuController` background refresh:** the interval is a public top-level `menuRefreshInterval` constant (not private) specifically so `test/menu_provider_test.dart` can assert it directly — `FirebaseFirestore.instance` isn't initialized in this project's unit test environment, so the timer/controller itself can't be exercised end-to-end in a plain `flutter test` run.
- **Publish path field list:** `DraftRepository.publishMenu()` (cafe_countryside_menu/lib/features/shared/repositories/draft_repository.dart) builds the `menu/current.items[]` map with an explicit hand-written field list, not a generic `item.toJson()` spread. Any new field added to `DraftItemModel` must also be added to this map by hand or it silently never reaches the published Firestore document, even though the admin draft/editor UI saves it fine. Always grep this file when adding item fields.
- **Item field checklist:** Adding a new per-item field touches up to 4 places: `draft_item_model.dart` (model: constructor/fromJson/toJson/copyWith), `item_form.dart` (admin editor UI), `draft_repository.dart` publish map (see above), and optionally `item_model.dart`/`item_card.dart` only if it must be customer-visible — omit those last two to keep a field admin/back-of-house-only.
- **web/index.html is shared by every SPA route** (public menu + admin), so any blocking third-party `<script>` added there (e.g. jsdelivr's `pica.min.js` for `flutter_image_compress`, admin-only) delays first paint for menu customers too — always add `defer`/`async` unless the script must run before Flutter boots. Fixed 2026-09-04 after a Safari/iPhone slow-load complaint.
- **`main()` in `lib/main.dart` should never `await` anything customers don't need for the page they're on before `runApp()`.** `PosAppCheckService.activate()` is only for `/checkout`'s REST calls (see `pos_app_check_service.dart`'s own 8s-timeout doc) but used to be awaited before `runApp()`, so every visitor — including menu-only browsers — could eat up to 8s of blank screen. Changed to `unawaited(...)` 2026-09-04; `getToken()` already has a null-safe fallback for "activation not ready yet." Apply the same "does this route need it?" check before adding any future blocking startup call.
- **Flutter Web default renderer on Safari is likely CanvasKit** (Safari lacks WasmGC/skwasm support), a heavier WASM download than the HTML renderer — worth testing `--web-renderer html` (or the current-version equivalent dart-define, verify against installed Flutter version first) for this text/image-only menu page if Safari load times are still an issue after the 2026-09-04 fixes.
- **[2026-09-07] `flutter run -d web-server` (debug mode, tried for a
  live hot-reload dev session) is NOT reliable enough for handing a URL
  to a real person to test — confirmed on BOTH ends, not just my own
  automation.** First found via automated re-connects (a fresh
  headless-Chromium browser against an already-running debug session
  loads blank — HTTP 200, nothing paints). Then the café owner hit it
  independently in their own real browser: `menu_design`'s page showed
  nothing at all, and separately billing_cafe's SAME debug-mode session
  threw `firebase_auth/api-key-not-valid` on sign-in even though the
  emulator config was verifiably correct (confirmed via a fresh
  automated reconnect against the exact same URL, using the exact same
  emulator — no code or config bug, sign-in worked fine there). The CLI
  own hint explains why ("The web-server device requires the Dart Debug
  Chrome extension for debugging") — without that extension the debug
  session's state gets inconsistent across reconnects/hot-restarts in
  ways a plain release build never does. **Fix that actually resolved
  both real reports**: kill the `flutter run -d web-server` process,
  `flutter build web` a real release build, serve it with `python3 -m
  http.server` instead — zero repeats of either symptom afterward, this
  session or before it. **For any future "give me a URL to test" ask —
  always use a static release build, never `flutter run -d web-server`**,
  even though the latter is faster to update on a code change (worth the
  rebuild time given how confusing these symptoms are to a real user who
  has no way to know it's a dev-server artifact, not their setup or the
  app itself being broken).
- *(superseded detail, kept for context)* automated screenshot
  verification specifically: use a real `flutter build web` release
  build served statically instead (proven reliable across many
  reconnects all session) — reserve `flutter run -d web-server`
  for the human's own single real browser session, not repeated
  automated reconnects.

## Do-Not-Repeat

- [2026-10-21] Bug Logs = first ANONYMOUS write surface on cafe-countryside-menu: rules cannot rate-limit, so a scripted client could exhaust the free 20k writes/day and block admin saves/Publish (menu reads unaffected). Kill switch: set anonymous clientLogs create to false + deploy rules. PublishBanner is only on Dashboard/Sections/Items (not Promotions/Settings) and hides itself when nothing is pending.

- [2026-10-21] POS (billing-cafe menu_repository.dart:84-85) maps categoryName from section names; items in the reserved chef-only section have none, so they lose their category heading on the POS manual-bill screen. Sections page ReorderableListView renumbers by index: never filter that list (search) while drag-reorder is on. Items arrows use visible index: hide while searching. SnackBars get hidden by hideCurrentSnackBar, so do not use them for Undo.

- [2026-10-21] Draft ops: never whole-draft Undo or whole-doc _save for new bulk ops (stale write reverts live sold-out toggles); use a transaction on the fresh draft + inverse patch. Never renumber untouched items (countDraftChanges counts sortOrder). Never touch `state`/`ref` after await in DraftNotifier (auto-disposed, see appendBulkImport). Chef-only reserved-section items store chefOnly=true (item_form.dart:175-177), not false.
- [2026-10-21] Check prod data before adding 'quality' warnings: 100/100 items have no image, 70/100 no description, so those checks would be pure noise.

- [2026-10-21] 'Two Chef Special chips' on prod was DATA (a real section named 'Chef Specials' next to the system chip), not a code bug. Check prod menu/current before hunting in code.
- [2026-10-21] Bash heredoc with apostrophes failed again: write python edit scripts to the scratchpad with the Write tool.

- [2026-10-18] Before calling a prototype feature 'out of scope', grep plan/phase1.md (J.8 lists Veg-only chip, detail sheet, tighter cards as Phase 1). I wrongly called them extras in the first gap report.
- [2026-10-18] When patching plan/phase1_wireframe.html with a rep_fn-style script, the replaced region ends at the NEXT top-level function; a replacement that also contains the following function creates a duplicate definition. Split such replacements.

<!-- Mistakes made and corrected. Each entry prevents the same mistake recurring. -->
<!-- Format: [YYYY-MM-DD] Description of what went wrong and what to do instead. -->

- **[2026-09-05] `OrderCartLine.copyWith`'s `notes: notes ?? this.notes` can never express "clear this field to null" — only "leave it as-is" (pass nothing/null) or "set a new non-null value".** Caught while building `phase_plan/notes_in_order.md` Task 1's `CartNotifier.setNotes(menuItemId, String? notes)`: calling `line.copyWith(notes: normalizedOrNull)` to clear a note would have silently kept the old note instead, since `null ?? this.notes` always resolves to the existing value. Fixed by having `setNotes` construct a new `OrderCartLine(...)` directly instead of going through `copyWith` for this one case. **Any future method on this class that needs to explicitly null out `notes` (or any other nullable field `copyWith` treats the same way) must NOT use `copyWith` for that — either construct the object directly, or first add a real "clear" sentinel/flag to `copyWith` itself.** `setQuantity`'s existing use of `copyWith(quantity: ...)` is unaffected (it never touches `notes`).

## Decision Log

- [2026-10-21] Bug Logs lack a build id; the /check-bug-logs skill (plan phase1a Part E, billing-cafe pattern) needs an optional clientLogs.build field (1a-L0, the only rules change in 1a) and a prod build script with --dart-define=BUILD_ID. Read-only access = keyless service account bug-log-reader@cafe-countryside-menu via gcloud impersonation; setup changes IAM so ask first. Emulator test: Authorization Bearer owner.

- [2026-10-21] DraftNotifier has 12 _save() callers (whole-draft set from a stale in-memory copy): stale form value overwrites a live sold-out toggle (updateItem), stale list drops another admin new section (reorderSections). Plan phase1a step 1a-7 moves them onto a fresh-draft transaction. Rules cannot be tightened for staff because setAvailabilityLive must write menuDraft.

- [2026-10-21] Bug Logs (mirrors billing-cafe clientLogs): top-level `clientLogs/{id}`, types ERROR/WARN, expireAt = +7d, admin page /admin/bug-logs deletes expired (owner/manager). Customers are ANONYMOUS, so rules allow public create with fixed keys/size caps/server time/expiry<=8d and the client caps one session at 30 logs + 30s dedupe (LogGate). Rules MUST be deployed before the app build or log writes are silently denied. New catch blocks should call logClientError/logClientWarn (core/logging/client_log.dart).
- [2026-10-21] Read-only PROD access for this project: public docs (menu/current, businesses/*) can be read with an unauthenticated GET to firestore.googleapis.com/v1/projects/cafe-countryside-menu/databases/(default)/documents/<path>. Anything admin-only needs the billing-cafe style read-only service account (scripts/setup-bug-log-reader.ps1 pattern, changes IAM: ask first).

- [2026-10-18] First-load pop-up = ONE owner choice (none / promo:<id> / rotate / chef / best / sec:<id>) + one frequency; no fallback, no 'section wins'. Veg-only chip dropped (café always veg). Prototype keeps legacy secPopup/promo fields derived via syncFirst(); plan field is firstLoadPopup.

<!-- Significant technical decisions with rationale. Why X was chosen over Y. -->

- **[2026-10-07] `origin/notes-and-order-number` is 3 commits AHEAD of master (fast-forward) and holds per-item notes, orderNotes, cafe-closed strip, cart revalidation, tableNumberEnabled.** Merge it before any Phase 1 work. POS (C:\dev\billing-cafe) already accepts `orderNotes` (<=300, string, key optional) and rejects any other new top-level payload key.
- **`BusinessRepository.saveBusiness` does a whole-doc `set()`** — fields missing from `BusinessModel` get erased on every Settings save, and stale Settings pages overwrite other edits. New business-doc fields must go in the model; independent writers should use field-level `update`.
- **Popup once-per-load guards must live in an app-level keepAlive provider, not MenuPage State** (MenuPage rebuilds on every context.go('/')). cafeOpenProvider depends on the POS App Check token (activated unawaited) so it can be unknown/slow at load; treat unknown as open.
- **OrderCartLine is rebuilt field-by-field in setNotes/revalidateCart** — a new field silently resets on those paths; look data up by item id instead.
- **[2026-10-15] Phase 1 plan-vs-code review gotchas:** (1) `ItemCard._addToCart` shows a floating SnackBar via the page Scaffold — inside a modal section pop-up it would be hidden/overlap the CTA, so ItemCard needs an in-popup flag to suppress it. (2) `SectionChipBar` is only rendered `if (menu.sections.isNotEmpty)` and uses 32px-high `Chip`s (<48px tap bar). (3) `cafeOpenProvider` is `autoDispose`; a keepAlive coordinator watching it pins the value for the whole session. (4) `firebase.json` has no `headers` (default max-age=3600 on index.html/bootstrap). (5) `git merge --ff-only origin/notes-and-order-number` will refuse while local `.wolf/*` edits are uncommitted (branch also edits them). (6) Sections page is draft/Publish-based; special-section tiles are live — label per block.
- **Flutter 3.44.8 (C:\src\flutter) dispatches the 'flutter-first-frame' Event on window** (engine platform_dispatcher.dart) — use it to remove an index.html splash; re-check on Flutter upgrades.

- [2026-10-18] Shell heredocs with apostrophes/`'EOF'` sometimes break the Bash tool: write files with the Write tool and python edit scripts into the scratchpad instead.
- [2026-10-18] Non-web browser_storage stub is a NO-OP store (not memory) so tests never leak state; inject MemoryStore via localStoreProvider/sessionStoreProvider overrides. Never ref.watch(menuControllerProvider) from checkout (starts its 20-min timer): use ref.exists first.
- [2026-10-18] Phase 1a deviation: business-doc display subset cache (J.15 #4) NOT built; businessProvider stays fail-closed (ADD hidden until it loads), so on repeat visits cached menu paints first and ADD/cart icon/name appear a moment later. Revisit after D.5 measurement.

- [2026-10-18] Pop-ups are go_router routes (/popup + PopupSpec extra); Back closes them (spike S1 Plan A passed on desktop Chrome). Firestore web SDK wraps exceptions thrown inside runTransaction callbacks: match on message text. Local testing: own emulator on ports 8091/9108 (billing_cafe's may already hold 8081/9098) + `--dart-define=USE_FIREBASE_EMULATOR=true --dart-define=FIRESTORE_EMULATOR_PORT=8091 --dart-define=AUTH_EMULATOR_PORT=9108`; admin sign-in via emulator popup works (page appears ~2 s after click); full reload on /admin/x returns to login.
- [2026-10-18] Do not test Firestore rules by PATCHing real-shaped docs (menu/lastPublishedDraft) in the app's emulator DB: it pollutes the app state.

- [2026-10-19] chefOnly ("show only in Chef Special"): effective only if isChefSpecial; ignored (items return to normal places) when the Chef Special system section is hidden; search with no chip still finds them. Any new item field must also go in draft_repository publish map (done for chefOnly).

- [2026-10-19] Local two-app test: POS emulator (firebase/ in billing-cafe, auth 9099/fs 8080) + menu emulator on 8091/9108; build POS with --dart-define=USE_FIREBASE_EMULATOR=true --dart-define=MENU_FIRESTORE_EMULATOR_PORT=8091, serve via firebase/dev-seed/qa/serve.mjs (5050). Seed items need requiresKitchen:true or they become Counter Items that skip the kitchen. chrome-devtools click/fill are unreliable on Flutter inputs: prefill name/phone via localStorage key wnc:v1:customer; for POS buttons dispatch pointer events at coordinates; use emulate viewport 1400x1200 so bottom buttons are reachable.
- [2026-10-21] Plan gotchas: exclude updatedAt/createdAt from Undo before/after clash test; a Dart .timeout does not cancel a Firestore transaction (make non-idempotent ops like bulk price repeat-safe via opId); bulk price must use integer basis-point maths, never doubles; keep firestore.rules with the open clientLogs rule out of git commits and always deploy with --only.
- [2026-10-21] Do not use a client opId to make bulk price repeat-safe: a closed/reopened dialog makes a new id and it adds a field to the draft doc. Use verify-read after timeout + temporary lock.
- [2026-10-21] Dart web ints are doubles: never multiply two 32-bit values (FNV prime) directly; use 16-bit halves. flutter test --platform chrome cannot load tests that import client_log.dart (Connection closed); keep pure logic in a Flutter-free file and check via dart compile js + node. Rules REST tests need no npm: unsigned alg:none JWT = signed-in user, Bearer owner = bypass.
- [2026-10-21] The auto-mode classifier blocks even the PUBLIC unauthenticated prod menu GET from the assistant: write tools to accept --from-file and let the owner run the prod read. Firestore REST: read inside a transaction with :batchGet {transaction}, not GET ?transaction=. Never process.exit() in Node scripts with open fetch handles on Windows (crash 0xC0000409): set process.exitCode.
- [2026-10-21] Test-writing gotchas: my own arithmetic in rounding expectations was wrong three times (check by hand: 4950*1.1=5445 -> nearest rupee 5400, nearest 5 rupees 5500; 19800 -> 20000). A mutation that survives means the guarded line is redundant by construction: add a test that exercises the second guard directly (applyUndo ignoring timestamp keys).
- [2026-10-21] BROWSER RECIPE (emulator, real SDK, admin UI): (1) temp firebase config with emulators.auth+firestore (the repo firebase.json has no emulators block; delete it after); `firebase emulators:start --config firebase.e2e.json --only auth,firestore --project why-not-cafe-menu-dev`. (2) `flutter build web --release --output build/web_e2e --dart-define=USE_FIREBASE_EMULATOR=true --dart-define=FIRESTORE_EMULATOR_PORT=8080 --dart-define=AUTH_EMULATOR_PORT=9099`. (3) serve with a node static server that does path.resolve(root) and SPA fallback. (4) Seed with tool/seed_from_prod.mjs --from-file ... (5) Flutter canvas: run `document.querySelector('flt-semantics-placeholder')` focus+click via evaluate_script to get a semantics tree, then take_snapshot + click(uid) = TRUSTED clicks (needed for the Google popup). Popup page is 'Auth Emulator IDP Login Widget': Add new account (email), Sign in. Look up the uid at POST :9099/identitytoolkit.googleapis.com/v1/projects/<p>/accounts:query (Bearer owner), then seed admins/<uid>. (6) NEVER reload after sign-in: the restored session calls the real identitytoolkit ('API key not valid'); clear IndexedDB + localStorage and sign in again. (7) Buttons under the red 'emulator mode' strip are unreachable; scroll with WheelEvent dispatched on FLUTTER-VIEW. (8) Tooltip steals the first click on icon buttons: click twice or tap by coordinates.
- [2026-10-21] ScaffoldMessenger queues snackbars: call hideCurrentSnackBar() before showing an outcome that must be seen now (Undo). DropdownButtonFormField(initialValue) asserts if the items list loses the value: use a controlled DropdownButton when the list can change under the dialog. Selection bars on phones: Wrap, not Row.
- [2026-10-22] ListTile inside a coloured Container/DecoratedBox trips a debug assertion (ink invisible): use Material(color, shape) as the panel. Any widget that calls ref.read(draftProvider.notifier).<async method> must keep draftProvider alive (ref.watch somewhere in the tree), or the autoDispose notifier loses its ref mid-await. Records compared with == do not accept matchers (isEmpty): split the expects.
- [2026-10-22] Notifier methods must not share a name with a top-level function they call (inside the class the member wins): saveQuickItem / saveQuickSection call quickEditItem / quickEditSection.
- [2026-10-22] Row prices must use AdminCopy.rupees (no silent rounding): the old toStringAsFixed(0) showed 59.75 as ₹60. Emulator recipe shortcut: create the Google account via POST :9099/identitytoolkit.googleapis.com/v1/accounts:signInWithIdp (postBody id_token JSON + providerId=google.com) to get the uid, seed admins/<uid>, then sign in once in the popup and click the existing account.
- [2026-10-22] tester.tap twice cannot make two presses land before a frame: to test a re-entrancy guard call the function twice un-awaited, and ALWAYS mutation-check a guard test (remove the guard, the test must fail). riverpod 3: Override type comes from package:flutter_riverpod/misc.dart; MenuController name clashes with a Flutter widget (import with a prefix).
- [2026-10-22] Bulk price: amount field starts EMPTY (Apply disabled) like the Move target; lock only when OpOutcome.afterTimeout (unverified/not-saved timeout), never for definite failures or verified-applied timeouts.
- [2026-10-22] 1a-7: the draft is only written by DraftRepository.updateDraft (plus initFromMenu/discard/publish): never reintroduce saveDraft in the notifier. New ids are generated once (newIdProvider) BEFORE the transaction; closures reset their results every run.
- [2026-10-22] Customer 'ADD' buttons AND section/Chef first-load pop-ups both require businesses/default.selfOrderEnabled=true (Settings > Enable self-ordering). If both are missing, check that switch first (Dashboard 'First-load pop-up' line says why). Admin Dashboard reads the cached customer businessProvider, so it shows stale 'Self-ordering: Off' until a full page reload after saving Settings (pre-existing, not 1a). chrome-devtools fill() drops the first char in Flutter fields: use click + Control+A + type_text. Scroll Flutter lists via WheelEvent on flutter-view; offscreen semantics nodes ignore clicks. Use isolatedContext for the customer tab so the admin session is not lost.
- [2026-10-22] businessProvider (cached customer business doc) must be invalidated after any admin save of business fields, otherwise the Dashboard shows stale Self-ordering/pop-up state. Table number 'required' = tableNumberEnabled && tableNumberRequired, enforced at Place Order from the FRESH business read (order requests go to the counter project, so no server-side rule can enforce it).
- [2026-10-23] Owner tools switch (businesses.adminToolsEnabled, default true): adminToolsOnProvider treats LOADING as off and a failed read as ON (also during Riverpod retries); Settings save must invalidate BOTH businessProvider and adminBusinessProvider. Tests that pump Items/Sections need adminBusinessProvider overridden (harness does; a missing override leaves retry timers pending). Node 24: run script tests with a glob (node --test "scripts/test/*.test.mjs"), not a directory. No python in this shell: use node/sed for scripted edits.
- [2026-10-23] BRANCH DIVERGENCE: Phase 1 was built on local branch phase1-planning (from commit 955e360), NOT on origin/loyalty_record_screen, so the Sep 27 deploy (658a755: bilingual sliding card, 3-step tracker, 15 s polling, WhatsApp phone wording) was lost at the Oct 19 deploy. Restored 2026-10-23 on top of 1a. Before building a new phase: run git branch -a and git log HEAD..origin/<each branch> to find commits not in HEAD. master is still the Sep 4 merge and is NOT the trunk; admin-panel-optimisation is. widget tests use the Ahem font: overflow can only be judged in a real browser. PageView builds only the visible page (off-screen text is not in the tree).

- [2026-11-09] Order create (`OrderRequestRepository.createRequest`): the phone picks the doc id (`?documentId=`), retries ONCE after a network drop or a clock-skew 403 (times shifted by the reply's `Date` header, exposed via CORS), and confirms with a public GET on 409/403. The POS create rule (billing-cafe/firebase/firestore.rules ~1544) needs `expiresAt` in [server now, +30 min] and sets no limit on the doc id; order life is 3 min so a phone clock >3 min slow is refused. Logs carry Firestore status+message, `clockOffsetSec`, field LENGTHS only. Null-check `AnimationController.dispose` crash = Flutter stretch-overscroll bug, expected (decode with scripts/decode-stack.mjs; maps in deploy_backups/sourcemaps). Never run `python - <<EOF` with an empty heredoc in Bash here: it hangs.

- [2026-11-09] LOCAL ORDER TEST RECIPE (verified): (1) POS emulator with REAL rules: `cd billing-cafe/firebase; firebase emulators:start --only firestore --project demo-why-not-cafe` (8080). `emulators:exec` runs scripts through cmd (use `cd /d D:\...`). Real-rules Dart check: `test/emulator/order_create_emulator_check.dart` (VM, not _test so plain flutter test skips it). (2) Menu emulator on 8091 with `--config firebase.e2e.json` (NOTE: cafe_countryside_menu/firebase.e2e.json is TRACKED - never overwrite/delete it; use a scratchpad config) + `node tool/seed_from_prod.mjs --host localhost:8091`, plus businesses/default {selfOrderEnabled:true} and POS businesses/why-not-cafe/public/cafeStatus {open:true}. (3) build web_e2e, serve on 5050 (Chrome blocks 5060 as unsafe). (4) chrome-devtools: enable semantics, click `[role=button]` via JS, Place Order is under the red emulator strip so focus() it via JS and press Enter. Prefill name/phone via localStorage `wnc:v1:customer`={name,phone} (fill drops first char). http on web uses fetch: patch window.fetch to simulate lost replies. `flutter test --platform chrome` does not load here.

- [2026-11-12] ORDER LINES / OPTIONS: cart identity is menuItemId only (cart_provider addItem/setQuantity/setNotes/removeItem), so same item with different choices cannot be separate lines. POS rule checks `lines` only as list 1-30 (no per-element schema) so a new `options` key inside a line needs no top-level rules change, BUT POS buildValidatedCartLines re-prices from live menu and copies only notes: options must be implemented POS-side FIRST (old POS would drop options and undercharge). Phase 25 online payment pricing must also price options. Plan in plan/phase2.md.

- [2026-11-16] PHASE 1b PLAN (plan/phase1b.md): sister project is D:\dev\wncc_ops (NOT D:\wncc_ops): pendingLogins + NotSetUpScreen + "Link" flow. Decisions: collections adminRequests/{uid} + adminActivity/{id}; nobody can edit/delete OWN admins doc (guarantees >=1 owner without counting); activity age judged from server `at` (no expireAt, a wrong device clock can't break writes); AdminGuard shows Access Denied on read ERRORS too, so a request must be written only for a server-confirmed missing doc; keep currentAdminProvider's Future type (6 tests override it); real admins docs may lack uid/createdAt, so update rules check changed keys only. core/time_format.dart has no date formatter (only format12h).

- [2026-11-16] PHASE 1b BUILT (plan/phase1b.md sections 8-9, owner guide plan/owner_guide_1b.md): Team & access (/admin/team), Activity history (/admin/activity), Menu recovery (/admin/recovery); all owner-only. Owner decisions adopted: access events kept 90 days, rest 7; only singh.jitendra1620@gmail.com may delete recovery points (rules isRecoveryAdmin + kRecoveryDeleterEmail, a test compares them); recovery = last 5 CHANGE days, restore goes into the DRAFT never live; sold-out keeps its CURRENT state on restore.
- [2026-11-16] GOTCHAS: (1) test/support/fake_draft_repository.dart IMPLEMENTS DraftRepository: never change/add public members there without updating the fake. (2) Providers must not touch FirebaseFirestore.instance when built (tests have no Firebase): resolve lazily. (3) A stranger cannot READ adminRequests/{uid}, so create with set() and on permission-denied update(attempts: increment(1)). (4) Rules tests: node tool/rules_tests/team_rules_test.mjs via firebase emulators:exec with a SCRATCHPAD config (firebase.e2e.json is tracked). (5) In bash, node -e with quotes/backticks breaks: write patch scripts with the Write tool. (6) A widget test that pumps two apps in one test reuses the ProviderScope state; split into two tests. (7) AdminGuard shows Access Denied on read ERRORS too; requests are written only for AccessReason.notSetUp.
- [2026-11-16] PHASE 1c review (plan/phase1c.md): Activity page countDeletable() scans up to 2000 docs per open (plan promised count()); fetchPoints(400) downloads whole menus; adminActivity rules do not tie area/retainDays to role; no sold-out auto-reset exists.
- [2026-11-16] 2nd review: recovery Preview lists only fields in recovery_core.dart _fieldLabels (new item fields are invisible there: add to checklist); customer sold-out auto-reset must be honoured by POS too (same menu/current); orders CSV with customer phones sits untracked and un-ignored in repo root (never git add .); working tree mixes 1b + SKIP_APP_CHECK + dev-link docs, commit separately.
- [2026-11-16] PERF REVIEW: main.dart.js 1.24 MB gz serves admin+customer (Hosting Spark ~360 MB/day => ~290 cold visits/day: VERIFY); every menu visit triggers App Check/reCAPTCHA Enterprise token (free ~10k/month: VERIFY, order submit is fail-closed); index.html lacks preconnect to gstatic; pica.min.js unpinned from jsdelivr for all visitors. Customers cost ~2 reads/visit: admin scans are the real quota risk.
- [2026-11-16] CHECKED (read-only): reCAPTCHA Enterprise key lives in why-not-cafe-prod (billing OFF, works), NOT in cafe-countryside-menu; App Check enforcement UNENFORCED in both projects (NEVER click Enforce on cafe-countryside-menu: menu web SDK sends no token). 30d assessments 4146 (41% of 10k), last week ~225/day. Hosting 4.56 GB/30d on Spark (~152 MB/day vs 360 limit) => ~1.1 MB per visit. Monitoring API needs billing; use recaptchaenterprise v1 keys/<key>/metrics instead. pica served as 10.0.3. Menu client Place Order is fail-closed without App Check token even though server does not enforce.
- [2026-11-16] VERIFIED on emulator with real SDK: access request create and +1 (fresh app load only), Link batch (existsAfter), role/active transaction, live flip of a Staff screen, Activity delete-old, recovery delete. Hosting free limit is 10 GB per MONTH (site disabled until next month). reCAPTCHA Essentials 10k/month then 429 until the 1st; billing: first 10k free then 8 USD flat to 100k. POS ignores availableFrom/Till and has no cost fields; public/cafeStatus needs no App Check. Cloudinary preset unsigned in client; menu API key has no referrer restriction.
- [2026-11-17] FACT: Phase 1b was DEPLOYED to prod 2026-11-16 16:40 IST (rules 11:10:10Z then hosting 11:10:28Z, build 4728233+wip, live rules identical to local firestore.rules); working tree still UNCOMMITTED (47 entries). Owner wants to STAY ON SPARK: no billing; Phase 25 (Cloud Functions, Blaze) conflicts; plan SP-1 fail-open when no App Check token (server unenforced), watch reCAPTCHA 10k/month and Hosting 10 GB/month. Docs phase1b/CHANGELOG still say not deployed.
- [2026-11-17] SP-1 DONE LOCALLY (uncommitted, not deployed): OrderRequestRepository.appCheckRequired default false (flag APP_CHECK_ENFORCED), tokenWait 3s / readTokenWait 1s; without token the order is sent without the header (server UNENFORCED) + Checkout.appCheck WARN. Real-browser proof: simulate 429 by patching window.fetch for firebaseappcheck.googleapis.com via navigate_page initScript AND clearing IndexedDB firebase-app-check-database (App Check re-uses a saved 1h token). Before bounded waits the order took 20-35 s (eats the 3 min code life); after: ~1.9 s. DEV orders only (why-not-cafe-dev), fake name Test Claude (ignore). 3 commits fef327a 0a5bea0 9611a1e not pushed.
- [2026-11-17] CONSOLE (Usage and billing, Nov 16 23:45): Hosting downloads 2.6 GB of 10 GB/month (25.5%), ~162 MB/day, projected ~4.9 GB for Nov; Firestore reads 1.2K/50K per day, writes 225/20K; Spark No-cost. Hosting limit is MONTHLY. 'Downloads' on Hosting>Usage is a metric box, not a button.
- [2026-11-17] MEASURED (flutter build web --dump-info, info.json): main.dart.js 4.2MB raw / 1.23MB gzip / 0.94MB brotli. Flutter framework 47% + engine 16%; admin code 222KB + admin-only libs 177KB raw = ~11%. Deferred admin loading would save only ~10% (not 25-35%): S1 downgraded. Hosting Spark over limit => site disabled until next month; upgrading to Blaze re-enables immediately; Blaze: 10GB/mo free then 0.15 USD/GB.
- [2026-11-17] LIVE TRACE: usable menu ~18-20s on Fast3G+4xCPU cold; 7MB canvaskit + serial firebase js dominate, reCAPTCHA (~350KB, 3 req) + 460KB fonts load per visit though token never checked. CrUX LCP measures the HTML skeleton only. POS customerOrderRequests create has NO rate bound (App Check unenforced) => bounded-id slots (like clientLogs) is the Spark-compatible fix, needs POS repo change.

- [2026-12-02] Deploy state: do not trust STATUS/memory notes. Check live with `firebase hosting:channel:list` (billing PROD site: --site cafecountrysidekot) and compare live rules. Billing PROD (2026-11-13 23:38) already has phase 23f, its rules and the Home card colours.
- [2026-12-02] If every Flutter test fails to load, run `flutter pub get --enforce-lockfile` first (PUB_CACHE moved to D:DevCachePubCache). Do not pipe a long test run only through tail: no progress is visible.
- [2026-12-04] Phase 25-pre increment C (customer link page): plan lives in D:\dev\billing-cafe\phase_plan\phase25_pre_order_link\ (not in this repo). OWNER DECISIONS: NO "Add items" button and no cafeStatus read in C (moves to D2; exactly one read per open/Refresh); all three OrderLink.* log sources added to rules now; link page shows BOTH languages together (Hindi with English under it, no switch); build now without billing tag p25pre-B2 (source = billing HEAD 802931a), no deploy.
- [2026-12-04] ORDER LINK page (/o/<id>): lib/features/order/{data/order_link_repository, models/order_link_view, providers/order_link_provider + recent_order_link, presentation/order_link_page + order_link_strings}. Guard test scans files named order_link*/my_order*: every catch must log; no linkId in log calls. `/o/` start URL defers App Check (PosAppCheckService.activateForStartUrl; checkout calls activateIfDeferred). Link navigation uses context.go (push does not change the address bar on web).
- [2026-12-04] Gotchas: Firebase hosting emulator on Windows ignores ALL firebase.json headers (glob-slash makes backslashes): test headers only on a real channel. An injected Future<String> with .timeout(onTimeout: () => null) throws: re-type as Future<String?> first. find.byType(ButtonStyleButton) finds nothing: use find.bySubtype. The Bash/Write path collapses double backslashes inside node patch scripts: use the Edit tool for escaped strings. Local two-app e2e: POS emulators 8080/9099, menu 8091/9108, remove `.firebase-emulator-warning` element via JS so bottom buttons are clickable.
- [2026-12-04] TaskStop on `firebase emulators:start` kills the shell but leaves node/java listening on Windows; check ports and ask the owner before stopping them.
