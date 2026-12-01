# Phase 1c — Review of Phase 1b, fixes, and ideas to earn more (owner, staff, customer)

Status: **PLANNING ONLY. No code was changed for this document.** Written 2026-11-16. **READ SECTIONS N AND O FIRST (O = answers of 2026-11-17: commits made, order safeguard built and checked in a browser): Phase 1b is already LIVE in production (deployed 2026-11-16 16:40 India), the owner chose to STAY ON THE FREE SPARK PLAN, and this file has audited that no application code was changed by this review.** **Latest: section M (gaps filled: tests run, real-browser check done, POS read, reCAPTCHA and hosting rules confirmed from Google documentation, new risks).** Updated 2026-11-16 (evening): owner decisions recorded in section **J**, earn-more ideas **PARKED** (section H), second review in section **I**, deep review of Firebase reads/writes and web speed in section **K**, checks done by screenshot and read-only CLI + safety matrix + gap register in section **L** (start there for the final plan). (Only change made outside this file: two ignore lines in `.gitignore`.)

**Read first:** section J (what was decided and in which order), then section I (what the second review found: it corrects a few statements made earlier in this file).

Method: `plan/phase1b.md` was re-read against the code that was built (`firestore.rules`, `team_repository.dart`, `activity_repository.dart`, `activity_log.dart`, `activity_core.dart`, `recovery_repository.dart`, `recovery_core.dart`, `admin_guard.dart`, `activity_page.dart`) and the customer ordering path (`item_card.dart`, `item_model.dart`, `cart_provider.dart`, `while_you_wait_card.dart`, `menu_page.dart`). `plan/phase2.md` was read so nothing here repeats it. Items below say **where I saw it**. Anything I could not prove by reading is marked *to verify*.

How to read it: **A** = problems and gaps in Phase 1b (do these before deploying 1b). **B** = other code and bug-risk findings. **C** = ideas to raise orders and order value, split by who benefits. **D** = suggested order of work. **E** = decisions I need from the owner.

---

## A. Phase 1b review: what to fix before it is deployed

### A1 — The Activity page reads up to 2,000 documents every time it opens (cost surprise) — FIX
- **Seen:** `activity_page.dart:58` calls `countDeletable()` inside `_load()`. `activity_repository.dart:64` implements it by **walking and reading every old row** (pages of 500, cap 2,000). The plan (§2.6) promised a cheap `count()` aggregation; §8 "deviations" does not mention the change.
- **Example:** 3 weeks of history, ~150 rows/day, about 2,000 rows are older than 7 days. Each owner visit costs ~2,100 reads. Ten visits a day = 21,000 reads. The free plan is 50,000 reads/day **shared with every customer opening the menu** (the menu is only 1 read per visit, so the owner screen could use a big share).
- **Fix:** (1) use `query.count().get()` (one billed read per 1,000 index entries) for the number shown; (2) do not count on page open at all: show "Check how many can be deleted" or compute only when the owner presses Delete; (3) keep the full scan only inside the delete action. The access rows (90 days) make an exact count slightly more complex: count `at <= now-7d` and show "up to N" is honest enough.
- **Test:** a fake repository that counts how many documents were read; the page must read ≤ 100 + 1 aggregate on open.

### A2 — "Delete older" for recovery points cannot see everything, and the list page downloads every full menu — FIX
- **Seen:** `recovery_repository.dart:60` `fetchPoints(limit: 400)` reads **whole documents** (each holds the entire menu, tens of KB). The recovery page and `deleteOlder()` both use it.
- **Example 1 (cost):** 10 publishes a day for 5 weeks = 350 points. Opening Menu recovery downloads 350 full menus (~10–20 MB, 350 reads) just to draw a list of dates.
- **Example 2 (logic):** after 45 days at 10 publishes/day there are 450 points. `deleteOlder()` sees only the newest 400, so the oldest 50 are never selected until the owner presses the button a second time. The screen does not say so.
- **Fix:** write a tiny **index document** with each point (`menuRecoveryIndex/{id}`: `at`, `publishedByName`, `itemCount`, `day`), or put the heavy `items`/`sections` in a second document `menuRecovery/{id}/data/body` read only on Restore. List and delete use the small docs. Also delete with a query (`at < cutoff of the 5th kept day`), not by reading everything.
- **Cheaper stop-gap:** keep the design, but `limit: 60` for the list (it only shows 5 days anyway) and a separate `limit(500)` keys-only style delete after fetching the 5th change day's date first.

### A3 — Any admin (even Staff) can write history rows with any area or the 90-day retention — FIX (rules, small)
- **Seen:** `firestore.rules` `adminActivity` create: `area` is only "string ≤ 30", `retainDays in [7, 90]` is not tied to the area, `summary`/`actorName` are free text.
- **Example:** a staff member with browser developer tools writes 300 rows with `area: 'access'`, `retainDays: 90`. They sit in the owner's history for 90 days and the "Delete older" button refuses them (rules judge the retention). They can also write `actorName: 'Anita'` with a believable summary ("Anita turned off Rahul").
- **Fix (rules only, no app change):** `area in ['session','items','sections','menu','promotions','settings','access','logs']`; `retainDays == 90` only when `area == 'access'` **and** the actor's role is `owner`; otherwise `retainDays == 7`. *(Second review, 2026-11-16: the History screen already shows the live Team name for the uid, `activity_page.dart:154,180,291`, so a copied name is not displayed as the other person. What stays open is the junk rows / 90-day retention and the free-text `summary`, which can still say "turned off Rahul" under the staff member's own real name.)*
- **Test:** add refusals to `team_rules_test.mjs` (staff + area `access` refused; staff + retain 90 refused; unknown area refused), then mutation-check.

### A4 — The rules file points to a test that does not exist — FIX (comment)
- **Seen:** `firestore.rules` says `test/phase1b_rules_sync_test.dart parses this file and compares`. The comparison of `kRecoveryDeleterEmail` lives in `phase1b_core_test.dart` instead; no file with that name exists.
- **Fix:** correct the comment (or add the small sync test with that name). A rules-comment that sends the next person to a missing file wastes their time during an urgent change.

### A5 — Still unproven: the real-SDK paths (do the browser check before deploy) — DO
- **Seen:** `phase1b.md §8` "Not done": the emulator browser run. The SDK-specific writes (`FieldValue.increment`, batch/transaction with `serverTimestamp`, `existsAfter` inside the Link batch, `count()`) were verified only through REST equivalents.
- **Why it matters:** the **Link** button and the **access request** are the only two writes whose rules depend on `existsAfter()` and "stranger cannot read own request". If the real SDK sends the batch in a different order or shape, Link would fail for the owner exactly when a real person is waiting.
- **Fix:** run the recipe in `.wolf/cerebrum.md` (2026-10-21/22) once: second Google account → request → owner Link as Staff → Staff signs in → owner turns off → Staff screen flips → Activity shows each step → Recovery: publish, restore, delete as the named account and as another owner (must be refused).
- Record the result in `phase1b.md §8` and delete the "Not done" line.

### A6 — Small honesty fixes in the 1b documents
| What | Where | Fix |
|---|---|---|
| Plan §2.6 shows the device as "Chrome · Windows"; built code writes "Chrome / Windows" | `activity_core.dart:72` | Update the plan sentence (no code change). |
| Plan §2.1 says `retainDays` is "7 for everything in v1"; D1 later made access events 90 | §2.1 vs §5 D1 | Update §2.1 to say 7, or 90 for `area: access`. |
| Plan header says "plan v3" but §2.2's rules text still shows the first draft (e.g. `affectedKeys().hasOnly([... 'updatedBy'])` without the `updatedBy == uid` check that was built) | `phase1b.md §2.2` vs `firestore.rules:176-181` | Replace §2.2's blocks with "see `firestore.rules`" so there is one source of truth (a rules copy inside a plan drifts). |
| `day` field on a recovery point is written from the **device** clock (`istDay(now ?? DateTime.now())`), while the plan says the day is the **server** time | `recovery_repository.dart:46` | The page groups by `at` (server), so `day` is never used. Either drop `day` from the rule and the write, or derive it from `at`. A field nobody reads but that can contradict `at` will confuse a later reader. |
| Recovery point is copied from `menu/lastPublishedDraft` **after** the Publish (1 extra read) | `recovery_repository.dart:38-44` | If two people publish within seconds, point B may contain publish A's data. Accept for now (rare, both are Publish results) but note it; the clean fix is to save the point inside the publish transaction (doubles the transaction payload; only if it ever matters). |

---

## B. Other code and bug-risk findings

### B1 — Sold-out stays off until someone turns it back on
- **Seen:** no code resets availability (`grep soldOutUntil|backAt|autoReset` found nothing). Sold-out is a live switch that writes `menu/current` and the draft.
- **Example:** the café runs out of paneer at 9 pm, staff switch it off, nobody switches it on next morning. Customers see "Unavailable" until the first admin opens the app, and that is **lost sales with no error anywhere**.
- **Suggestion:** an optional **"Back in stock at …"** on the sold-out switch: store `availableAgainAt` (IST time of day or "tomorrow opening"). The customer app treats the item as available once that time has passed (client-side check, same style as `availableFrom/Till` in `item_model.dart:121`), so no server job is needed **on this app's side**. *(Second review: this is not the whole story. The POS reads the same `menu/current`, so it must also honour `availableAgainAt`, or the customer orders an item at 10 am that the counter still sees as sold out. See I-2.)* The Activity row can say "Sold out until 10 am". Also add one line on the admin Dashboard: "3 items are sold out right now" with a one-tap list.
- **Cost:** one field on the item, in the `publishMenu()` hand-written map (cerebrum checklist), plus a live-switch variant.

### B2 — Staff can change any price today (G3 in 1b, still the biggest trust gap)
- **Seen:** `firestore.rules` `menu/{docId}: allow write: if isAdmin()` (staff included), because the sold-out switch must write `menu/current`.
- **Honest position:** the history shows *what* happened if the person used the app, but a staff member with developer tools can change prices and write no log. 1b says so plainly; the owner guide does too.
- **Suggestion (medium term, needs a design pass):** move the sold-out flags out of `menu/current` into their own small document (`menuLive/availability`: `{unavailableIds:[...]}`) that the customer app merges on top of the menu. Then `menu/*` writes can become owner/manager only, and staff can still switch sold-out. Cost: one more read per menu load (1 tiny doc), publish map and POS read path to check (the POS also reads `menu/current`). **Not for now**; list it so the decision is conscious.

### B3 — Search finds almost nothing when a customer misspells
- **Seen:** `item_model.dart:161` is a plain substring match. Already designed in `phase2.md §10.4`; I only confirm it is still true and is a conversion loss: a customer who types "panir" sees nothing and leaves.
- **Suggestion:** do the **small** version early (normalise + word-by-word match + 2–3 built-in aliases such as chai/tea), without waiting for the whole of Phase 2.

### B4 — The item description is cut to one line
- **Seen:** `item_card.dart:164-165` `maxLines: 1` on the description.
- **Example:** "Crispy bun, house patty, cheese, chipotle mayo" shows as "Crispy bun, house patty, che…". The words that sell the dish are the ones hidden.
- **Suggestion:** two lines (`maxLines: 2`) for items without a photo (there is room), one line for items with a photo. Tiny change, low risk, check in a real browser (widget tests use the Ahem font, cerebrum 2026-10-23).

### B5 — Customer's cart is keyed by item only (already in Phase 2, repeated because it blocks upsell)
- **Seen:** `cart_provider.dart:83` `addItem` finds the line by `menuItemId`. Good for today; the moment options exist this must change (`phase2.md §3.4`).

### B6 — Two admin quality-of-life gaps worth a ticket
- **"Who is signed in right now" is unknowable.** Fine for v1.
- **Owner cannot see Bug logs and History side by side.** Low value; skip.

---

## C. Ideas to earn more (grouped by who benefits)

*Not repeated from `phase2.md`: options and add-ons, cart suggestions row, dietary tags, typo search, cancel-before-claim, combos, order-again, table QR, live status, photos. Those stay there. Below are the new ideas and where they fit.*

### C1 — Customer: make the higher-paying items easier to want

1. **Photos on the top 10 first, not all 100.** From the prod check recorded in cerebrum: 100 of 100 items had no image. A photo-less list looks like a price list. Take photos of the 10 items you most want to sell (high margin, popular), upload via the existing Cloudinary path, and add "Photos on your top items: 3 of 10" to Menu check. **Effort: owner task + 1 counter.** This is the single biggest conversion lever and needs no code risk.
2. **"Chef's pick" and "Most loved" that reflect real sales.** Today `isBestseller` is a hand-set flag. Better: the POS already knows what sells. Have the POS publish a small `topSellers` list (last 14 days, 6–8 item ids, once a day, the same way it publishes `public/cafeStatus`) and the menu shows a "Most ordered this week" strip at the top. Real social proof ("what people actually order") beats a flag the owner forgets to update. *Needs POS.* Fallback with no POS work: the owner picks the flag monthly and the plan reminds them.
3. **Put the high-margin item first inside each section.** The section order is the owner's, and the first 2–3 rows get most taps. Add to the Items screen a **margin column** (see C2) and a one-tap "move to top". Zero customer-app change.
4. **Anchor with a premium choice.** When variants exist (Phase 2.4) preselect the **Regular** and show **Large** next to it with the per-rupee difference ("+₹30 for 50% more"). People take the bigger one far more often when the gap is visible. Pure design rule for the sheet.
5. **Meal-time "Now serving" chip.** Items already have `availableFrom/Till`. Show an automatic first chip "Now: Breakfast / Lunch / Evening snacks" built from those windows, so a customer at 5 pm lands on snacks and not a 100-item scroll. Items outside their window already show "Available 8 am–11 am" (`item_card.dart:409`), so this reuses the same function.
6. **Free-item and threshold nudges, without changing prices.** In the existing sticky cart bar (`menu_page.dart:670`, "N items · ₹X"): "Add ₹60 more and add a dessert" with the dessert shown, never a discount. The POS recalculates prices anyway, so this changes behaviour without touching billing. (An actual **discount** at a threshold needs the POS to honour it: out of scope here.)
7. **Remember the customer.** `saved_customer.dart` and `last_order_provider.dart` exist. Add "Your usual: Masala Chai + Veg Sandwich ₹140" as the first row for a returning customer (same device only; no login). This is the cheapest "order more often" feature, because a regular decides in one tap.
8. **Fewer taps to order:** after ADD the customer sees a small snackbar (`item_card.dart:45-53`); the cart bar is the real call to action. Make the bar's button say "Place order · ₹X" instead of a generic "View cart" when the cart is not empty and self-ordering is on. *To verify the exact label in `menu_page.dart` before changing.*

