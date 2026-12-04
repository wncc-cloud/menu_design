# anatomy.md

> Auto-maintained by OpenWolf. Last scanned: 2026-12-04T19:25:36.554Z
> Files: 171 tracked | Anatomy hits: 0 | Misses: 0

## ../../../../../../private/tmp/claude-502/-Users-wncc-Documents-development-projects-menu-design/5b8fb5be-2a0d-47f0-8346-dc05e8e6d13d/scratchpad/


## ../../../../AppData/Local/Temp/claude/c--Users-singh-Documents-dev-code-menu-design/1b18ddd5-fbae-4cf3-b22f-e6870ef1dada/scratchpad/


## ../../../../AppData/Local/Temp/claude/c--Users-singh-Documents-dev-code-menu-design/812d24a3-7f0b-493b-a059-3282a5cd312f/scratchpad/


## ../../../../AppData/Local/Temp/claude/c--Users-singh-Documents-dev-code-menu-design/a09a7594-cda7-4d7d-bc39-b8fc62ca7b67/scratchpad/

- `addbugs.mjs` — Declares p (~433 tok)
- `serve.mjs` — Tiny static server with SPA fallback for the local emulator build. (~311 tok)

## ../../../../AppData/Local/Temp/claude/c--Users-singh-Documents-dev-code-menu-design/c39de5fd-fb26-4063-8889-69e5fc504280/scratchpad/


## ../../../../AppData/Local/Temp/claude/c--Users-singh-Documents-dev-code-menu-design/ccc67a73-2a74-44b9-aa88-c5a31253e0ed/scratchpad/


## ../../../../AppData/Local/Temp/claude/c--Users-singh-Documents-dev-code-menu-design/ccc67a73-2a74-44b9-aa88-c5a31253e0ed/scratchpad/emu/


## ../../../../AppData/Local/Temp/claude/c--Users-singh-Documents-dev-code-menu-design/dd31c90a-eeaf-40fb-bd8e-4eed5ac9263f/scratchpad/


## ../../../../AppData/Local/Temp/claude/c--Users-singh-Documents-dev-code-menu-design/e702611f-e4f3-428a-80f4-5d611bc0e46e/scratchpad/


## ../../../../AppData/Local/Temp/claude/c--Users-singh-Documents-dev-code-menu-design/f9159941-14a0-463a-a698-f86ff57b169f/scratchpad/


## ../../../../AppData/Local/Temp/claude/c--Users-singh-Documents-dev-code-menu-design/f9159941-14a0-463a-a698-f86ff57b169f/scratchpad/rules2/


## ../billing-cafe/phase_plan/

- `phase25_payment_flow.md` — Phase 25 — moved (~272 tok)

## ../billing-cafe/phase_plan/phase25/

- `00_README.md` — Phase 25 — Online payment for self-orders ("pay in the app, cashier approves") (~2474 tok)
- `01_design.md` — 01 — Final design (read first) (~4365 tok)
- `02_review_findings.md` — 02 — Review findings (code audit, 2026-11-09) (~2474 tok)
- `03_edge_case_register.md` — 03 — Edge case register (~2717 tok)
- `04_refund_and_status_guide.md` — 04 — Refund statuses, refund process, partial payment and partial refund (~1814 tok)
- `05_policy_pages_draft.md` — 05 — Policy pages (English text; Hindi in 05b) (~1181 tok)
- `05b_hindi_text_draft.md` — 05b — Hindi text draft (to be checked by a Hindi speaker before release) (~1730 tok)
- `06_owner_checklist.md` — 06 — Owner checklist (every manual step, in order) (~3795 tok)
- `07_provider_contract.md` — 07 — Payment provider contract (so the gateway can be changed later) (~3436 tok)
- `08_api_and_data_contracts.md` — 08 — API and data contracts (exact shapes) (~5173 tok)
- `09_build_conventions.md` — 09 — Build conventions (the details nobody should have to invent) (~2413 tok)
- `10_inc_A_server_skeleton.md` — Increment A — Server skeleton (no money, no real gateway) (~1781 tok)
- `11_inc_B_settings_killswitch.md` — Increment B — Settings, kill switch and `onlineConfig` (still no money) (~1506 tok)
- `12_inc_C_pricing_start_payment.md` — Increment C — Pricing, staging cart, `onlineStart`, `onlineStatus` (fake provider) (~1425 tok)
- `13_inc_D_webhook_state_machine.md` — Increment D — Webhook, capture, promotion, timers (fake provider) (~2132 tok)
- `14_inc_E_counter_rules_approve.md` — Increment E — Rules and the counter: see it, claim it, approve it (~2406 tok)
- `15_inc_F_refunds.md` — Increment F — Refunds (reject, expiry, item, excess, cancel) and the Admin Payments screen (~2569 tok)
- `16_inc_G_menu_app_customer.md` — Increment G — Menu app: customer choice, status page, recovery, policy pages (~1894 tok)
- `17_inc_H_real_gateway.md` — Increment H — Blaze, secrets and the real gateway adapter (TEST mode, DEV only) (~1860 tok)
- `18_inc_I_hardening.md` — Increment I — Hardening: threat model, chaos, breaker, reconciliation, monitoring, review (~1336 tok)
- `19_inc_J_rollout.md` — Increment J — Rollout (DEV UAT, PROD with the switch OFF, staff test, low cap) (~1112 tok)
- `20_inc_K_auto_approve.md` — Increment K — Optional auto-approve (immediate, or after N minutes) (~1301 tok)
- `21_runbooks.md` — 21 — Runbooks (written now so nobody improvises with money) (~1367 tok)
- `22_environments.md` — 22 — Environments, test stages, and the single menu project (~1403 tok)
- `23_staff_guide.md` — 23 — Staff guide: online-paid orders (draft; finalised and printed in Increment J) (~1099 tok)

## ../billing-cafe/phase_plan/phase25_pre_order_link/

- `00_README.md` — Phase 25-pre — Order link + add-on requests (pay later only) (~1306 tok)
- `01_design.md` — 01 — Design (read first) (~4645 tok)
- `02_code_audit.md` — 02 — Code audit and review (2026-11-16) (~2146 tok)
- `03_edge_cases.md` — 03 — Edge case register (~1769 tok)
- `04_inc_A_data_rules_settings.md` — Increment A — Data, rules and the Admin settings (invisible to customers) (~1051 tok)
- `05_inc_B_publish_and_staff_ui.md` — Increment B — Publish the link with every order, and the staff controls (~1726 tok)
- `06_inc_C_customer_page_view.md` — Increment C — Customer link page (view only) — MILESTONE 1 (~1245 tok)
- `07_inc_D_addon_requests.md` — Increment D — Add items from the link; the cashier's ADD-ON card — MILESTONE 2 (THE FEATURE) (~1842 tok)
- `08_inc_E_whatsapp_qr.md` — Increment E — Send the link: WhatsApp, bill QR, status page (optional, can run in parallel) (~1060 tok)
- `09_owner_checklist.md` — 09 — Owner checklist (decisions and manual steps) (~589 tok)

## ./


## .claude/


## .claude/rules/


## .claude/skills/check-bug-logs/


## .claude/skills/check-bug-logs/references/


## 1a-L0 additions (admin-panel-optimisation branch)


## C:/Users/singh/AppData/Local/Temp/claude/9f99734784d9c02c/02e2a1e6-8036-488f-bcc3-ded5cd4ba5e9/scratchpad/