### C2 — Owner: see what is worth selling, and keep the menu honest

1. **Cost price and margin per item (owner only, never published).** New admin-only item field `costPaise`; **leave it out of the `publishMenu()` map** (cerebrum: fields reach customers only through that hand-written list, so omitting it keeps it private). Items screen shows margin %, sorts by it, and Menu check flags "bestseller with margin under X%". **Check first whether the POS already stores cost prices** (`D:\dev\billing-cafe`); if it does, read from there instead of asking the owner to type them twice.
2. **"Happy hour" / scheduled price or availability.** The owner wants a drink at ₹X between 4–6 pm. Items already have time windows for *availability*; a second small window for *price* (e.g. `happyPrice`, `happyFrom`, `happyTill`) is computed client-side the same way. **The POS must apply it too, or the bill disagrees with the menu**: do not build before the POS side is agreed (same rule as options).
3. **Dashboard "Today" strip:** items sold out right now (B1), unpublished changes (exists), requests waiting (1b), and the **last 5 history rows** for the owner. Cheap: all data is already loaded elsewhere.
4. **A "Menu health" score.** Menu check exists; add three owner-friendly counts that drive sales: items without photo, items without description (70 of 100 in the prod check), bestsellers with no photo. Show as progress ("12 of 100 have photos").
5. **Weekly owner summary by e-mail link.** No server on the free plan, so a **"Copy this week's summary"** button that builds a text (from the activity log: who published, what price changes) and the POS's own sales data is not possible from here alone. Park until the POS exposes a daily-totals document.

### C3 — Staff and cashier

1. **Sold-out undo:** the sold-out switch is a live write; add a 10-second "Undo" (same pattern as the draft Undo) so a mis-tap at the counter does not stay.
2. **"I'm closing" checklist** (owner-defined): switch off perishable items, review sold-out list, publish pending changes. A single screen reached from the Dashboard; each tick is an Activity row ("closing checklist done"). Useful and also a good use of the history log.
3. **Role clarity on screen:** show the person's role chip in the admin header so a manager who cannot see Settings knows it is by design, not a fault.

### C4 — Trust and operations (affect revenue indirectly)
- **Hindi/English toggle** for customers (decision already open in Phase 2, Part 9). A café with regulars who read Hindi loses orders to hesitation.
- **A visible "Closed, reopens 8 am" strip** exists in notes; make sure it also **disables ADD** with the reopen time, not just a strip (*to verify*: `cafe_status_provider.dart`).
- **Measure before and after.** There is no analytics store, and an anonymous analytics write would be a second open write surface like Bug Logs (cerebrum 2026-10-21). The safe baseline is the **POS**: write down *average bill*, *items per order* and *share of orders with a drink* for 2 weeks **now**, then compare after each release. Without this baseline nobody can say whether C1 worked.

---

## D. Suggested order of work