- `analyze_info.mjs` — Declares f (~624 tok)
- `m_section.md` — M. Gaps filled (2026-11-16, late night): what was checked, what it showed, corrections, new risks (~3704 tok)
- `msg1.txt` (~333 tok)
- `msg2.txt` (~164 tok)
- `msg3.txt` (~165 tok)
- `n_section.md` — N. Phase 1b is LIVE; stay-on-Spark plan; the three open questions explained; code-change audit (2026 (~3244 tok)
- `o_final.md` — O. Owner answers of 2026-11-17 and what was done (read with section N) (~2348 tok)
- `o_section.md` — O. Owner answers of 2026-11-17 and what was done (read with section N) (~1760 tok)
- `o10.md` — ## O.10 Console numbers received (Usage and billing screenshot, 2026-11-16 23:45 India) — closes gap (~630 tok)
- `o11.md` — ## O.11 What is inside the Hosting download, and the emergency exit (measured and read from Google, (~968 tok)
- `o12.md` — ## O.12 First-load speed of the live site, switching technology, and what the order door really has (~1667 tok)
- `patch_m.mjs` — Declares S (~341 tok)
- `patch_n.mjs` — Declares S (~223 tok)
- `patch_o.mjs` — Declares S (~179 tok)

## C:/Users/singh/AppData/Local/Temp/claude/9f99734784d9c02c/146817e0-6a57-4aa0-a78d-8fdd9d1d7d01/scratchpad/

- `patch01.js` — Declares fs (~6078 tok)
- `patch2.js` — fs: patch (~3437 tok)
- `patch3.js` — fs: patch (~981 tok)
- `patch4.js` — fs: patch (~617 tok)

## C:/Users/singh/AppData/Local/Temp/claude/9f99734784d9c02c/146817e0-6a57-4aa0-a78d-8fdd9d1d7d01/scratchpad/new/

- `00_README.md` — Phase 25-pre — Order link + add-on requests (pay later only) (~917 tok)
- `04_inc_A_data_rules_settings.md` — Increment A — Data, rules and the Admin settings (invisible to customers) (~885 tok)
- `05_inc_B_publish_and_staff_ui.md` — Increment B — Create the link (B1), keep it right after every change (B2) (~1525 tok)
- `07_inc_D_addon_requests.md` — Increment D — Add items from the link; the cashier's ADD-ON card — MILESTONE 2 (~1412 tok)
- `09_owner_checklist.md` — 09 — Owner decisions and results (~448 tok)
- `10_owner_guide.md` — 10 — Owner guide: every manual step, in time order (~1923 tok)
- `11_prompts.md` — 11 — Prompts, with self-test (~1604 tok)

## C:/Users/singh/AppData/Local/Temp/claude/9f99734784d9c02c/52ca2676-e8cb-4087-913c-9a05e90dd7f9/scratchpad/

- `ac1.mjs` — A: patch, one (~852 tok)
- `apply_rules.mjs` — Declares add (~134 tok)
- `changelog_patch.mjs` — Declares f (~530 tok)
- `dev1.mjs` — Declares patch (~615 tok)
- `doc10.mjs` — Declares edit (~511 tok)
- `fb_local.json` (~74 tok)
- `fix1.mjs` — Declares S (~319 tok)
- `fix2.mjs` — R: patch (~574 tok)
- `fix3.mjs` — R: patch (~335 tok)
- `fix4.mjs` — A: patch (~1016 tok)
- `fix5.mjs` — A: patch (~439 tok)
- `fix6.mjs` — Declares f (~402 tok)
- `fix7.mjs` — A: patch, itemRow, itemRow (~939 tok)
- `fix9.mjs` — A: patch (~371 tok)
- `hook2.mjs` — Declares rep (~4511 tok)
- `newrules.txt` — ---- Phase 1b: Team & access, Activity history, Recovery points ------ (~2019 tok)
- `plan_append.md` — 8. As built (2026-11-16) (~2230 tok)
- `plan_patch.mjs` — S: r (~493 tok)
- `sel1.mjs` — f: r (~1972 tok)
- `sel2.mjs` — A: patch (~943 tok)
- `serve.mjs` — Tiny static server with SPA fallback for the local build. (~294 tok)
- `wolf_patch.mjs` — , firestore.rules, plan/phase1b.md, owner_guide_1b.md, CHANGELOG.md | flutter test 757 pass, rules 1 (~1576 tok)

## C:/Users/singh/AppData/Local/Temp/claude/9f99734784d9c02c/5a4ffc4d-b046-4659-a7fd-88092d6c8701/scratchpad/

- `make_s1.py` — onlineCaptureOk: ordersUpdateAllowed, ordersUpdateAllowed, ordersUpdateAllowed (~1833 tok)
- `margin.ps1` (~350 tok)
- `margin.py` (~278 tok)
- `patch_r4.py` — rd, rep (~3049 tok)
- `patch_r5.py` — rd, rep (~1546 tok)
- `patch_r6.py` — rd, rep (~3126 tok)
- `patch_r7.py` — rd, wr, rep (~3942 tok)
- `patch_r8.py` — rd, rep (~3595 tok)
- `patch_r9.py` — rd, wr, rep (~2076 tok)

## C:/Users/singh/AppData/Local/Temp/claude/9f99734784d9c02c/61bf5833-ffdc-4a90-8345-5ab0c2c8309a/scratchpad/

- `part10.md` — Part 10 — Detailed specs for four chosen improvements (~2726 tok)

## C:/Users/singh/AppData/Local/Temp/claude/9f99734784d9c02c/859a19f0-b802-49e6-85b4-6ecf4988bd57/scratchpad/

- `patch_plan3.js` — Declares fs (~2500 tok)
- `patch.js` — fs: patch, vFind, payCard, findPays, vFind (~2263 tok)

## C:/Users/singh/AppData/Local/Temp/claude/9f99734784d9c02c/859a19f0-b802-49e6-85b4-6ecf4988bd57/scratchpad/src/

- `base.css` — Styles: 35 rules, 15 vars (~1144 tok)
- `counter.js` — USERS: say, reqCard, vCounter + 3 more (~13238 tok)
- `counter.tpl.html` — Phase 25 preview: Billing counter (POS) (~1151 tok)
- `engine.js` — KEY: def, rd, wr + 7 more (~9198 tok)
- `menu.js` — T: snap, saved, save + 8 more (~14986 tok)
- `menu.tpl.html` — Phase 25 preview: Menu app (customer + owner admin) (~1844 tok)
- `ui.js` — esc: toast, renderSide, logHtml + 5 more (~1251 tok)

## C:/Users/singh/AppData/Local/Temp/claude/9f99734784d9c02c/a90f83a0-d7d1-4845-a15e-0d5d13d1d24d/scratchpad/

- `edit_plan.js` — ` ship with it).\n* Old cached menu bundles:"); (~7406 tok)
- `edit_plan2.js` — fs: rep (~3578 tok)
- `edit_plan3.js` — fs: rep, repLine (~2538 tok)
- `edit_plan4.js` — fs: rep, repLine (~2650 tok)
- `edit_plan5.js` — fs: rep, repLine (~3190 tok)
- `edit_plan6.js` — fs: rep, repLine (~3018 tok)

## C:/Users/singh/AppData/Local/Temp/claude/s/140818801158/scratchpad/


## C:/Users/singh/AppData/Local/Temp/claude/s/395002762002/scratchpad/

- `docs.mjs` — \` also gets \`Cache-Control: no-cache\`; a link path in any Bug Log text is masked. (~1752 tok)
- `mutate.mjs` — Mutation check: break one guard, run the order link tests, expect a failure, (~1448 tok)

## cafe_countryside_menu — order link add items (phase25-pre D2, 2026-12-05)

- `lib/features/order/data/order_link_addon_repository.dart` — café status read, createAddOnRequest (ids, retries, clock skew), request lookup (~3500 tok)
- `lib/features/order/models/order_link_addon.dart` — AddOnRecord(+Store), AddOnProblem, followAddOn, poll timing (~2400 tok)
- `lib/features/order/providers/order_link_add_page_provider.dart` — add page load and Send (~1600 tok)
- `lib/features/order/providers/order_link_addon_cart.dart` — own cart per link (sessionStorage) (~800 tok)
- `lib/features/order/providers/order_link_addon_repository_provider.dart`, `order_link_addon_sender.dart` — wiring (~400 tok)
- `lib/features/order/providers/order_link_addon_status.dart` — follows sent requests (~900 tok)
- `lib/features/order/presentation/order_link_add_page.dart` — /o/:linkId/add (~4200 tok)
- `lib/features/order/presentation/order_link_addon_status_card.dart` — status block (~1300 tok)
- `test/order_link_add_page_test.dart`, `order_link_addon_send_test.dart`, `order_link_addon_status_test.dart`, `support/order_link_addon_fixtures.dart` (FakeCounter)

## cafe_countryside_menu — order link (phase25-pre C, 2026-12-04)

- `lib/features/order/data/order_link_log_sources.dart` — OrderLink.* Bug Log source names (~120 tok)
- `lib/features/order/data/order_link_repository.dart` — one REST GET of orderLinks/{id}; fail-open App Check, 1 retry, LinkEnded/Offline/Unexpected, masked logs (~1900 tok)
- `lib/features/order/models/order_link_view.dart` — parsed link, money getters, id masking, formatPaise (~1600 tok)
- `lib/features/order/presentation/order_link_page.dart` — /o/:linkId page and route, EN+HI (~3600 tok)
- `lib/features/order/presentation/order_link_strings.dart` — Hindi/English texts (~650 tok)
- `lib/features/order/presentation/widgets/my_order_chip.dart` — menu 'My order' chip (~350 tok)
- `lib/features/order/providers/order_link_provider.dart` — page state: one read per open/Refresh, 3 s cooldown (~1100 tok)
- `lib/features/order/providers/recent_order_link.dart` — last opened link (localStorage, 6 h) (~700 tok)

## cafe_countryside_menu/


## cafe_countryside_menu/.dart_tool/


## cafe_countryside_menu/.dart_tool/build_resolvers/


## cafe_countryside_menu/.dart_tool/dartpad/


## cafe_countryside_menu/.dart_tool/flutter_build/


## cafe_countryside_menu/.dart_tool/flutter_build/48266a41c9bddb7a8b14de09535d7fae/


## cafe_countryside_menu/.firebase/


## cafe_countryside_menu/lib/

- `main.dart` — Class: CafeApp (~1629 tok)

## cafe_countryside_menu/lib/ (Phase 1b)


## cafe_countryside_menu/lib/core/activity/

- `activity_core.dart` — Phase 1b (plan/phase1b.md): pure, Flutter-free and Firebase-free pieces of the (~1614 tok)
- `activity_log.dart` — Class: ActivityLog (~762 tok)

## cafe_countryside_menu/lib/core/constants/


## cafe_countryside_menu/lib/core/errors/


## cafe_countryside_menu/lib/core/extensions/


## cafe_countryside_menu/lib/core/logging/


## cafe_countryside_menu/lib/core/services/

- `pos_app_check_service.dart` — Firebase App Check for the POS (billing_cafe) project's Firestore (~2820 tok)

## cafe_countryside_menu/lib/features/admin/


## cafe_countryside_menu/lib/features/admin/activity/

- `activity_page.dart` — Stateful widget: _Row (~3020 tok)

## cafe_countryside_menu/lib/features/admin/auth/

- `access_denied_page.dart` — / Why the guard shows this page (plan 1b section 2.3). (~1494 tok)

## cafe_countryside_menu/lib/features/admin/bug_logs/


## cafe_countryside_menu/lib/features/admin/dashboard/


## cafe_countryside_menu/lib/features/admin/items/


## cafe_countryside_menu/lib/features/admin/items/bulk_import/


## cafe_countryside_menu/lib/features/admin/items/widgets/


## cafe_countryside_menu/lib/features/admin/menu_check/


## cafe_countryside_menu/lib/features/admin/ops/


## cafe_countryside_menu/lib/features/admin/profile/


## cafe_countryside_menu/lib/features/admin/promotions/


## cafe_countryside_menu/lib/features/admin/recovery/

- `recovery_page.dart` — Flutter widget (~3044 tok)
- `recovery_preview_page.dart` — Stateful widget: _ChangesTab (~3125 tok)

## cafe_countryside_menu/lib/features/admin/sections/


## cafe_countryside_menu/lib/features/admin/sections/widgets/


## cafe_countryside_menu/lib/features/admin/settings/


## cafe_countryside_menu/lib/features/admin/team/

- `owner_tools_cards.dart` — Class: OwnerToolsCards (~762 tok)
- `team_page.dart` — Stateless widget: _RequestTile (~4081 tok)
- `team_providers.dart` — Phase 1b providers (plan/phase1b.md). Plain Riverpod providers (no code (~705 tok)

## cafe_countryside_menu/lib/features/menu/data/


## cafe_countryside_menu/lib/features/menu/models/


## cafe_countryside_menu/lib/features/menu/presentation/


## cafe_countryside_menu/lib/features/menu/presentation/popups/


## cafe_countryside_menu/lib/features/menu/presentation/widgets/


## cafe_countryside_menu/lib/features/order/


## cafe_countryside_menu/lib/features/order/data/

- `order_link_addon_repository.dart` — / phase25-pre D2 — everything "Add items" says to the counter project, over the (~1360 tok)
- `order_link_repository.dart` — / phase25-pre C — plain-http read of the counter project's (~1976 tok)
- `order_request_repository.dart` — phase_plan/phase11_5.md (billing_cafe repo) — plain-http REST client (~6395 tok)

## cafe_countryside_menu/lib/features/order/models/

- `order_link_view.dart` — / phase25-pre C — what the customer's order link page shows: one read of the (~1536 tok)

## cafe_countryside_menu/lib/features/order/presentation/

- `order_link_page.dart` — / phase25-pre C step 3 — `/o/<linkId>`: the customer's own view of one order. (~3458 tok)
- `order_link_strings.dart` — / phase25-pre C — every text of the customer's order link, in Hindi and (~663 tok)

## cafe_countryside_menu/lib/features/order/presentation/widgets/


## cafe_countryside_menu/lib/features/order/providers/

- `order_request_provider.dart` — Declares _useLocalEmulator (~834 tok)

## cafe_countryside_menu/lib/features/shared/models/

- `recovery_core.dart` — Phase 1b part R (plan/phase1b.md): menu recovery points. Pure logic, no (~1317 tok)
- `team_models.dart` — Phase 1b models (plan/phase1b.md). Defensive on every field: one malformed (~1563 tok)

## cafe_countryside_menu/lib/features/shared/permissions/


## cafe_countryside_menu/lib/features/shared/repositories/

- `activity_repository.dart` — Class: ActivityPage (~931 tok)
- `recovery_repository.dart` — / The draft exactly as it was published (what a Publish writes to (~1464 tok)
- `team_repository.dart` — / What happened to a role / active change. (~2003 tok)

## cafe_countryside_menu/lib/features/shared/services/


## cafe_countryside_menu/lib/features/shared/widgets/


## cafe_countryside_menu/phase_plan/


## cafe_countryside_menu/test/

- `app_check_fail_open_test.dart` — Spark-only rule (plan/phase1c.md N.5, owner decision 2026-11-17): a missing App (~1739 tok)
- `order_link_page_test.dart` — phase25-pre C steps 2, 3 and 7: every state of the customer's order link page (~4217 tok)
- `order_link_repository_test.dart` — phase25-pre C steps 1-2: reading a customer's order link over REST (~2295 tok)
- `order_request_create_retry_test.dart` — Safe retry + diagnostics for OrderRequestRepository.createRequest. (~2158 tok)
- `phase1b_core_test.dart` — Phase 1b (plan/phase1b.md): pure logic. Activity core, India time, models, (~5158 tok)
- `phase1b_hooks_test.dart` — Phase 1b: every instrumented admin action leaves ONE honest history row, only (~3050 tok)
- `phase1b_preview_test.dart` — Phase 1b part R: the recovery-point PREVIEW (what is in it, what would change). (~3016 tok)
- `phase1b_review_test.dart` — Phase 1b: bugs and edge cases found in the end-to-end review. (~738 tok)
- `phase1b_screens_test.dart` — Phase 1b screens against fake repositories (no Firebase): AdminGuard reasons (~10380 tok)
- `phase1b_selective_test.dart` — Phase 1b part R: restore only SOME of the changes of a recovery point. (~2378 tok)
- `skip_app_check_test.dart` — SKIP_APP_CHECK (local testing against dev only): no token, no header; a normal (~806 tok)

## cafe_countryside_menu/test/emulator/

- `order_create_emulator_check.dart` — REAL-RULES check of OrderRequestRepository.createRequest against the POS (~2911 tok)

## cafe_countryside_menu/test/support/

- `order_link_fixtures.dart` — Shared by the order link tests (phase25-pre C). (~763 tok)

## cafe_countryside_menu/tool/

- `seed_local_team.mjs` — Seeds the LOCAL emulators (Auth + Firestore) with everything needed to try (~3786 tok)

## cafe_countryside_menu/tool/emulator_tests/

- `order_create_emulator_test.dart` — REAL-RULES check of OrderRequestRepository.createRequest against the POS (~2866 tok)

## cafe_countryside_menu/tool/rules_tests/

- `clientlogs_rules_test.mjs` — create-only (precondition exists:false), createdAt = request time. (~3979 tok)
- `team_rules_test.mjs` — One write: create (precondition exists:false) with REQUEST_TIME fields. (~5940 tok)

## cafe_countryside_menu/web/


## client-logs/

- `prod-report-20261030-1830.md` — Bug logs — PROD, everything stored (23–30 Oct 2026, fetched 18:24 IST) (~897 tok)
- `prod-report-20261102-2230.md` — Bug logs — PROD, last 3 days (fetched 2 Nov 2026 22:15 IST) (~843 tok)
- `prod-report-20261116-1630.md` — Bug logs — PROD, last 4 days (12 → 16 Nov; fetched 16 Nov 2026 16:25 IST) (~1429 tok)

## plan/

- `dev_link_local.md` — Local menu app <-> real DEV billing (why-not-cafe-dev) (~908 tok)
- `owner_guide_1b.md` — Owner guide — Phase 1b: Team & access, Activity history, Menu recovery (~1283 tok)
- `phase1b.md` — Phase 1b — Team & access (Google login requests, link by role) + Activity history (~7660 tok)
- `phase1c.md` — Phase 1c — Review of Phase 1b, fixes, and ideas to earn more (owner, staff, customer) (~17162 tok)
- `phase2.md` — Phase 2 — Item customisation (options, add-ons, variants) and a better ordering flow (~4239 tok)
- `phase2.md` — Phase 2 plan: item options/add-ons/variants, POS contract, rollout order, other improvements (~3900 tok)

## plan/ (1c)

- `phase1c.md` — Phase 1c: review of 1b (count-scan cost, recovery list size, activity rules gap), sold-out auto-reset, revenue ideas (~3500 tok)

## scripts/

- `build-prod.ps1` (~630 tok)

## scripts/lib/


## scripts/test/