| Step | What | Why this order | Needs POS? |
|---|---|---|---|
| **1c-0** | Run the real-SDK browser check of 1b (A5). Record result. | Nothing else matters if Link or request fails in the real SDK. | No |
| **1c-1** | A1 (Activity count), A3 (rules area/retention), A4/A6 (docs and comments) | Small, all inside 1b; the rules change is deployed with the same `--only firestore:rules` | No |
| **1c-2** | A2 (recovery index + cheap list/delete) | Becomes a cost problem only after weeks; fix before the first month of real data | No |
| **→ Deploy 1b** (rules first, then hosting, with the owner's yes) | | | |
| **1c-3** | B1 first part only (Dashboard "N sold out now" + turn all back on; the timed "back in stock at" waits for the POS, see I-2 and J), B4 (two-line description), C3-1 (sold-out undo), C2-3 (Dashboard today strip) | Fast wins the owner feels on day 1 | No |
| **1c-4** | Owner tasks: photos for top 10 (C1-1), write down the POS baseline (C4) | No code; start in parallel now | No |
| **1c-5** | C1-5 (Now serving chip), C1-7 (your usual), C1-6 (threshold nudge) | Raise order value with no billing change | No |
| **1c-6** | C2-1 (cost/margin, owner only) + C1-3 (move to top) | Lets the owner push what pays | Check POS first |
| **Phase 2** | Options/add-ons, suggestions row, typo search, order-again, tags (as already planned) | POS must lead (see `phase2.md` rollout order) | Yes |
| **Later** | B2 (split sold-out out of `menu/current`), C1-2 (POS top sellers), C2-2 (happy hour) | Each needs a POS agreement | Yes |

---

## E. Decisions needed from the owner

1. **A1/A2:** OK to change the Activity screen so it **does not count on open** (shows "Check how many can be deleted")? Recommended: yes.
2. **A3:** OK that only an **owner** may write 90-day access rows (staff/manager rows are always 7 days)? Recommended: yes.
3. **B1:** For "Back in stock at": exact time (e.g. 10:00) or just "tomorrow's opening"? Recommended: choose a time, default **tomorrow's opening time** from the café hours.
4. **C2-1:** Should the owner type cost prices in the menu app, or should we read them from the POS if it has them? (I did not check the POS in this review.)
5. **C1-2 / C2-2 / B2:** All three need the POS to publish or honour something. Do you want those queued behind Phase 2.1 (POS understands options), or before?
6. **Baseline:** Can you note the POS numbers for 2 weeks (average bill, items per order, drink attach rate) so that later releases can be judged?

---

## F. What I did not do (so nobody assumes it)

- Did not run the app, the tests, the emulator, or any deploy for this review. Findings A1–A6 and B1–B5 come from reading the code and rules; each includes the file and line so it can be confirmed in a minute.
- Did not read the POS repo (`D:\dev\billing-cafe`) in this pass; every "needs POS" and "check the POS" line is a question, not a finding.
- Did not review `checkout_page.dart` or `order_status_page.dart` line by line; C1-8 and the closed-strip note in C4 are marked *to verify*.
- Did not change any file except this document.

---

## G. The findings in plain words (example + suggestion)

Free-plan numbers used below: Firestore gives **50,000 reads and 20,000 writes per day**, shared by the owner screens and every customer who opens the menu.

### G1 — The Activity page is expensive to open (A1)
- **In plain words:** to show "132 old entries can be deleted", the app downloads every old entry just to count them, like counting books by carrying each one off the shelf.
- **Example:** 2,000 old entries. You open the page 10 times in a day: 2,000 x 10 = 20,000 reads, **40% of the day's free reads**, spent on a number. Customers share the same allowance.
- **Suggestion:** use the database's own counter (about 2 reads for 2,000 entries), or only count when you press Delete. Keep the slow full walk inside the Delete action only.

### G2 — Menu recovery downloads too much, and Delete can miss old points (A2)
- **In plain words:** each recovery point is a full copy of the menu. The list screen only needs "date, who, how many items" but downloads the whole menu of every point. Separately, "Delete older" only looks at the newest 400 points.
- **Example (cost):** 10 publishes a day for 5 weeks = 350 points of about 50 KB each. Opening the page downloads about 17 MB and uses 350 reads, to draw 5 dates.
- **Example (miss):** after 45 days there are 450 points. Delete older sees 400, so the oldest 50 stay until you press it a second time, and the screen does not say so.
- **Suggestion:** save a tiny "label" document next to each point (date, who, item count) and list from those. Read the full menu only when you press Restore. Delete by date range instead of reading everything first.

### G3 — Staff can write misleading history rows (A3)
- **In plain words:** the rules only check that a history row is well-formed, not that its area and "keep for 90 days" flag make sense for that person.
- **Example:** a staff member with browser developer tools writes 300 rows labelled "Team & access", kept 90 days. They fill your history and the Delete button cannot remove them for 90 days. They could also write a row with another person's name on it.
- **Suggestion:** a small rules change (no app change): only known area names are allowed, and "90 days" is allowed only for an owner writing an access event. The History screen also shows the person's current name from the Team list, so a copied name stands out.

### G4 — The real-browser check was never done (A5)
- **In plain words:** the tests proved the rules with the same messages the app sends, but the real Firebase library was never run on the emulator. It is the last proof step, not a known bug.
- **Example:** a new person signs in and gets "access requested", but the request never reaches you because the real library sends it in a slightly different shape. You would only find out when a real person is waiting.
- **Suggestion:** one 20-minute run on the emulator before deploy: second Google account makes a request, you link them as Staff, they sign in, you turn them off, you check the history. Record the result in `phase1b.md`.

### G5 — Documents that do not match the code (A4, A6)
- **In plain words:** a comment in the rules file points to a test file that does not exist, and the plan says a few things slightly differently from what was built (device label, which rows are kept 90 days).
- **Example:** in an urgent rules change at night, someone follows the comment, finds no such file, and loses time or skips the check.
- **Suggestion:** fix the comment, and make the plan say "see `firestore.rules`" instead of keeping its own copy of the rules that drifts.

### G6 — Sold-out never resets (B1)
- **In plain words:** "sold out" is a switch. Nothing turns it back on by itself.
- **Example:** paneer runs out at 9 pm and staff switch it off. Next morning nobody switches it on, so customers see "Unavailable" all morning. You lose sales and no error appears anywhere.
- **Suggestion:** when switching an item off, optionally pick "back in stock at...". Default: tomorrow's opening time. The customer app checks the time itself, so no server job is needed. Add a Dashboard line: "3 items are sold out right now".

### G7 — Item description is cut to one line (B4)
- **In plain words:** the part that makes someone want the dish is hidden behind "...".
- **Example:** "Crispy bun, house patty, cheese, chipotle mayo" shows as "Crispy bun, house patty, che...".
- **Suggestion:** allow two lines for items without a photo (there is room). Check in a real browser, because the test font cannot show overflow.

### G8 — Staff can change prices with browser tools (B2)
- **In plain words:** the sold-out switch has to write to the same menu document as prices, so the rules cannot stop Staff from writing prices too. The app does not offer it, and the history records normal app use, but a person using developer tools bypasses both.
- **Example:** a staff member changes Masala Chai from 40 to 4 with developer tools. No history row is written, because the log is written by the app, not by the database.
- **Suggestion (later):** move the sold-out flags into their own small document that the customer app lays over the menu. Then menu and price writes can be owner/manager only while Staff keep the sold-out switch. This needs a design check, because the POS reads the same menu. Until then, treat the history as an honest-mistakes trail and tell the team it exists.

---

## H. Ideas to earn more: PARKED (come back after the fixes in section J)

**Status: PARKED by the owner on 2026-11-16.** Do the nine fixes in section J first, then return to this list and ask for a yes/no per idea. Nothing here is decided or scheduled. Notes from the second review that apply when this list is reopened are in section I (I-5: "View Cart" label, closed-café behaviour, and the item-field checklist for the cost/margin idea).

**Customers**
1. **Photos for the top 10 items first.** A menu with no photos reads like a price list. Photograph the 10 items you most want to sell, not all 100.
2. **"Most ordered this week" strip.** Fed by real POS sales (the POS would publish a small list once a day). Real proof beats a hand-set bestseller flag. *Needs POS.*
3. **"Now serving" chip.** An automatic first chip for the current meal time (breakfast, lunch, evening snacks), built from the item time windows that already exist, so a 5 pm customer lands on snacks.
4. **"Your usual" for returning customers.** A first row such as "Masala Chai + Veg Sandwich, 140" on the same device, no login needed.
5. **Cart nudge.** "Add 60 more and add a dessert", showing the dessert. It changes behaviour, not prices, so billing is untouched.

**Owner**
6. **Private cost and margin field.** See which items pay best and move them to the top of their section. Never shown to customers. Check first whether the POS already holds cost prices, so you do not type them twice.
7. **Happy-hour prices.** A price valid only in a time window. The POS must apply it too or the bill will not match the menu. *Needs POS.*
8. **"Today" strip on the Dashboard.** Items sold out now, changes waiting to publish, access requests, the last few history rows.
9. **Menu-health counts.** "12 of 100 items have photos", "70 have no description". A progress number is easier to act on than a general wish.

**Staff**
10. **10-second Undo on the sold-out switch** for a mis-tap at the counter, and **a closing checklist** (switch off perishables, check the sold-out list, publish pending changes). Each tick shows in the history.

**Measuring (do first, costs nothing)**
11. **Write down POS numbers for 2 weeks before changing anything:** average bill, items per order, share of orders that include a drink. After each release compare to that baseline. Without it nobody can tell whether any idea above worked.

---

## I. Second review (2026-11-16, evening): code re-read, then this document re-read against it

**Why a second pass:** between my first review and now the code changed. At 15:33 the Recovery feature gained a **Preview** page and **restore of selected changes only** (`recovery_preview_page.dart`, `applySelectedChanges` in `recovery_core.dart`, `restoreToDraft(..., only:)`), plus new tests (`phase1b_preview_test.dart`, `phase1b_selective_test.dart`, `phase1b_review_test.dart`). Orders gained a local-testing switch (`SKIP_APP_CHECK`) and there is a new `plan/dev_link_local.md`. `phase1b.md` was updated at 15:49. This file was written at 15:19, so it knows none of that. Still true after re-reading: `activity_page.dart`, `activity_repository.dart`, `firestore.rules` and `admin_guard.dart` are unchanged (last edited 11:55–12:39), so A1, A2, A3, A4, B1, B4 stand as written.

### Corrections to earlier statements in this file
| Earlier statement | What the second review found |
|---|---|
| A3: "check the live-name display was built" | **It was built** (`activity_page.dart:154,180,291`). A copied display name is not shown as another person. A3 stays open for junk rows / 90-day retention and free-text summaries only. |
| A5: real-SDK check "never done" | Still not recorded as done in `phase1b.md §8`, **but the local set-up now exists** (`tool/seed_local_team.mjs`, `plan/dev_link_local.md`). The check is now cheap: do it with that set-up and write the result into §8. |
| B1: "no server job is needed" | True for this app, **not** for the counter (I-2). |
| C1-8 and C4 "to verify" | Verified: the cart bar says **"View Cart"** (`menu_page.dart:~687`), and **ADD is not disabled when the café is closed** (item cards never read `cafeOpenProvider`; only a strip says "You can browse but can't order", `menu_page.dart:236`). See I-5. |
| Cost examples in A2 | The real cost is **higher**: pressing "Delete older" fetches up to 400 full menus in `deleteOlder()` and then the page reloads them again with `_load()` (`recovery_page.dart:191`): about **800 full-document reads per press**. |

### New findings

**I-1 — A file with 7,313 customers' orders (names and phone numbers) sits unprotected in the repository folder. HIGH, 1 minute.**
- **Seen:** `Why Not Cafe — Daily Backup - Orders.csv` in the project root, untracked, header includes `customerName`, `customerPhone`. `git check-ignore` reports it is **not** ignored.
- **Example:** someone runs `git add .` before a commit and the customers' phone numbers go into history (and to the remote on push). History is very hard to clean afterwards.
- **Suggestion:** move it out of the repository (for example to a private "backups" folder outside the project) or add `*.csv` and `screencapture-*.png` to `.gitignore`. Do not commit it. I did not move or open it beyond reading the header line.

**I-2 — "Back in stock at…" (B1) needs the POS to agree, or it creates a new mismatch. MEDIUM.**
- **Why:** the customer app would show the item as available at 10 am, but the POS reads the same `menu/current` where `available` is still `false`. The POS re-checks every order line against its own copy at the counter (cerebrum 2026-10-19), so the cashier sees an "unavailable" line for something the customer was allowed to order.
- **Suggestion:** first check how the POS treats `availableFrom/availableTill` today (if it already honours time windows, `availableAgainAt` can be added the same way there). Until the POS honours it, keep B1 limited to the **Dashboard "N items are sold out right now"** line and a one-tap "Turn all back on" for the opening routine. That alone fixes the "forgot overnight" case with no mismatch.
- **Also (restore coupling):** `restoreDraftFrom` keeps the CURRENT `available` when restoring (`recovery_core.dart:~83`). A new `availableAgainAt` must be kept the same way, or restoring an old point revives an old "back at" time.

**I-3 — The Preview only lists fields that someone typed into a hand-written list. MEDIUM when new item fields arrive.**
- **Seen:** `describeRestore` uses `_fieldLabels` (`recovery_core.dart:~150`). A field not in that list is **not shown in the Preview and cannot be restored selectively** (a full restore still copies it). The quick-restore dialog uses a different test (`_sig`, every field) so the two screens can disagree: the dialog says "3 items edited", the Preview shows nothing for them.
- **Example:** the owner adds a cost field, `aliases` or option groups (Phase 1c / Phase 2). Restoring an old point changes them, and the Preview says "no changes".
- **Suggestion:** (1) make the Preview compare **all fields except** the known-noisy ones (`updatedAt`, `createdAt`, price, sold-out), labelling unknown fields by their key; (2) add "Preview/restore labels" to the existing item-field checklist in `.wolf/cerebrum.md` (today: model, form, publish map, optional customer model; this makes it five). Test: a table test that every key of `DraftItemModel.toJson()` is either labelled or deliberately excluded, so a new field fails the test instead of staying silent.

**I-4 — Small, low risk, worth a browser look.**
- Selective restore adds a brought-back item with the **point's** `sortOrder`, so it can tie with a current item and sit in a surprising place (`applySelectedChanges`). The tests cover logic, not the visible order: check in the browser.
- Access, restore and recovery-delete rows are written with `build: ''` (`team_repository.dart:56`, `recovery_repository.dart:87,134`), unlike ordinary rows which carry the build id. A row from a bad deploy cannot be tied to a build. Pass the same build id.
- The Dashboard "waiting" badge already uses the cheap `count()` aggregation (`team_providers.dart:31`): the Activity page should do the same (A1), which makes A1 a consistency fix as well as a cost fix.

**I-5 — Customer screens (apply when section H is reopened).**
- **Closed café:** a customer can fill a cart and only learns at checkout. Suggestion: when `cafeOpenProvider` is `false`, show ADD as disabled with "Closed" and change the cart bar to "Closed, reopens …". Small and safe because the app already treats "unknown" as open.
- **Cart bar:** says "View Cart" and shows **₹140.00** (`toStringAsFixed(2)`) while cards show **₹140**. Use the same rupee formatter and a label like "Place order · ₹140".

**I-6 — Housekeeping.**
- **The working tree mixes three jobs:** Phase 1b, the order-flow local-testing switch (`order_request_repository.dart`, `order_request_provider.dart`, `skip_app_check_test.dart`) and the dev-link docs. Commit them separately, or a revert of one drags the others.
- **`SKIP_APP_CHECK` is safe as written:** it only works together with `USE_DEV_POS`, and `scripts/build-prod.ps1` passes only `BUILD_ID`. Keep it so: a one-line check in the build script that fails if either define appears in a prod build costs nothing.
- **`phase1b.md §8` and `CHANGELOG.md` are now stale:** they say 757 tests and do not list Preview / selective restore in §8's results. Refresh both when the fixes in J are done, and re-run the whole suite, because I did **not** run it.

### Optimisation summary (reads per visit, after the fixes in J)
| Screen | Today | After the fixes |
|---|---|---|
| Activity page open | 100 history rows + up to 2,000 scanned = about 2,100 reads | about 100 reads + 1 aggregate (or 0 aggregate if counted on demand) |
| Recovery page open | up to 400 full menus | about 5–60 small label documents |
| Recovery "Delete older" press | about 800 full-menu reads | a range query on labels, deleting only what is selected |
| Dashboard | 1 aggregate (already cheap) | unchanged |
| Admin session | 1 live listener on the person's own admin doc | unchanged |

### Open gaps that remain after both reviews
1. A5 (real-SDK check) not recorded as done.
2. B2 (staff can edit prices through browser tools) stays a conscious, documented risk until the sold-out flags move to their own document.
3. I-2 needs a look at the POS before any "back in stock at…" time is built.
4. The POS repository has still not been read for this phase (everything marked "needs POS" is a question).
5. No test run was done for this review; the numbers "757 tests" and "146 rules checks" are from `phase1b.md`.

---

## J. Owner decisions (2026-11-16): the nine fixes go ahead as suggested; earn-more ideas are parked

**Decision:** go ahead with all nine items **as suggested**, in the order below. **Status of every row: DECIDED, NOT BUILT.** No code was changed. The earn-more ideas (section H) wait until these are done.

| # | Item | What was agreed | Where | Notes from the second review |
|---|---|---|---|---|
| 1 | Activity page uses too many reads | Use `count()`, and count on demand or on open only as the aggregate; keep the full scan inside Delete only | A1 | Consistent with the Dashboard badge (I-4). |
| 2 | Recovery list downloads whole menus; Delete misses old points | Small label document per point; list and delete use labels; range-delete | A2 | Also removes the double fetch (about 800 reads per press). Preview/selective restore keeps reading the full point only when opened. |
| 3 | Staff can write junk or 90-day history rows | Rules-only: known areas; 90 days only for an owner's access event | A3 | Name display is already safe (I corrections). Add rules refusals and mutation checks to `team_rules_test.mjs`. |
| 4 | Real-browser check | One run with the local emulator set-up, result written into `phase1b.md §8` | A5 | `tool/seed_local_team.mjs` and `plan/dev_link_local.md` already exist. Do this FIRST. |
| 5 | Comments and plan text that do not match the code | Fix the rules comment, the plan wording, drop or derive `day`, pass the build id | A4, A6, I-4 | Minutes. |
| 6 | Sold-out never resets | Build the **Dashboard "N sold out now" + one-tap "turn all back on"** first. The timed "back in stock at…" only after the POS is checked | B1, I-2 | **Changed from the first suggestion** because of the POS mismatch. Keep `availableAgainAt` out of restore (kept current). |
| 7 | Description cut to one line | Two lines for items without a photo | B4 | Check in a real browser. |
| 8 | Staff can change prices with browser tools | **Later**, as agreed: move sold-out flags into their own document. No change now | B2 | Stays a documented, conscious risk. |
| 9 | Search ignores spelling | The small version first (normalise, word-by-word, few aliases), full version stays in Phase 2 | B3 | Flutter-free file with a table test. |

**Extra items from the second review (not yet decided, small):**
- **I-1** orders CSV: **DONE 2026-11-16** by following the suggestion: `.gitignore` now ignores `*Daily Backup*Orders*.csv` and `/screencapture-*.png` (checked with `git check-ignore`). The files themselves were not moved, opened (beyond one header line) or deleted. Still advisable: keep that export outside the project folder.
- **I-3** make the Preview compare all fields, plus the checklist and the test.
- **I-6** commit the three jobs separately; refresh §8 and CHANGELOG at the end.

**Order of work (when the owner says "start"):** 4 (browser check) → 5 and 3 and 1 (small, inside 1b) → 2 → *deploy 1b with the owner's yes: rules first, then hosting* → 7 → 6 (Dashboard part) → 9 → then reopen section H.

**Rule kept:** nothing is deployed and no code changes without the owner's explicit word each time.

---

## K. Deep review: Firebase reads/writes and web speed (2026-11-16, read-only)

**Scope and honesty:** this is a read-only review. Measured here: file sizes of the existing `build/web` (built 16:39 today) and its gzip size. **Not measured:** real-phone load times, real Firestore/Hosting/reCAPTCHA usage numbers (they live in the Google consoles, which I cannot open), anything on production. Where a point depends on such a number it says **verify first**.

### K.1 Facts from the build
| Thing | Measured |
|---|---|
| `main.dart.js` | 4,212,548 bytes raw, **1,239,873 bytes gzipped** (about 1.2 MB). One file for the customer menu **and** every admin screen. |
| CanvasKit (drawing engine) | loaded from Google's CDN (`gstatic.com/flutter-canvaskit`), `canvaskit.wasm` is 7.2 MB raw. Not counted against our Hosting. |
| Fonts / assets | one 17 KB icon font; no custom fonts; photos come from Cloudinary (`w_270,q_auto,f_auto`). Fine. |
| Cache headers | `index.html`, `flutter_bootstrap.js`, service worker, `version.json`, `manifest.json`: `no-cache`. `main.dart.js` has no header (Firebase default, 1 hour) and its URL has no version in it, so it cannot be made "cache forever". Leave as is. |

### K.2 Where reads and writes really go (the quota picture)
Free plan: 50,000 reads / 20,000 writes per day per project.
| Who | What | Reads / writes |
|---|---|---|
| Customer opens the menu | `menu/current` (1), `businesses/default` (1), café status on the POS project through REST (1) | about **2 reads here + 1 on the POS project**; again every 20 minutes while the tab stays open; a returning visitor shows the saved menu at once and still re-reads |
| Customer waiting for an order | poll every 15 s on the POS project | about 4 reads/minute while waiting, stops at a final status |
| Anonymous error logs | bounded ids | at most 2,448 writes a day by design |
| Admin edit | whole draft document rewritten, plus one history row | 2 writes per edit; every open admin tab re-reads the draft once per edit |
| Admin screens (today) | Activity page ~2,100 reads per open, Recovery ~400 full documents per open, Bug logs 200 | **these are the real quota risk, not customers** |

**Conclusion:** 1,000 customer visits a day cost about 2,000 reads on this project (4% of the allowance). The customer path is already lean (single-document `get`, no listeners, 20-minute refresh, saved copy). Do **not** make it "more real-time": a live listener would multiply reads by every open tab. The savings are in the admin fixes already decided in section J.

### K.3 Optimisation findings, ranked (what to do, risk, and what could break)

**S1 — Hosting transfer limit: VERIFY FIRST. Possibly the most important number in this review.**
- **Why:** a first-time visitor downloads about 1.2 MB from our Hosting. Firebase's free (Spark) plan publishes a Hosting transfer limit of about **360 MB per day** (check the console: Hosting > Usage, and check the project is on Spark). 360 / 1.24 is about **290 first-time visitors a day**. Returning visitors mostly send a tiny "not modified" check after the first hour.
- **Example:** a busy Saturday with 400 new QR-code scanners could exhaust the day's transfer and the site would stop serving until it resets.
- **Fix, safest first:** (1) look at the real daily Hosting transfer for the last month; (2) if it is above ~40% of the limit, shrink the download: **load admin code only when someone opens an admin page** (Dart "deferred" imports in `router.dart`). Customers then skip the admin screens and heavy libraries used only there (`excel`, image picker/compress, Google sign-in UI). The saving is **not measured**; measure first with `flutter build web --release --dump-info` and look at what the admin part weighs.
- **Risk:** medium. Routing and a build-structure change. Must be browser-tested on every admin route, login, photo upload and bulk import; the tests are unaffected because deferred imports load at once in `flutter test`. Do on a branch, never mixed with Phase 1b.

**S2 — reCAPTCHA Enterprise assessments: VERIFY FIRST (possible order-blocker).**
- **Why:** every menu visit starts App Check for the POS project at start-up (`main.dart:108`) and the café-open check asks for a token on every visit (Bug logs of 2 Nov 2026 recorded 163 of 192 token requests arriving while activation was still pending, `pos_app_check_service.dart`). Each token exchange is a reCAPTCHA Enterprise assessment. Google's free allowance for Enterprise is published as about **10,000 assessments a month (about 330 visits a day)**; beyond that the project needs billing. If assessments stop, tokens fail, and the order submit is fail-closed (`_requireToken` throws), so customers could not place orders.
- **Fix:** (1) check the reCAPTCHA Enterprise usage graph for key `6LfHvp0t…` and whether the POS prod project has billing; Bug logs `PosAppCheck.*` counts help too. (2) If usage is near the limit, choices: enable billing (cost is small at this scale), or only activate App Check when the customer first presses ADD and let the closed-café strip use "unknown = open" until then (changes behaviour for browse-only visitors, owner decision), or have the POS publish the café status in a place readable without App Check (POS change).
- **Risk:** option 2 changes visible behaviour; do not do it blind.

**S3 — Pre-connect to Google's CDN. Tiny, safe.**
- `index.html` pre-connects to Firestore and Cloudinary, but **not** to `www.gstatic.com` (CanvasKit and the Firebase JavaScript files come from there) or `www.google.com` (reCAPTCHA). Adding two `<link rel="preconnect">` lines saves connection set-up time (often 100–300 ms on mobile) for the very first requests.
- **Risk:** none for logic. Verify with a before/after Lighthouse run on the real site.

**S4 — The `pica` script is loaded for every customer and is not pinned. Speed and security.**
- **Seen:** `web/index.html:49` loads `https://cdn.jsdelivr.net/npm/pica/dist/pica.min.js` (no version, no integrity hash) on every page, though it is only needed for admin photo upload.
- **Speed:** an extra third-party download and connection for every customer.
- **Security:** an unpinned file from a public CDN runs inside the admin pages, where the admin is signed in to Firebase. If that file changed upstream, it would run with the admin's session.
- **Fix:** load it only when the path starts with `/admin`, pin the exact version number in use, and add a Subresource Integrity hash. **Test:** upload and compress a photo in a real browser afterwards.
- **Risk:** low, one real-browser check.

**S5 — "ADD" waits for the business document, even for returning visitors. Medium win, needs a decision.**
- **Seen:** the menu shows instantly from the saved copy, but ADD / cart / name stay hidden until the `businesses/default` read answers (fail-closed, recorded in the Decision Log; the "display subset cache" was left unbuilt).
- **Suggestion:** also save the few fields needed to show ADD (self-order on/off, name, popup config) for up to 24 hours and re-check in the background. This is safe for orders because **Place Order already re-reads the switch fresh** (CHANGELOG, Phase 1a). Cost: for a few seconds after the owner turns ordering off, a returning customer could still see ADD, then be stopped at Place Order. Gain: ADD appears with the menu, which is the moment people decide.
- **Risk:** medium. Needs the owner's yes and tests for the kill-switch path.

**S6 — Admin cost fixes (already decided in J):** Activity count (1), Recovery labels (2). After them, an Activity open is about 100 reads and a Recovery open is a handful of small documents.

**S7 — Watch the size of the draft and the menu documents (low now, matters with Phase 2).**
- Every admin edit rewrites the whole draft and every open admin tab re-downloads it. Options, tags and aliases will grow it toward Firestore's 1 MiB per-document limit.
- The customer's saved copy is skipped silently above 400 KB (`menu_cache.dart`), which makes returning visitors slower with no error.
- **Suggestion:** one extra line in Menu check: "Menu is 62 KB (limit for the fast path 400 KB; hard limit 1,024 KB)", and the same for the draft.

**S8 — Left alone on purpose (already good, changing them would hurt):** single-document read with no customer listeners; 20-minute refresh; stale-while-revalidate saved copy; splash skeleton painted before Flutter starts; Cloudinary resized/`f_auto` images; the anonymous log cap; the Dashboard's `count()` badge; admin-only reads behind the rules.

**S9 — Ideas I do NOT recommend:** shortening the 20-minute refresh; real-time listeners for customers; skipping the background re-check for returning visitors (sold-out would go stale); switching renderer (the HTML renderer is no longer part of Flutter and Safari lacks the WebAssembly feature the faster one needs).

### K.4 Review of the code again (Phase 1b hooks and the new Recovery work)
- **No new defects found** in `_edit`, `publishMenu`, `_saveRecoveryPoint` and the Team transactions: the actor is captured as plain values before the first `await`, history writes are fire-and-forget behind the 300-per-load gate, the recovery save cannot fail the Publish, and transactions reset their result when Firestore re-runs them.
- **Doc drift (harmless but misleading):** `pos_app_check_service.dart` still says `activate()` is "`await`ed directly in `main()` before the app renders", but `main.dart` now calls it with `unawaited` (changed 2026-09-04). Fix the comment so nobody re-adds the `await`.
- **Pre-existing pattern to keep in mind (not changed by 1b):** `publishMenu` assigns `state` after an `await`. The cerebrum rule says an auto-disposed notifier must not do that; it works today because Publish is only started from pages that keep the provider alive. Do not copy the pattern into new code.
- Items already listed earlier still stand: A1, A2, A3 (junk rows), I-3 (Preview field list), I-4 (sort order ties, empty build id on access / recovery rows).

### K.5 Safe way to do any of this "without breaking anything"
1. **Measure first (no code):** Hosting transfer per day (S1), reCAPTCHA Enterprise usage and billing status (S2), a Lighthouse run of the live menu on a mid-range phone profile (baseline), the Firestore usage graph for the last 30 days.
2. **Zero-logic changes first:** S3 (preconnect), the S4 pinning part, comment fix. One build, browser-check menu / checkout / admin login.
3. **Decisions needed before building:** S2 option, S5 cache subset.
4. **Larger change last, on its own branch:** S1 deferred admin loading. Acceptance list: customer menu, search, popup, cart, checkout, order status; admin login, every `/admin/...` route, photo upload, bulk import, Team, Activity, Recovery; full `flutter test`; `flutter analyze` equals baseline; Lighthouse before/after; compare `main.dart.js` gzip size.
5. **Deploy only with the owner's yes each time**, rules first when rules change, hosting after.

### K.6 Decisions needed from the owner for this section
1. Can you open the Firebase console and tell me the **Hosting transfer per day** for the last 30 days, and confirm the plan (Spark/Blaze)? (S1)
2. Can you open Google Cloud > reCAPTCHA Enterprise and tell me the **assessments per month** and whether the POS prod project has billing enabled? (S2)
3. OK to do the zero-risk changes (S3, S4 pinning, comment fix) as one small build after the Phase 1b fixes? Recommended: yes.
4. S5 (instant ADD for returning customers): yes, no, or later with the parked ideas?

*(Answered in section L: items 1, 3 and 4 are decided; items 1 and 2 were checked, see L.1 and L.2.)*

---

## L. Checks done (screenshot + read-only CLI), decisions on section K, safety matrix, gap register (2026-11-16, night)

Still **planning only**: no application code changed. The only repository change in this whole review is two ignore lines in `.gitignore`. Everything read from Google was read-only (list/get calls), with the account already logged in on this computer (`whynotcafe.business@gmail.com`); nothing was created, changed, enabled or deleted.

> **Correction (see section M.2):** the official Firebase quota is **10 GB a month**, not 360 MB a day; the numbers in L.1 and K S1 that say "83% of the daily limit" are too pessimistic. 4.56 GB is 46% of the monthly limit. The consequence of exceeding it is larger (site disabled until the next month) but it is less likely.

### L.1 Hosting transfer: what the screenshot shows (Firebase console, `cafe-countryside-menu`, 17 Oct to 16 Nov)
| Item | Value | Meaning |
|---|---|---|
| Plan | **Spark, no-cost** (bottom left) | The free limits apply. |
| Storage | 433.73 MB now (381 MB a month ago) | Limit is 10 GB. Grows about 50 MB a month because every deploy keeps a version. **No action needed for years.** |
| Downloads | **4.56 GB in 30 days** | Average **about 152 MB a day**, which is **about 42%** of the published free limit of 360 MB a day. |

**What the screenshot does not show:** the per-day Downloads chart (only the Storage line was selected). The busiest day is therefore **not known yet**. Console numbers are also "estimates updated every 24 hours".

**Cross-check with the reCAPTCHA numbers (L.2):** about 4,146 menu visits in the last 30 days and 4.56 GB downloaded is about **1.1 MB per visit**, which is the size of the app code (1.24 MB compressed, a bit less with Brotli). So **almost every visit downloads the whole app**: browser caching helps little (the main file is only cached for 1 hour by default, and most visitors are new phones or come back later). The same arithmetic on the busiest day (275 visits) gives roughly **300 MB, about 83% of 360 MB**. These are estimates, not measurements.

**Result: the priority of S1 (smaller download) is raised from "check first" to "do soon".** Both free limits tighten at about **330 visits a day** (360 MB / 1.1 MB, and 10,000 / 30 for reCAPTCHA, see below); the busiest day so far is 275 and the last-week average is 225.

**Action for the owner (1 minute):** in the same Hosting > Usage page click the **Downloads** tile so the chart shows daily downloads, and send me that screenshot. The tallest bar tells us the real headroom.

### L.2 reCAPTCHA / App Check: checked by me
**Where it lives.** The reCAPTCHA Enterprise key is **not** in `cafe-countryside-menu` (you were right). It is in the **POS prod project `why-not-cafe-prod`** (shown in the Firebase list as "Why Not Cafe kot Prod"):
| Fact (read-only) | Value |
|---|---|
| Key | `6LfHvp0t…` "Cafe Countryside Menu Self-Order", type SCORE, allowed domains `cafe-countryside-menu.web.app` and `localhost` |
| Firebase web apps in that project | "Why Not Cafe POS" and "Cafe Countryside Menu (self-order)" (the second is the one the menu app uses, same id as in `pos_app_check_service.dart`) |
| APIs enabled | reCAPTCHA Enterprise and Firebase App Check |
| **Billing on that project** | **Off (`billingEnabled: false`): it is on the free Spark plan** and the key works there |
| App Check enforcement | **UNENFORCED for Firestore and Authentication, in both** `cafe-countryside-menu` and `why-not-cafe-prod` |

**So tapping "Get started" on the menu project's App Check page changed nothing** (enforcement is off there). The menu project has no App Check app, and the menu app does not use App Check for its own data; it only creates a token for the POS project's café-status and order requests.

> **Do not press "Enforce" for Firestore or Authentication on `cafe-countryside-menu`.** The menu web app sends no App Check token to its own project, so **enforcing would block every customer from reading the menu and every admin from signing in.** Registering an app there and leaving the mode "Unenforced" is harmless; enforcing is not.

**Real usage** (from the reCAPTCHA key metrics, daily buckets start 07:00 UTC, so a "day" runs from 12:30 pm to 12:30 pm India time; includes your own testing from `localhost`):
| Period | Assessments | Share of the 10,000 / month free allowance (Google's published figure; verify on Google's pricing page) |
|---|---|---|
| Last 30 days | **4,146** (average 138 a day) | **41%** |
| Busiest day | 275 (9 Nov) | needs about 330 a day sustained to reach 10,000 a month |
| 9 to 15 Nov | 275, 245, 210, 196, 225, 224, 203 (average 225) | pace of about **6,800 a month = 68%** |
| Per month | Aug 416 (from 28 Aug) · Sep 2,367 · Oct 2,656 · Nov 2,511 in 15 days | November is on track to be the highest month |

**Answer to "customers should not face any issue":** today **no**: usage is well inside the free allowance and the key works without billing. The risk is growth: at about 330 visits a day sustained, the free allowance ends. What then happens on a project without billing is not something I could verify (Google documents the paid tier; I did not find, and did not test, the no-billing behaviour). Treat it as unknown and make it harmless instead (see L.3, decision R).

**What I could not read:** the Cloud Monitoring API (App Check token counts, verification counts) refuses without billing, so the reCAPTCHA numbers above come from the reCAPTCHA API's own key metrics instead.

**One important design fact found:** the server does **not** require the token today (enforcement is off), but the menu app is **fail-closed**: `order_request_repository.dart:112-120` throws if no token is available, so **Place Order stops** even though the server would accept it. Any reason for a missing token (quota end, an ad blocker, a company network blocking reCAPTCHA, a slow phone) blocks the order client-side. That is a real, if rare, way to lose an order for a reason the server does not care about.

### L.3 Decisions (owner said "go as per your suggestion")
| # | Decision | Status |
|---|---|---|
| K1 | Customers are not the quota problem; admin screens are. **No change to the customer read path.** The admin fixes in section J are the cure. | DECIDED |
| S1 | Hosting transfer: step 1 (check) is done; usage is 42% of the limit on average, busiest day unknown, so **step 2 goes ahead**: measure what the admin part weighs (`flutter build web --release --dump-info`), then **load admin code only when an admin page is opened** (deferred imports). Own branch, own build, never mixed with Phase 1b. | DECIDED, NOT BUILT |
| S3 | Add `preconnect` hints for `www.gstatic.com` and `www.google.com` in `index.html`. | DECIDED, NOT BUILT |
| S4 | Pica script: load only on `/admin` pages and pin to **version 10.0.3** (what the CDN serves today, 54 KB, about 15 KB compressed) with an integrity hash. Hash computed from the file the CDN serves now: `sha384-STnqXR16fSVIsRTDBugtOeglB1Uc1wVKemdy6uWYv9xWhjbk+ZlRW2nGneBUvFOo` (re-check at build time against the pinned URL `pica@10.0.3`). | DECIDED, NOT BUILT |
| S5 | Instant ADD for returning customers: **only** the "ordering is on" flag is saved on the phone (up to 24 hours) and used by the ADD button / cart bar. **The business provider and the first-load pop-up stay exactly as they are** (see the safety matrix: the pop-up claims its once-per-load slot as soon as the business document arrives, so feeding it a saved copy could open an out-of-date pop-up). Place Order already re-reads the switch fresh (`checkout_page.dart:150-163`), which is what makes this safe. | DECIDED, NOT BUILT |
| S7 | Menu Check shows the menu size ("62 KB: fast saved copy works up to 400 KB; hard limit 1,024 KB") and the same for the draft. Information only, never blocks Publish. | DECIDED, NOT BUILT |
| R | reCAPTCHA: **no code now.** Keep monitoring (monthly look at the key metrics). Open question for later, owner's call: should the app let an order through when no token is available while enforcement is off, or stay fail-closed (current)? Recommended: keep as is until usage passes about 7,000 a month, then decide; the cheapest safe fix then is to turn billing on for `why-not-cafe-prod` (small cost at this size). | DECIDED (monitor), question parked |

### L.4 Will any of this break anything? Safety matrix
Rating: **none** = cannot change behaviour · **low** = small, one clear test · **medium** = touches a shared path, needs the full list in L.5.
| Change | What existing thing it touches | Risk | Guard / test | Rollback |
|---|---|---|---|---|
| **A1** Activity count instead of scan | Only `activity_page.dart` and `activity_repository.countDeletable` | low | Fake repository counts documents read; delete still scans | revert one file |
| **A2** Recovery label documents | Publish hook, recovery list, delete, Preview, selective restore; **new rules** | **medium** | **Must land BEFORE Phase 1b is first deployed**, so no old-format points exist (no migration). Existing tests `phase1b_preview` and `phase1b_selective` must stay green; mutation-check that the list never reads full points | revert code and rules together |
| **A3** Rules: known areas, 90 days only for an owner's access event | Every history write. Checked in code: all events use the 8 areas in `kActivityAreas`; only the Team page writes `access` rows and only an owner can open it | low | Add refusal cases to `team_rules_test.mjs` + mutation check; **mirror the change in `firestore.e2e.rules`**; deploy rules first | redeploy previous rules (rules deploy is instant) |
| **A4/A6** comments, doc wording, `day` field, build id on access rows | Comments; `day` is not read anywhere | none to low | Rules test still passes if `day` is dropped from the rule too (change both together) | revert |
| **B1 (first part)** "N sold out now" on Dashboard + "Turn all back on" | The live sold-out switch (writes the published menu AND the draft in one transaction); cerebrum warns against stale whole-draft writes | **medium** | Count from the draft stream the Dashboard already listens to (live, no extra reads). "Turn all back on" = ONE transaction on the fresh documents that flips only `available`; test that prices and other edits made meanwhile survive; history row; mutation check | remove the button; count line is read-only |
| **B3** small spelling-tolerant search | `ItemModel.matchesSearch` (search box, Chef-only rule "search with no chip still finds Chef items") | low | Keep `matchesSearch` as the entry point; table test of queries; existing menu tests; mutation check on the edit-distance guard | revert one file |
| **B4** two-line description | `item_card.dart` layout | low | Check in a **real browser** (tests use a font that hides overflow) on a 360 px wide phone, with and without a photo | revert one line |
| **S3** preconnect | `index.html` only | none | Lighthouse before/after | revert two lines |
| **S4** pica pinned, admin-only | `index.html`; only `image_service.dart` (admin photo upload) uses it. Checked: no customer file imports the compressor | low | Upload and compress a real photo in the browser as admin; a wrong hash would silently block the script, so test; **Content Security Policy:** none set in `firebase.json`, so nothing else to change | revert one block |
| **S5** saved "ordering is on" flag | ADD button, quantity stepper, cart bar, item detail sheet. **Not** the business provider, **not** the pop-up launcher, **not** Place Order | **medium** | New small provider used only by those four widgets; a saved flag older than 24 hours is ignored; a corrupt value counts as "off" (fail-closed as today); tests: owner switches ordering off while a returning customer has the page open, Place Order stops them (already tested path); the pop-up opens exactly as before | remove the provider; behaviour returns to today's |
| **S7** menu size line | Menu Check page | none | Information only | revert |
| **S1** deferred admin loading | `router.dart` and the build output; **every admin route** | **medium to high** | Own branch; acceptance list L.5; compare `main.dart.js` compressed size before/after; keep `index.html` and bootstrap files `no-cache` (do **not** lengthen the 1-hour cache of `main.dart.js`: its name has no version, so a longer cache could leave a returning customer with old code after a deploy) | do not deploy the branch |

### L.5 Acceptance list (run before ANY deploy of these changes)
**Customer:** menu loads and shows photos/sections; search; section chips; first-load pop-up (and that it appears once); closed-café strip; ADD, stepper, cart bar; checkout with and without table number; Place Order including the "ordering switched off" and "café closed" stops; order status page and its polling; returning visitor with a saved menu.
**Admin:** sign-in (including a person with no access: request is written, error never writes one); every `/admin/...` page opens directly by URL and by clicking; edit item and section; sold-out switch as Staff; Publish and Discard; Undo; bulk import; photo upload; Team (link, role, off/on); Activity (open, filters, delete old); Recovery (list, Preview, restore all, restore selected, delete as the named account and refusal as another owner).
**Automatic:** full `flutter test`, `flutter analyze` equals baseline, rules suites (team 146 + new cases, clientLogs 58, menuDraft 15).
**Real browser** (the emulator recipe in `.wolf/cerebrum.md` plus `plan/dev_link_local.md`).
**Deploy order:** rules first (`--only firestore:rules`), then hosting, each with the owner's yes. Old app + new rules is safe; the reverse is not.

### L.6 Gap register after this re-review (honest list: closed / open)
| # | Gap | State |
|---|---|---|
| 1 | Does the hosting limit really bite? | **Open until the daily Downloads chart is seen** (L.1). Estimate says the busiest day is near 83%. |
| 2 | Does reCAPTCHA exist and work on the free plan? | **Closed:** exists in `why-not-cafe-prod`, no billing, working, 41% of the allowance. |
| 3 | What happens when its free allowance ends without billing? | **Open (unknown).** Mitigation: monitor; decision R. |
| 4 | Menu project App Check page touched by mistake? | **Closed:** both projects UNENFORCED. Warning recorded. |
| 5 | A2 needs a migration if done late | **Closed by ordering:** do A2 before the first deploy of 1b. |
| 6 | A3 could reject existing app writes | **Closed:** all 8 areas in code match the planned list; mirror `firestore.e2e.rules`. |
| 7 | S5 could change pop-up behaviour | **Closed by design:** business provider and pop-up untouched. |
| 8 | "Turn all back on" could overwrite concurrent edits | **Closed by design:** one transaction on fresh documents, flips `available` only; test required. |
| 9 | Longer cache for `main.dart.js` to save transfer | **Rejected:** unversioned file name; risk of old code after a deploy. |
| 10 | The real-SDK browser check of Phase 1b (A5) | **Open until run.** Still the first step. |
| 11 | POS repository not read | **Open.** Needed before the timed "back in stock at" (I-2) and for anything marked "Needs POS". |
| 12 | How much admin code can be split out (S1) | **Open until `--dump-info` is run.** |
| 13 | Phase 1b docs/CHANGELOG stale | **Open, scheduled** at the end of the fixes. |
| 14 | Tests not run in this review | **Open:** nothing was run; the numbers quoted are from `phase1b.md`. |

### L.7 Order of work (final, replaces the earlier lists where they differ)
1. **Owner (no code):** click Downloads and send the daily chart; keep the orders export outside the project folder.
2. **A5** real-browser check of Phase 1b, result into `phase1b.md §8`.
3. **Inside Phase 1b, before its first deploy:** A1, A2 (labels), A3 (+ e2e rules mirror), A4/A6, I-3 (Preview compares all fields), I-4. Full tests.
4. **Deploy Phase 1b** (rules first, then hosting), only with the owner's yes.
5. **One small "web" build:** S3, S4, S7, B4, the start-up comment fix, B1 first part. Browser acceptance list.
6. **B3 small search**, then **S5** (each on its own, with its tests).
7. **S1** deferred admin loading on its own branch, after `--dump-info`, if the daily chart shows a busy day above about 60% of the limit (or sooner if you prefer).
8. Reopen the parked earn-more list (section H) afterwards.

Nothing is built, deployed or committed. Each build and each deploy needs the owner's explicit word.


---

## M. Gaps filled (2026-11-16, late night): what was checked, what it showed, corrections, new risks

**Scope of this pass:** verification only. **No application code was changed.** Repository changes in the whole review are still only the two lines in `.gitignore`. I ran tests, a local emulator, a throw-away test build (`build/web_e2e_check`, git-ignored), a local web server on port 5055, and read-only calls to Google (list/get). Everything local was stopped afterwards (no ports left listening). No Google resource was created, changed, enabled or deleted (checked: the reCAPTCHA API is still **not** enabled on the menu project).

### M.1 The five gaps, closed or narrowed
| Gap | Result | State |
|---|---|---|
| **Daily hosting chart** | Not obtainable by me: the Cloud Monitoring API refuses without billing, and the console chart needs your click. **But the official rule is monthly, not daily** (see M.2), which changes the picture: 4.56 GB in 30 days is **46% of the 10 GB monthly limit** (not "83% of a daily limit"). | **Narrowed.** Still ask for the Downloads chart; the risk is lower than I said. |
| **What happens when the reCAPTCHA allowance ends** | Google's own documentation (read today): for a project **without billing**, once 10,000 assessments in a calendar month are reached, every further request fails with **429 Resource Exhausted until the 1st of the next month**; it fails "closed" (no assessment is made). With billing it keeps working: first 10,000 free, **10,001 to 100,000 for a flat $8 a month**, then $0.001 each. | **Closed (documented).** How App Check reacts to that 429 is not documented; I infer no token, so Place Order stops (it is fail-closed). |
| **Real-browser check of Phase 1b** | **Done on the real Firebase SDK** against the local emulator with the real `firestore.rules`. 11 scenarios passed (M.3). **No defect found.** | **Closed** for the flows listed; the few not driven are listed in M.3. |
| **POS repository read** | Read-only look at `D:\dev\billing-cafe` (M.4). Confirms I-2 and answers the cost-price question. | **Closed** for the questions asked. |
| **Tests** | **All green** (M.5). | **Closed.** |

### M.2 Corrections to figures I gave earlier (please prefer these)
| Earlier statement | Correct (source) |
|---|---|
| "Hosting limit about 360 MB a day; busiest day about 83%" (K S1, L.1) | Firebase's quotas page states the no-cost Hosting transfer as **10 GB per month**. Some pricing pages show it as 360 MB a day (10 GB spread over a month). The 30-day figure **4.56 GB is 46%** of the monthly limit. Daily-peak risk is real but smaller than I said; it is only certain once the daily chart is seen. |
| "If exceeded the site stops until next day" | Documented behaviour: after a **short grace period the site is disabled until the start of the next month**; moving to the Blaze plan re-enables it immediately. So the consequence is **bigger** (a whole month) but the probability is **lower**. |
| "reCAPTCHA free allowance per project" | Google says the 10,000 a month is **per organization** and counts **all accounts and sites**. None of the six projects here has an organization (all are standalone projects), so how the pool is counted is **not documented for this case**. |
| "757 tests, 146 rules checks" | **801 tests** now (the suite grew with Preview / selective restore / review tests); rules: **146, 58, 15**. |

**Growth maths (monthly):** at the last week's average of about 225 visits a day, 225 x 30 x 1.1 MB is about **7.4 GB (74%)** of the monthly Hosting limit. About 330 visits a day sustained would pass 10 GB. The same 330 visits a day is also where reCAPTCHA reaches 10,000. **Both free limits are crossed at about the same traffic**, roughly 1.5 times today's recent average.

### M.3 Real-browser check: what was driven and what was verified
Setup: local Auth + Firestore emulators with the real `firestore.rules`, a release web build, the seed script (`tool/seed_local_team.mjs`), Chrome driven through its accessibility tree. Every result was then read back from the emulator database (not just from the screen).
| # | Scenario | Verified result |
|---|---|---|
| 1 | Stranger (`new.person@example.com`) signs in | Page "Access requested" shown; `adminRequests/{uid}` **created by the real SDK** with `attempts 1` and server `firstAt/lastAt` |
| 2 | Same person presses "Check again" | `attempts` **stays 1** (as designed) |
| 3 | Same person signs out and in again, same app load | `attempts` stays 1 (design: **one try per app load**) |
| 4 | Fresh page load, sign in again | `attempts` **becomes 2** through the real SDK `update(increment)`; `firstAt` unchanged, `lastAt` moved. This is the exact path the unit tests could not prove. |
| 5 | Sign-in popup | Account chooser appears every time (`prompt=select_account` is sent) |
| 6 | Owner opens Dashboard | Badge "Team & access: 3 waiting for access" (real `count()` aggregation works); drops to 2 after a Link |
| 7 | Owner presses Link on Ravi, role Staff | **One batch** worked: `admins/{uid}` created with the exact allowed keys, the request deleted in the same batch (`existsAfter` rule satisfied), history row `access.link` written with **90-day retention** and the **same server time** |
| 8 | Ravi (Staff) signs in, second browser session | Dashboard shows role "Staff", **no** Team / Activity / Recovery cards |
| 9 | Owner turns Ravi off (confirm dialog, then Yes) | Transaction worked: `active=false` with `updatedAt/updatedBy`; history row `access.off`; **Ravi's open screen flipped to "Access turned off" by itself, without a reload** |
| 10 | Owner opens Activity, presses Delete | Page said "4 old entries"; the dialog said 4; after Delete: **only the 4 eligible rows were removed**, a 20-day-old access row **stayed**, 0 still eligible, the deletion itself logged ("Deleted 4 old history entries") |
| 11 | Owner (the one allowed account) opens Menu recovery, Delete | 3 older points deleted, 6 remain, history row written; the list shows the last 5 change days and "3 older recovery points" |

Console during the run: the only error on both sessions was one refused connection to the POS café-status service, which does not exist in emulator mode (the Dashboard showed "Café status: Unknown", as expected).

**Not driven by hand (covered by unit tests and rules tests only):** role change by dropdown, Dismiss / Clear all, the "odd role" fix, the Preview page and restore-selected, a Manager's view, a second owner being refused the recovery delete (the rules test covers the refusal: 146/146). Low risk, but said honestly. Seed-data oddity, not an app defect: a seeded recovery point says "Published by Rahul" (a Staff member cannot publish).

### M.4 POS repository (`D:\dev\billing-cafe`), read-only findings
1. **The POS ignores the time windows.** `menu_repository.dart` states that `availableFrom/availableTill` are deliberately **not enforced**; only the plain `available` flag counts. **This confirms I-2:** a timed "back in stock at 10 am" would be shown by the customer menu but the counter would still see the item as unavailable. Keep the plan: Dashboard "N sold out now" + "Turn all back on" first; a timed version only after the POS is changed.
2. **The POS has no cost price field** anywhere (searched for cost / purchase price names). So the idea "private cost and margin" must store costs **in the menu app** (admin-only field, left out of the publish map) or add a new field to the POS. It cannot read them from the POS today.
3. **`public/cafeStatus` is readable by anyone** (`allow read: if true`) and the rules file never mentions App Check. App Check enforcement is **off** in the console too (M.2 / L.2). So **the token the menu app mints for every visit is not needed by the server today.** Only the client's own rule ("no token, no order") makes it matter.
4. The POS keeps its own project, so its Hosting and Firestore quotas are separate from the menu project's.

### M.5 Tests run today (this machine, no code changed)
| Check | Result |
|---|---|
| `flutter test` (whole suite) | **801 passed, 0 failed** |
| `dart analyze lib test` | the same **2 baseline infos** (`dart:html` deprecations), nothing new |
| Rules: `team_rules_test` | **146 passed, 0 failed** |
| Rules: `clientlogs_rules_test` | **58 passed, 0 failed** |
| Rules: `menudraft_tx_test` | **15 passed, 0 failed** |
| Test web build (`flutter build web --release`, emulator mode) | compiled in about 200 s |

`phase1b.md §8` and `CHANGELOG.md` still say 757 tests: refresh when the fixes are done.

### M.6 Decision R updated (reCAPTCHA / App Check), recommended path
Facts now known: usage is 41% of the monthly allowance and rising; at 429 the order button would stop; the server does not need the token; the café-status read is public.
1. **Now (no code):** on the 1st of each month look at the key metrics (I can read them for you).
2. **When usage passes about 7,000 a month (or earlier if you prefer): enable billing on `why-not-cafe-prod`** (the POS Phase 25 plan needs Blaze anyway). Cost: **$0 up to 10,000; then a flat $8 a month up to 100,000.** Set a budget alert. This removes the 429 risk completely and changes nothing in the apps.
3. **Alternative (code, later):** stop sending a token with the public café-status read and start App Check only when the customer first presses ADD. This cuts assessments by the browse-only visitors and makes Place Order less fragile. It changes behaviour for people who only browse (the "We're closed" strip would not need the token, so it would still work), so it needs its own tests and the owner's yes.
4. **Never** press **Enforce** in App Check for `cafe-countryside-menu` (see L.2).

### M.7 New open gaps, edge cases and risks found in this pass (ranked)
**Security**
| # | Finding | Why it matters | Suggestion |
|---|---|---|---|
| X1 | **Cloudinary uploads use an unsigned preset embedded in the app** (`cafe_countryside_unsigned`, cloud `dzhfgtolf`, `app_constants.dart:28-31`) | Anyone who reads the app can upload images to your Cloudinary account (storage and bandwidth use, junk files). Admin-only in the UI, but the preset is not secret. | In the Cloudinary console: limit the preset (allowed formats, max file size, fixed folder, no overwrite), switch on "restrict unsigned transformations" if available, set a usage alert. Cloud-side change, no app change; test one admin photo upload afterwards. |
| X2 | **The Firebase browser API key of the menu project has no website restriction** (listed with empty referrers, only an API list) | Anyone can call Firebase sign-in and database APIs with your key from any site. Your data is still protected by the rules, but strangers can create quota noise (sign-up spam). | Optional hardening in Google Cloud > Credentials: allow only `cafe-countryside-menu.web.app/*`, `cafe-countryside-menu.firebaseapp.com/*` and `localhost`. **Risk: a wrong list breaks admin sign-in.** Do it only with the exact list above, test sign-in at once, rollback = remove the restriction. |
| X3 | Staff can still change prices with browser tools (B2) | Known, documented. | Stays "later"; the history is an honest-mistakes trail. |
| X4 | Fake history rows by Staff (A3) | Junk rows kept 90 days. | Rules fix already decided (section J). |

**Read / write / quota**
| # | Finding | Suggestion |
|---|---|---|
| Q1 | Hosting is a **monthly** hard stop (site disabled for the rest of the month if exceeded on Spark) | Check the daily chart once; set a Google Cloud budget alert; the smaller-download work (S1) stays decided; Blaze re-enables at once if it ever happens |
| Q2 | reCAPTCHA 429 would block orders (fail-closed) | See M.6 |
| Q3 | One Publish makes about **5 writes** (draft, live menu, last-published copy, recovery point, history row) | Fine at this size (a busy day of 10 publishes is 50 writes of 20,000) |
| Q4 | An Activity page open still reads about 2,100 documents until A1 is built | Decided (section J), built before first deploy |
| Q5 | After deploying Phase 1b, nobody watches the Firestore usage graph | After the deploy, look at the usage graph for 3 days; I can read the numbers if you screenshot them |

**Edge cases and small gaps**
| # | Finding | Suggestion |
|---|---|---|
| E1 | The Staff Dashboard shows cards (Sections, Items, Settings, Promotions, Bug logs) that the role cannot really use; the pages are gated, the cards are not hidden | Hide the cards a role cannot use (small, low risk, later) |
| E2 | "One request try per app load": a person who signs in five times in a day with page reloads makes `attempts` 5 | Fine; it is information, not a limit |
| E3 | An owner's device clock far off makes "Delete old history" refuse with a clear message (built) | OK |
| E4 | A second browser tab of the same admin records "Opened the admin panel" again | Harmless; one row per app load |
| E5 | The dev project has two reCAPTCHA keys with about 13,600 assessments in 90 days (8,358 in September), more than the menu key | If Google counts the pool across your standalone projects, September's combined 10,725 would have passed 10,000; production orders did not visibly fail (unknown). Keep the dev keys' usage in mind when reading the numbers |
| E6 | The orders export CSV with 7,313 rows of names and phone numbers is now git-ignored, but still sits in the project folder | Move it out of the project folder |

### M.8 Updated gap register (replaces the status column of L.6)
| # | Gap | State now |
|---|---|---|
| 1 | Daily hosting chart | **Narrowed:** monthly rule found; 46% of the month used; still ask for the Downloads chart |
| 2 | reCAPTCHA exists and works on the free plan | **Closed** |
| 3 | What happens when the allowance ends | **Closed (documented):** 429 until the 1st; billing fixes it; App Check's reaction inferred |
| 4 | App Check page tapped by mistake | **Closed** |
| 5 | A2 migration risk | **Closed** by doing A2 before the first deploy |
| 6 | A3 could reject app writes | **Closed** (all 8 areas match) |
| 7 | S5 touching the pop-up | **Closed by design** |
| 8 | "Turn all back on" overwriting edits | **Closed by design** (one transaction) |
| 9 | Longer cache for `main.dart.js` | **Rejected** |
| 10 | Real-browser check of Phase 1b | **Closed**, 11 scenarios (M.3) |
| 11 | POS repository read | **Closed** (M.4) |
| 12 | How much admin code can be split out (S1) | **Open** until `--dump-info` is run (never run; it is the first step of S1) |
| 13 | Docs and CHANGELOG stale | **Open, scheduled** |
| 14 | Tests run | **Closed** (M.5) |
| 15 | Cloudinary preset, API key restriction, hidden cards (X1, X2, E1) | **New, open**, all optional or small |

**Nothing is built, committed or deployed.** The next steps are unchanged: section L.7, with M.6 for the reCAPTCHA decision.


---

## N. Phase 1b is LIVE; stay-on-Spark plan; the three open questions explained; code-change audit (2026-11-17, early hours)

### N.1 Audit: did I change any code? (answer: no)
**What I changed in this whole conversation:**
| File | Change |
|---|---|
| `.gitignore` | +4 lines: ignore the daily orders export (`*Daily Backup*Orders*.csv`) and `/screencapture-*.png` |
| `plan/phase1c.md` | this document |
| `.wolf/memory.md`, `.wolf/cerebrum.md`, `.wolf/anatomy.md` | short notes (OpenWolf bookkeeping) |
| `cafe_countryside_menu/build/web_e2e_check/` | throw-away test build, **git-ignored**, safe to delete (say the word) |
| scratchpad folder outside the repository | test logs, a tiny static server, downloaded docs / pica file |
I made **no** edit to any file under `lib/`, `test/`, `tool/`, `web/`, `firebase.json`, the rules files or `pubspec`. I ran **no** deploy, commit or push command. Check: `git diff --stat -- .gitignore` shows only my 4 lines.

**Changes made by someone else while this review was running** (timestamps today, India time): recovery **Preview** and **restore selected changes** (15:33 to 15:43), the access-denied page (15:44), the local-testing switch for orders `SKIP_APP_CHECK` and its test (16:03 to 16:05), `phase1b.md` and the owner guide (15:49), a production bug-log export into the git-ignored `client-logs/` (16:25 to 16:30), a production build (16:37), and **a production deploy (16:40)**.

### N.2 BIG FACT: Phase 1b is already deployed to production
Read-only evidence (not from the plan documents, which are out of date):
| Evidence | Value |
|---|---|
| `deploy_backups/builds.log` | "4728233+wip@2026-11-16T11:07 DEPLOYED to prod (rules + hosting) 2026-11-16 (Phase 1b)" |
| Firebase Hosting live releases | newest release **2026-11-16 11:10:28 UTC (16:40 India)** by `whynotcafe.business@gmail.com` (the account logged in on this computer) |
| Firestore rules release | updated **11:10:10 UTC**, 18 seconds **before** hosting (correct order: rules first) |
| Live rules vs the local `firestore.rules` | **identical** (13,809 characters), they contain `adminActivity`, `menuRecovery` and `isRecoveryAdmin` |
| Git | HEAD is still `4728233` ("Record prod deploy of build b6759f6"); **47 files changed or untracked, nothing committed.** The live build is `+wip`: it cannot be rebuilt from git. |

**What this changes in this plan:**
| Statement elsewhere | Now |
|---|---|
| "Phase 1b is built locally, not deployed" (`phase1b.md`, `CHANGELOG.md`, section A/L/M of this file) | **Out of date.** It is live. Refresh those documents. |
| "Do A2 **before** the first deploy so no old-format recovery points exist" (J, L.4, L.6 #5) | **No longer possible.** Every Publish since 16:40 India saves a point in the current (full-menu) format. A2 must be **backward compatible**: the new reader understands both formats; old points keep working until deleted; no migration. |
| "Deploy order for the Phase 1b fixes" | Rules-only fixes (A3) deploy alone and instantly; code fixes (A1, A2) are a hosting deploy. Old app + new rules stays safe. |
| A1, A2, A3 are "before go-live" | They are **live issues with a clock** (N.3). |
| The Phase 1b real-browser check (A5) | Done on the emulator (M.3). Nothing in it needs redoing, but prod itself has not been looked at by me. |

**Hygiene risk (needs the owner's word):** the deployed app has no matching commit. If this folder is lost or a file is reverted by mistake, the live version cannot be rebuilt. Suggestion: **commit the working tree now**, in separate commits: (1) Phase 1b, (2) the orders local-testing switch + tests, (3) docs. I will not commit unless asked.

### N.3 Clock for the three live issues (because history and recovery points start empty today)
| Issue | When it starts to cost | Do it before |
|---|---|---|
| **A1** Activity page scans old rows | The scan only reads rows older than 7 days: **none exist until about 23 Nov**; then it grows each day (about 2,000 by week 3) | about **22 Nov** |
| **A2** Recovery list reads every full menu | Grows with each Publish (about 10 a day means 70 points after a week, 400 in about 6 weeks) | within **2 weeks**, comfortably before 400 points |
| **A3** Staff can write junk history rows | Any time, only if someone tries | any time; rules-only, instant to deploy and to undo |
| Real exposure today | Nothing is near any limit. Opening Activity today reads about 100 rows | no emergency |

### N.4 The three questions, explained simply

**Question 1: "Can you send the daily Downloads chart?"**
- **What it is:** the Hosting usage page shows one number for 30 days (4.56 GB). The daily chart shows one bar per day.
- **Why it matters:** the free limit is **10 GB per month**. If the 4.56 GB came evenly, we are at 46%. If it came as a few huge days (a festival, someone sharing the QR code, bots), the month can still run out suddenly. The tallest bar tells us how spiky it is.
- **Example:** 30 days of about 150 MB each means calm traffic. A 1.5 GB day among small ones means one busy day can eat 15% of the month.
- **How:** Firebase console > project `cafe-countryside-menu` > Hosting > Usage > **click the "Downloads 4.56 GB" box under "Storage"** (the chart currently shows Storage). Take the same screenshot again.
- **Suggestion:** send it once now, then check it on the 1st of every month (the rule in N.6 uses it).

**Question 2: "Turn on billing for the point-of-sale project at 7,000 checks, with a budget alert?"**
- **What it was:** a way to avoid the reCAPTCHA free limit (10,000 checks a month). Billing means the Blaze plan.
- **Your answer: stay on the free Spark plan.** So the answer is **no billing, anywhere**. The plan changes: instead of paying to keep the check running, we make sure **a missing check can never stop an order** (N.5).
- **Consequence to know:** the planned online-payment phase (Phase 25) needs Cloud Functions on Blaze. **Staying on Spark means Phase 25 does not happen** (or happens later if you ever change your mind). Also App Check can never be switched to "Enforce" (it would then depend on the same free allowance).
- **Suggestion:** record "Spark-only" as a project rule. Everything below follows it.

**Question 3: "Start on the Phase 1b fixes now?"**
- **What it is:** small repairs to Phase 1b. **It is live, so these are repairs to production.**
- **In simple words:**
  1. *Activity count (A1):* stop the page from carrying every old entry off the shelf just to count them. Example: after 3 weeks the page would read about 2,000 documents per visit; after the fix about 100.
  2. *Recovery list (A2):* save a small label with each saved menu and list from the labels. Example: instead of downloading 350 whole menus to show 5 dates, read 5 small labels. Old points already in production keep working.
  3. *History rules (A3):* stop Staff from writing fake or 90-day rows. Rules-only, no app change, can be undone in a minute.
  4. *Small clean-ups (A4, A6, I-3, I-4):* comments, the unused `day` field, the Preview listing every field.
- **What "start" means:** I change code and rules, run all tests, test in the local browser, and **deploy only after your explicit yes each time**, rules first.
- **Suggestion:** start with A3 (smallest, safest), then A1, then A2. All inside the free plan.

### N.5 reCAPTCHA / App Check on Spark: the plan (replaces decision R in M.6)
**Facts:** the free allowance is 10,000 checks a month (4,146 used in 30 days, 41%, rising); at the limit, checks fail until the 1st; the server does **not** require the token (enforcement off, the café-status read is public); the app refuses to order without a token (fail-closed).
| Step | What | Risk | Needs |
|---|---|---|---|
| **SP-1 (recommended, small)** | At Place Order, if no token can be had (limit reached, script blocked, slow phone), **send the order without it** and log a warning. The server behaves exactly as today because it never checked the token. | Low. Today's tests that assert "no token, no order" must be changed on purpose; if you ever turned enforcement on, a tokenless order would get a clean refusal, already handled | owner's yes (the original design was fail-closed on purpose), tests, real-browser check |
| **SP-2 (optional)** | Start App Check only when the customer first presses ADD, not for people who only browse | Medium: the closed-café strip still works (the read is public) but the first-load timing changes | owner's yes |
| **SP-3 (cleanest, later)** | Remove App Check from the customer path entirely: no reCAPTCHA script, no activation (about 1.2 s and a third-party download on every visit), no token header, **zero checks used**. Reversible by code revert. | Low technically; it is a decision that you will not enforce App Check | owner's decision, only after SP-1 |
**Recommended path (all free):** do **SP-1 in the next few weeks** (cheap insurance against a severe, silent failure), look again at usage on the 1st of each month, and consider SP-3 once you confirm online payments are not coming.
**Rule:** never switch on "Enforce" in App Check for either project while on Spark.

### N.6 Spark-only guard rails: every free limit, a traffic light and an action that costs nothing
| Limit (free plan) | Today | Amber | Red | Action at amber or red (no billing) | How to check |
|---|---|---|---|---|---|
| **Hosting transfer 10 GB/month** (site is disabled until the next month if exceeded) | 4.56 GB in 30 days (46%) | above 6 GB | above 8 GB | S1 smaller download (load admin code only on admin pages); remove the third-party script for customers (S4); Plan B below | Hosting > Usage, the 1st of each month |
| **Firestore reads 50,000/day, writes 20,000/day** (menu project) | customers about 2 reads a visit; admin pages until A1/A2 | reads above 25,000 on any day | above 40,000 | A1, A2; never add live listeners for customers | Firestore > Usage |
| **Firestore storage 1 GiB** | history rows and recovery points are small | above 500 MB | above 800 MB | delete old history and recovery points (buttons exist) | Firestore > Usage |
| **reCAPTCHA Enterprise 10,000/month** | 4,146 in 30 days | above 5,000 in a month | above 8,000 | SP-1 now, then SP-2 / SP-3 | I can read it (key metrics) |
| **Cloudinary free credits** | **not checked** (needs your Cloudinary page) | at 70% | at 90% | restrict the unsigned preset (X1); resize/quality already on | Cloudinary dashboard |
| Cloud Functions, scheduled jobs, server e-mail | not used (Spark has none) | n/a | n/a | the manual delete buttons stay; no automatic clean-up | n/a |
**Plan B for hosting (only if red):** the app is static files, so the same build can be served from another free static host (examples to evaluate then, not verified now: Cloudflare Pages, Netlify, GitHub Pages). **Catch: the QR codes print `cafe-countryside-menu.web.app`.** A new host means a new address unless you own a custom domain (the only cost, small and yearly). So the realistic Spark-only defence is: keep the download small (S1, S4), watch the monthly number, and keep Plan B written down.

### N.7 Updated order of work (live-aware, Spark-only)
1. **Owner now, no code:** (a) commit the working tree; (b) send the Downloads chart; (c) say yes or no to SP-1; (d) say whether Phase 25 is on hold.
2. **A3** history rules (rules only, deploy alone). Add refusal tests and the `firestore.e2e.rules` mirror.
3. **A1** Activity count, before about 22 Nov.
4. **A2** recovery labels, backward compatible with the points already in production.
5. **SP-1** (if yes).
6. **One small web build:** S3 (pre-connect), S4 (pica pinned and admin-only), S7 (size line), B4 (two-line description), the App Check comment fix, B1 first part (sold-out count and "turn all back on").
7. **B3** small search, then **S5** (instant ADD), each with its own tests.
8. **S1** deferred admin loading once the monthly Hosting number reaches amber (or sooner if you prefer).
9. Refresh `phase1b.md`, `CHANGELOG.md` and `owner_guide_1b.md` (they still say "not deployed"; tests are 801 now).
10. Reopen the parked earn-more list (section H) afterwards.

### N.8 Gap register additions
| # | Gap | State |
|---|---|---|
| 16 | Plan documents say "not deployed" while it is live | **Open**, fix with step 9 |
| 17 | Live build (`4728233+wip`) has no matching commit | **Open, needs the owner's yes to commit** |
| 18 | Recovery points already exist in production in the full-menu format | **Open**: A2 must read both formats |
| 19 | Phase 25 (online payment) needs Blaze, conflicts with "stay on Spark" | **Open decision** (on hold or later) |
| 20 | Cloudinary usage unknown | **Open**, owner's page needed |
| 21 | `build/web_e2e_check` leftover from my test build | **Open**, delete when you say |
| 22 | The orders export and screenshot are no longer in the project folder | **Closed** (moved by the owner) |

**Nothing is built, committed or deployed by me.** The next code step needs the owner's explicit start.


---

## O. Owner answers of 2026-11-17 and what was done (read with section N)

### O.1 Decisions received
| Question | Answer | Effect |
|---|---|---|
| Commit the uncommitted work in three groups? | **Yes** | Done (O.2). Nothing pushed. |
| Order safeguard (orders go through even without a reCAPTCHA token)? | **Yes, to stay on the free Spark plan** | Built, tested, checked in a real browser (O.3 to O.6). **Not deployed, not committed yet.** |
| Online payment (Phase 25) on hold? | **Yes, for now** | Phase 25 stays on hold; no Blaze plan; App Check is never switched to "Enforce". |
| Send the Downloads chart / start the history rules? | "tell me how to do" | Instructions in O.4. The history rules are **not started**; they need one word from the owner. |

### O.2 Commits made (local only, not pushed, branch `auto-billing`)
| Commit | Content |
|---|---|
| `fef327a` | **Phase 1b** code, rules (including the e2e copy), tests, seed script. This is the working tree that is live in production. |
| `0a5bea0` | Orders: local-testing switch `SKIP_APP_CHECK` (dev only) + `plan/dev_link_local.md` |
| `9611a1e` | Docs: phase1b, owner guide, phase1c, phase2, CHANGELOG, `.gitignore`, `builds.log`, OpenWolf notes |
Before committing I checked: the only lines removed from the rules are the old `admins` block, and the code files contain no secrets. Left uncommitted on purpose: `.wolf/hooks/_session.json` and `.wolf/token-ledger.json` (machine-generated, never committed before).
**Still uncommitted (waiting for the owner's word, to be one separate commit):** the order safeguard (O.3): 3 changed files + 1 new test file, plus this document and OpenWolf notes.

### O.3 Order safeguard (SP-1): what was changed (local only, NOT deployed)
**Behaviour:** when no App Check token can be had (reCAPTCHA free allowance used up, script blocked, slow phone), Place Order **sends the order without the token** and writes one warning to Bug Logs. The server did not check the token before and does not now (App Check is "Unenforced" and the rules never read it), so nothing about the order changes for the café. When a token is available it is sent exactly as before.
| File | Change |
|---|---|
| `lib/features/order/data/order_request_repository.dart` | New option `appCheckRequired` (default **false**). `_requireToken()` returns an empty token instead of throwing, so the header is simply left out. New **bounded waits** `tokenWait` (3 s, for creating the order) and `readTokenWait` (1 s, for the public café-status read and the status poll), used only when not enforced. `createRequest` logs `Checkout.appCheck` once when it sends without a token. The "did my first try land?" read-back no longer gives up for lack of a token. The old fail-closed behaviour stays available behind the option. |
| `lib/features/order/providers/order_request_provider.dart` | Reads `--dart-define=APP_CHECK_ENFORCED` (default false). **Only set it to true if enforcement is ever switched on in the Firebase console** (it then restores "no token, no order"). |
| `lib/core/services/pos_app_check_service.dart` | Comment only: the stale "awaited in main()" text now says `unawaited`, with a warning not to add the `await` back. |
| `test/app_check_fail_open_test.dart` (new, 9 tests) | No token + not enforced: order created without the header; café status still read; status poll still works; a later server refusal (403) gives a clean, retry-able error; enforced build: nothing is sent and the old exception returns, and the status poll and café status respect it; a stuck token does not delay the order beyond the short wait (order, café status, poll); a real token is still sent. |
**Not touched:** the checkout screen, the cart, the POS contract, the rules, the café-status logic, the customer menu.
**Why it is safe:** (1) a visitor with a working token behaves exactly as before; (2) the only new behaviour happens when a token was already unobtainable, where the order used to be refused on the phone; (3) if the server ever refuses, the existing error path shows the retry message; (4) one build flag restores the old rule.

### O.4 How to send the Downloads chart (about one minute, no code)
1. Open the Firebase console: project **cafe-countryside-menu** > **Hosting** > the **Usage** tab (the page in your earlier screenshot).
2. In the left box you will see **Storage** (selected, blue) and under it **Downloads, 4.56 GB total**. **Click the "Downloads" box.** The big chart on the right changes from Storage to **daily downloads**.
3. Make sure the date range at the top right still says **Last 30 days**.
4. Take the same full-page screenshot as before and tell me the file path. Keep the file out of the git folder, or tell me and I will ignore that name too. The console updates every 24 hours, so a very new chart can look empty.
5. What I will read from it: the tallest bar (busiest day), the average bar, and whether traffic is rising.
**How to start the history rules:** nothing to prepare. Reply **"start A3"**. I then write the rules change (known areas only; 90-day rows only for an owner's access event), add the refusal tests and the matching copy in `firestore.e2e.rules`, run all rules and app tests, show you the result, and **deploy only after your separate yes** (rules first, instant to undo).

### O.5 Test results for the safeguard (this machine)
| Check | Result |
|---|---|
| Full `flutter test` | **810 passed, 0 failed** (801 before, plus 9 new) |
| `dart analyze lib test` | the same **2 baseline infos**, nothing new |
| Mutation check 1: guard deliberately broken (always throw) | the new tests **failed (4)**; restored, they pass |
| Mutation check 2: bounded wait deliberately removed | the stuck-token tests **failed (2)**; restored, they pass |
| Leftover mutations in the code | none (searched) |

### O.6 Real-browser check of the safeguard (done, local emulator for the menu, real DEV project for orders)
Setup: the menu and admin ran on the local emulator; **orders went to the real dev project `why-not-cafe-dev`** (as `plan/dev_link_local.md` describes). Four fake test orders named "Test Claude (ignore)" were written there; each expires by itself after 3 minutes and was never claimed. **Nothing touched production.** "No token" was produced by making Google's App Check endpoint answer **429 Resource Exhausted** (what happens when the free allowance is used up).
| Run | Build | Condition | Result |
|---|---|---|---|
| A | first | token available | Order accepted (200); request **has** the `X-Firebase-AppCheck` header: normal path unchanged |
| B | first | simulated 429 | Order **accepted without the header**, Bug Log `Checkout.appCheck` written. **Problem found:** it took about 20 to 35 seconds before the order went out, eating into the customer's 3-minute code life (each token attempt waited in turn) |
| C | final (bounded waits) | simulated 429 | Order accepted **about 1.9 seconds** after pressing Place Order; **no** token header; status 200; one `Checkout.appCheck` warning; the real App Check SDK throttle messages (`app-check/throttled`) appear in Bug Logs as expected |
| D | final | token available | Order accepted; header **present** |
**Not verified:** real iPhone/Safari behaviour, Google actually returning 429 in production (simulated), anything on the production menu or the production POS project. After a deploy, watch Bug Logs for `Checkout.appCheck` warnings.

### O.7 Remaining steps for the safeguard
1. **Owner:** say "commit" (one separate commit) and/or "deploy".
2. **Deploy** (hosting only, no rules change): `scripts/build-prod.ps1`, then `firebase deploy --only hosting`, each time with the owner's explicit yes. The build id is recorded in `deploy_backups/builds.log`.
3. After the deploy: look at Bug Logs for `Checkout.appCheck` (each one is an order that went through without a token, which is the point) and at the reCAPTCHA numbers once a month.

### O.8 Updated order of work (Spark-only, owner answers applied)
1. **Done:** the three commits; the order safeguard written, tested and checked in a browser.
2. **Owner:** send the Downloads chart; say **"start A3"** (then A1, A2); say when to commit and deploy the safeguard.
3. **A3** history rules, then **A1** Activity count (before about 22 Nov), then **A2** recovery labels (backward compatible with the points already in production).
4. Small web build: S3 (pre-connect), S4 (pica pinned, admin only), S7 (size line), B4 (two-line description), B1 first part. The safeguard can ride along in the same hosting build or go alone.
5. Later: B3, S5, S1 when Hosting reaches amber; refresh `phase1b.md`, `CHANGELOG.md`, `owner_guide_1b.md` ("not deployed" is wrong, tests are 810 now).
6. Phase 25 stays on hold.

### O.9 Gap register changes
| # | Gap | State |
|---|---|---|
| 17 | Live build with no matching commit | **Closed** (`fef327a`, `0a5bea0`, `9611a1e`; not pushed) |
| 19 | Phase 25 vs Spark | **Closed by decision:** on hold |
| 23 | SP-1 needs a real-browser no-token order and a deploy | **Browser check closed** (O.6); **deploy open** (owner's word) |
| 24 | Not pushed to a remote | **Open, owner's call** (a remote copy would protect the live code) |
| 25 | The safeguard itself is uncommitted | **Open** (one word from the owner) |
| 26 | `build/web_e2e_check` (my throw-away test build, git-ignored) | **Open**, delete when you say |


### O.10 Console numbers received (Usage and billing screenshot, 2026-11-16 23:45 India) — closes gap 1
The "Downloads" I asked for is **not a button**, it is the metric box under "Storage" (its chart did not switch in your browser). It is not needed any more: the **Usage and billing > Overview** page you sent already shows the monthly meter, which is the number that matters.
| Item (project `cafe-countryside-menu`, November 2026, 16 days in) | Value | Limit | Used |
|---|---|---|---|
| **Hosting downloads** | **2.6 GB** | **10 GB / month** (the console itself states a monthly limit, which confirms the correction in M.2) | **25.5%** |
| Hosting storage | 433.7 MB | 10 GB total | 4.2% |
| Firestore **reads today** | 1.2 K | 50 K / day | 2.4% |
| Firestore **writes today** | 225 | 20 K / day | 1.1% |
| Firestore deletes today | 0 | 20 K / day | 0% |
| Plan / cost | Spark, **No-cost** | | |
Note on the page: "If your project exceeds a limit, services may be disabled for that product."
**What this means**
- **Hosting pace:** 2.6 GB in 16 days is about **162 MB a day**, a projected **about 4.9 GB for November (about 49%)**. At the recent growth (about 1.5 times today's traffic) it would be about 7.4 GB (74%). The limit would only be reached at about 2 times today's traffic. **Status: green.** The earlier "83% of a daily limit" worry (K, L) is withdrawn.
- Visits and bytes agree: 2.6 GB divided by the 2,511 reCAPTCHA assessments of 1 to 15 November is about **1.04 MB per visit**.
- **Firestore:** both daily meters are tiny (a few percent). Phase 1b being live has not made a visible dent. Re-check about 25 November, when the first 7-day-old history rows start to exist (A1).
- **Traffic lights (N.6) with real numbers:** Hosting **green** (25.5% used by 16 Nov; amber if the projected month passes 6 GB); Firestore reads/writes **green**; reCAPTCHA **green** (about 41% of its monthly allowance); Cloudinary still **unknown**.
- **Routine (free, 2 minutes):** on the 1st of each month open Usage and billing > Overview, and screenshot the three meters (Hosting downloads, Firestore reads, writes). Also check the 15th if a busy event is planned.
- **A daily chart is optional now.** If wanted: the same Hosting > Usage page, the box named "Downloads" under "Storage"; if it does not switch, skip it.
**Gap register:** #1 (daily hosting chart) **closed** (monthly meter received, green). The `.gitignore` now also ignores `/gofullpage-*.png` so such screenshots are never committed by accident.


### O.11 What is inside the Hosting download, and the emergency exit (measured and read from Google, 2026-11-17)
**Where Hosting is used (simple):** Firebase Hosting only hands out the **app program** (a few files) to each phone. The menu items come from Firestore, photos from Cloudinary, and the drawing engine (CanvasKit, about 7 MB) from Google's own servers (gstatic): **none of those count as Hosting downloads.** One new visitor costs about **1.04 MB** (measured: 2.6 GB for about 2,500 visits). The main file `main.dart.js` is 4.2 MB raw, 1.23 MB with gzip and **0.94 MB with Brotli**, which browsers already receive (`accept-encoding: br`), so compression is already used. A returning visitor within 1 hour re-uses the saved file; after that the browser only asks "unchanged?" and gets a tiny reply (unless the app was redeployed). In-app browsers (QR scanners, WhatsApp, Instagram) often keep no saved copy, so most visits count as new.

**What the app download is made of** (from a `--dump-info` build, measured library bytes, raw JavaScript):
| Part | Size | Share |
|---|---|---|
| Flutter framework | 1,639 KB | 47% |
| Flutter engine runtime (`dart:_engine`) | 549 KB | 16% |
| Firebase, Firestore, Auth, routing, state, http (libraries) | about 400 KB | about 11% |
| Our **customer** code (menu + order) | 96 KB | 3% |
| Our **shared** models and repositories | 88 KB | 2.5% |
| Our **admin** screens | 222 KB | 6% |
| Libraries used only by admin screens (excel, archive, xml, petitparser, image, compress, picker, source_span) | 177 KB | 5% |
**About 63% of the download is Flutter itself and cannot be reduced.** The admin code plus its admin-only libraries together are **about 398 KB raw, about 11%** (about 100 KB per visit after Brotli). **This corrects the earlier guess of 25 to 35% in K S1 / L.4:** loading admin code only on admin pages would save about **10% (about 0.5 GB a month at today's traffic)**, not a third.

**Decision update for S1 (smaller download):** because the saving is only about 10% and the change touches routing and every admin page, **S1 is downgraded to "only if the projected month passes about 7 GB"**. The real protection is headroom (projected 4.9 GB of 10 GB), watching the number, and the emergency exit below. Already in place: Brotli, CanvasKit from Google, icon font tree-shaken (17 KB), private source maps.

**Emergency exit if the free Hosting limit is ever reached** (Firebase documentation, read today):
- On Spark, after a **short grace period the site is disabled until the start of the next month.**
- **"You can re-enable your sites immediately by upgrading to the Blaze plan."** Example: limit passed on the 13th, upgrade on the 14th: the site works again once the upgrade completes (minutes; not tested here, and the billing account / card must be ready beforehand). The days in between are an outage for every customer.
- On Blaze the **first 10 GB a month stay free**; each extra GB is **$0.15**. Example: a month that ends at 14 GB costs 4 x $0.15 = **$0.60**. The usage already counted this month is not reset, the month total decides.
- Prepared checklist idea ("break-glass"): billing account ready, the 5 console clicks written down, a budget alert set the same day. Not done yet; say so if wanted.
**reCAPTCHA free allowance passed** (Google documentation, read earlier): checks fail with 429 until the 1st of the next month. With the **order safeguard deployed**, customers can still order (at most about 3 extra seconds), the closed-café strip keeps working (public read), nothing else uses reCAPTCHA (menu, admin sign-in), and Bug Logs show `Checkout.appCheck` warnings. **Without the safeguard (today, until it is deployed): orders are refused on the phone.** At the current pace (about 6,800 a month) the allowance is not reached, but the safeguard should be live before it could be.


### O.12 First-load speed of the live site, switching technology, and what the order door really has (measured and read 2026-11-17)
**Measured on the LIVE site** `cafe-countryside-menu.web.app`, one cold visit (empty cache), phone profile: 390 px wide, **Fast 3G (about 1.6 Mbps), CPU 4 times slower**. A deliberately harsh lab profile: real 4G is several times faster, so read the **order and proportions**, not the seconds. (It added one visit to the live counters: 1 reCAPTCHA check, about 1.9 MB.)
| Seconds after the request | What happens |
|---|---|
| 0.8 | the page skeleton (grey placeholder cards) is painted. **This is the "LCP 960 ms" number**, and the field data (CrUX, real users, LCP 1.39 s) measures the same skeleton, **not** the moment the menu can be used |
| 1.5 to 12.7 | `main.dart.js` (922 KB, from our Hosting) downloads |
| 1.5 to 17.2 | the drawing engine `canvaskit.wasm` (about 7 MB raw, from Google) downloads **at the same time and shares the bandwidth** |
| 18 to 21 | the Firebase JavaScript files (app, firestore, auth, app-check) are fetched from Google **one step later** |
| 26 to 34 | reCAPTCHA (`enterprise.js` + a 351 KB file) and three font files (Noto Sans 195 KB, Noto Color Emoji 201 KB, Symbols 68 KB) arrive |
| about 18 to 20 | the real menu becomes usable (the splash is gone when the engine and the data are ready) |
Total transferred during the visit: **1.9 MB, of which only about 0.93 MB is our Hosting**; the rest is Google (engine, Firebase scripts, reCAPTCHA, fonts) and Cloudinary (logo).
**Findings**
- The **slow part is not Hosting bytes**: it is the 7 MB engine plus the serial Firebase scripts plus the extras that load after the first frame.
- **reCAPTCHA is loaded on every visit (about 350 KB and 3 requests) although the server never checks the token.** It competes with fonts and images while the menu is being used.
- About **460 KB of fonts** are fetched at run time (emoji and Devanagari fallbacks), mostly because section names use emoji.
- Pre-connect hints are present for Firestore and Cloudinary but **not for `www.gstatic.com`** (where the engine and Firebase scripts come from): confirms S3.
- The Cache insight flags about **757 KB** of files with short cache lifetimes (the 1-hour default on `main.dart.js`), which we decided not to lengthen (unversioned file name).

**Switching to React or another lightweight technology:** a customer page written in a small framework would be about **100 to 150 KB** instead of 0.93 MB + 7 MB, no engine, Firestore read through one small REST call. Expected result: first usable menu in a few seconds even on a poor connection, and about **90% less Hosting transfer**. The cost: the customer side (menu, search, pop-ups, cart, checkout, order status, saved copy, logging, the order REST client with retries) would be **written again**, the 810 Dart tests do not carry over, the order path is revenue-critical, and the admin would stay in Flutter (separate address or build). **Decision: not now.** Limits are green (Hosting projected 49%). **Revisit when any of these is true:** Hosting projected above about 7 GB a month; customers complain the menu is slow; or **before Phase 2 (the options sheet) is built**, because building Phase 2 in Flutter and rewriting later pays twice.
**Cheaper speed steps that keep Flutter** (not done): (1) S3 pre-connect to gstatic; (2) stop loading reCAPTCHA for customers (SP-3, below); (3) try Flutter's WebAssembly build (smaller engine, about 3.5 MB instead of 7 MB) with automatic fallback, **only after testing on real iPhones**; (4) deferred admin code (about 10%); (5) fewer emoji in section names (content choice). Each needs its own measurement before and after (the same trace as above).

**What has reCAPTCHA / App Check really been doing until today?** It has been running in **monitoring mode only**: every visit gets a token and the order carries it, Google counts "verified / unverified" requests, but **enforcement is OFF** for Firestore in `why-not-cafe-prod` (verified through the API) and the rules never read the token. So **no request has ever been blocked by it.** The POS rules themselves say the abuse protection was meant to come from App Check ("Read-quota/write-spam abuse is closed at the project level by App Check, not expressible as rule text"): that protection is **not switched on**.
What actually guards the order door today (POS rules, read): the allowed fields and sizes (at most 30 lines, names under 60 characters), the status must be PENDING, `expiresAt` within 30 minutes of the server time, nobody can list the collection, a cashier must claim an order before anything is billed, an unclaimed request dies after 3 minutes, plus a hidden honeypot field in the form. **Not guarded: how many requests one script may create.** Each is a write on the POS project (free limit 20,000 a day, shared with the café's billing counter) and may fill the cashier's pending list. Likelihood for a small café is low, impact high (the counter could be unable to write for the rest of the day). This **exists today and does not depend on the order safeguard.**
**Why enforcing App Check is not the answer on Spark:** once enforced, at the 10,000-checks-a-month limit Google answers 429 and the **server would reject real customers**. A protection that stops working when the café is busiest is the wrong one.
**Spark-compatible protection (needs a change in the POS repo, not built):** the same trick already used for Bug Logs: the order id carries a 30-minute bucket and a slot number (for example 30 slots), and the rule accepts only ids of that shape, so **at most about 1,440 creates a day can ever happen**, however many are sent (7% of the daily write limit). Trade-off: a script could fill the slots and block ordering for that half hour (customers are told to order at the counter); that is far better than losing the whole POS for a day. Needs POS rules + tests, the menu app's id generator, a rollout order (rules that accept both shapes first), and the owner's decision on the slot count (peak self-orders per half hour).
**Fast enough when the reCAPTCHA allowance is gone:** measured with the simulated 429: the order left **1.9 seconds** after Place Order (3 waits of at most 3 s and 1 s are the hard ceiling), after the first failure the SDK answers in about 10 to 30 ms. Best case: **SP-3 (no reCAPTCHA for customers at all)**: zero checks used, about 350 KB and 3 requests less on every visit, no waiting at Place Order, nothing to run out. Recommended order: deploy the safeguard (SP-1) now, then SP-3 together with the bounded-id protection as one small "order door" project.
