# Phase 2 — Item customisation (options, add-ons, variants) and a better ordering flow

> **Planning doc only. No code has been changed.** Written 2026-11-12 after a read of the order path in this repo and the POS repo (`D:\dev\billing-cafe`).
> Scope of that read: cart, order wire format, order repository, item model, POS Firestore rules for `customerOrderRequests`, POS claim/re-pricing code. It was **not** a line-by-line audit of every file.

---

## Part 1 — The problem (what a customer cannot do today)

A customer who opens **Burger** can only: tap ADD, change quantity, and type one free-text note.
They cannot properly say: "**extra cheese**", "**white bun instead of brown**", "**extra mayo dip**", "**no onion**".

Typing it in the note is not good enough, for four verified reasons:

| # | Reason | Where in the code |
|---|---|---|
| 1 | **Extras cost money, but nothing charges for them.** The POS re-prices every line from its own live menu and ignores the customer's price. Text in a note changes nothing on the bill. | POS `buildValidatedCartLines` (`customer_order_request.dart:116`) copies only `notes` |
| 2 | **One burger line = one note for all quantities.** "2 burgers, only one with extra cheese" is impossible. | `cart_provider.dart:82` `addItem` finds the line by `menuItemId` only and just adds 1 to quantity |
| 3 | **Notes are easy to miss and easy to get wrong** (spelling, language, "white bun" vs "white bread"). The kitchen has to read free text. | `OrderCartLine.notes` |
| 4 | **Nothing is structured**, so the owner cannot see "how many extra-cheese sold today" and the POS cannot print it as a clean kitchen line. | — |

## Part 2 — What we build (customer view)

On any item that has options, **ADD opens a bottom sheet** (the existing `ItemDetailSheet` in `popups/sheets.dart:226` is the natural home):

```
Classic Veg Burger                    ₹120
─────────────────────────────────────────
Bun  (choose 1)                 REQUIRED
  (•) Brown bun                    +₹0
  ( ) White bun                    +₹0
  ( ) Multigrain bun               +₹10

Extras  (choose up to 3)
  [ ] Extra cheese slice          +₹20
  [ ] Extra patty                 +₹40
  [x] Extra mayo dip              +₹10
  [ ] Jalapeños                   +₹10

Remove  (optional)
  [ ] No onion   [ ] No tomato   [ ] No sauce

Note for kitchen (optional) ……………………
─────────────────────────────────────────
[ − 1 + ]              [ Add to cart  ₹150 ]
```

Rules the customer experiences:
- Required groups (e.g. Bun) must be chosen before **Add to cart** enables. Defaults can be pre-selected.
- The button shows the **live total** (base + paid options) × quantity.
- In the cart, the same burger with **different choices is a different line**. Two plain + one extra-cheese = two cart lines. Each line shows its choices as small chips and its own price.
- A line shows "Edit" to reopen the sheet; "Same as last time" repeats the customer's last choice for that item (stored locally, like `saved_customer.dart`).
- Items with **no** option groups behave exactly as today (one tap ADD). Nothing changes for the existing menu until the owner attaches options.

## Part 3 — Data design

### 3.1 Option groups live in the menu, and are reusable
The owner should not retype "Bun / Extras" for 12 burgers. So groups are defined once and attached to items.

`menu/current` (and the draft) gets a new top-level array **`optionGroups`**:

```
optionGroups: [
  { id: "g_bun", name: "Bun", kind: "single", required: true, min: 1, max: 1,
    options: [
      { id: "o_brown", name: "Brown bun",  pricePaise: 0,  isDefault: true,  available: true },
      { id: "o_white", name: "White bun",  pricePaise: 0,  available: true },
      { id: "o_multi", name: "Multigrain", pricePaise: 1000, available: true }
    ] },
  { id: "g_extras", name: "Extras", kind: "multi", required: false, min: 0, max: 3, options: [ ... ] }
]
```
and each item gets **`optionGroupIds: ["g_bun", "g_extras"]`** (missing = none, so every existing item is unchanged).

Money is **integer paise** everywhere (same as `unitPricePaise`). No doubles (see cerebrum: web ints are doubles, bulk price uses integer maths).

### 3.2 Variants (size / half-full) are the same feature
A group with `replacesBase: true` means "the option's price **replaces** the item price" (Small ₹99 / Regular ₹129 / Large ₹159). This covers pizza sizes, half/full plates, tea cup sizes with no extra machinery. Decide in Part 8 whether this ships in 2a or 2b.

### 3.3 Order line gets structured selections
```
lines[i] = {
  menuItemId, name, quantity, notes, requiresKitchen, readyNow,   // unchanged
  unitPricePaise,            // customer-side total per unit (info only; POS recomputes)
  options: [ { groupId, optionId, name, pricePaise } ]   // NEW (names are for display/audit)
}
```
- **No change to POS Firestore rules for the top level**: `lines` is only checked as "a list, 1–30 entries" (`firestore.rules:1608-1614`), the extra key sits inside a line. The allowed **top-level** key list is untouched, so old and new menu builds both keep working.
- Name and price are copied into the line so the POS can show/audit what the customer saw, but **the POS must re-resolve every option by `groupId`/`optionId` against its live menu** and use only the live price. The customer's number is never trusted (same rule as today's base price).

### 3.4 Cart identity
Today a cart line is identified by `menuItemId` alone (`addItem`, `setQuantity`, `setNotes`, `removeItem`, `revalidateCart`, storage restore). Phase 2 introduces a **`lineKey`** = `menuItemId` + sorted option ids + normalised note. All of those methods switch to `lineKey`. The saved-cart schema (`cartSchemaVersion`) is bumped; an old saved cart still loads (no options) and a new one is ignored by an old build rather than crashing.

## Part 4 — POS side (billing-cafe) — required, and the order matters

This app only **sends** orders; `D:\dev\billing-cafe` **consumes** them. Options must be understood there or the café will cook the right thing but charge the wrong price.

| POS piece | Change |
|---|---|
| `CartLine.fromRequestLineMap` | Parse `options` tolerantly (a malformed one must never throw inside the Counter stream — same lesson as phase12 §12.1-B). |
| `buildValidatedCartLines` | Look up each option in the live menu's `optionGroups`; drop unknown/unavailable options into a "changed" list (like `priceChanges`); **price = live base + live option prices**; enforce required/min/max; never trust the customer. |
| Menu read (`menu_repository.dart`) | Read `optionGroups` and `optionGroupIds` (POS already reads this project's `menu/current`). |
| Counter cart / bill | Show options under the item; line price includes them; GST/discount maths on the combined unit price. |
| Kitchen card + display | Print options as separate bold lines ("WHITE BUN · EXTRA CHEESE · EXTRA MAYO DIP"), notes below. |
| Manual billing | Cashier can add options to a manually-built bill too (same sheet). Otherwise walk-in customers cannot buy extra cheese. |
| Reports | Sales by option / add-on (good for the owner). |
| Phase 25 online payment (`billing-cafe/phase_plan/phase25/`) | Its server-side pricing (`onlineStart`, increment C) must price options **the same way**. It is the one place money is charged automatically, so **it must not ship before options are priced there**. Check `08_api_and_data_contracts.md` and `12_inc_C_pricing_start_payment.md` when this phase is scheduled. |

### Rollout order (important)
1. **POS first**: deploy a POS that understands `options` but nobody sends them yet.
2. **Then** this menu app, behind a **kill switch** `businesses/default.itemOptionsEnabled` (default **false**). With it off, customers see today's UI even if option groups exist.
3. Never the other way round: an old POS silently drops `options`, so the customer would pay base price for an extra-cheese burger and the kitchen would not see it.

### Zero-POS-change stopgap (can be done today, no code)
Create real menu items in an "Add-ons" section: "Extra cheese ₹20", "Extra mayo dip ₹10", "White bun ₹0". The customer adds them as separate lines. It is priced correctly today, but it is **not linked to the burger**, so the kitchen cannot tell which burger gets the cheese. Fine as a stopgap while Phase 2 is built, not a final answer.

## Part 5 — Admin (owner) side

New **Options** area in the admin panel (next to Sections / Items):
- **Option groups** list: create group, name, single/multi, required, min/max, reorder options, set each option's price, default, and an **availability toggle** (sold out "White bun" instantly, like the item sold-out switch which is already live and bypasses Publish).
- On the **Item form** (`item_form.dart`): "Customisations" picker to attach groups to the item, with a preview of how the customer sees it.
- **Bulk attach**: "Add group X to every item in section Burgers" (existing bulk-op pattern with Undo).
- Draft + Publish like everything else. Option sold-out toggle is **live** (writes `menu/current` and draft in one transaction, same as item availability).
- Checks in the existing "Menu check" page: group with no options, required group with all options sold out (item becomes un-orderable: warn), option price larger than item price (likely typo).

Engineering gotchas already recorded in `.wolf/cerebrum.md` that apply:
- `draft_repository.dart` `publishMenu()` copies item fields by a **hand-written list**: add `optionGroupIds` there or it never reaches production. `optionGroups` needs the same.
- Never whole-draft `_save` from a stale copy; use the fresh-draft transaction path.
- `BusinessRepository.saveBusiness` is whole-doc `set()`: add `itemOptionsEnabled` to `BusinessModel` or the next Settings save erases it.
- `OrderCartLine` is rebuilt field-by-field in `setNotes`/`revalidateCart`/storage restore; add `options` to **all** of them or it silently resets.
- `copyWith(notes: notes ?? this.notes)` cannot clear to null (known); reuse the same care for `options`.
- Size: `menu/current` is one Firestore document (1 MiB). Option groups are small, but measure with the real 100-item menu.

## Part 6 — Edge cases to decide before building

| Case | Proposed behaviour |
|---|---|
| Option sold out / price changed while it is in the cart | `revalidateCart` re-checks options too; same "changes found, confirm" dialog as price/availability today. |
| Option removed or group made required after the customer added the item | Line is flagged "please re-choose", cannot be submitted until fixed. |
| Customer's menu is up to 20 min old | POS is the authority; cashier sees a "changed" banner (already exists for base price). |
| Required group, all options sold out | Item shows "Currently unavailable" on the menu. |
| Same item, same choices added twice | Merges into one line (quantity 2). Different choices = separate lines. |
| 30-line limit in the POS rule | Lines are now more numerous (variants split lines). Show a friendly "too many different items" message before submit; do not raise silently. |
| Order life (3 min) | Customising takes longer than tapping ADD; the timer only starts at **Place Order**, so no change — but confirm. |
| Note + options both present | Options print first, free-text note below, both on the kitchen card. |
| Hindi names | Options use the same naming field as items; if the café goes bilingual, decide once for both. |
| Jain / allergen | A later "dietary" tag on options (Part 7), not part of the first release. |

## Part 7 — Other improvements worth doing (ranked)

Ranked by how much each helps a real customer ordering food, against effort. "Needs POS" means the billing app must change too.

**High value**
1. **Item photos.** From the prod check recorded in cerebrum: **100 of 100 items have no image**. For a food app that is the single biggest visual gap. The upload (Cloudinary) already exists; this is an owner data-entry task plus a "missing photo" count in Menu check. (No code risk.)
2. **Order again / favourites.** `last_order_provider.dart` and `saved_customer.dart` already exist. Add "Order the same again" on the order status page and the menu. After Phase 2 it must restore options too.
3. **Live order status instead of polling.** The status page polls every ~15 s. A Firestore listener on the request doc would be instant, but the POS project is read over plain REST + App Check, so this needs a quota/read-cost check first (cerebrum notes the shared free Spark read quota across both projects). Do not switch without measuring.
4. **Customer can fix a mistake before the cashier claims it.** Today a wrong order just waits to expire (3 min) and is re-entered. Add "Cancel and edit" while status is still PENDING. Needs a small POS rule for customer-side cancel (currently updates are cashier/admin only), so it is **Needs POS**.
5. **Combos / meal deals** ("Burger + Fries + Drink ₹199"). Builds on option groups (each part of the combo is a required group). **Needs POS.**

**Medium value**
6. **Smart suggestions in the cart** ("Add a drink?", "Most people add fries"). A `while_you_wait_card.dart` exists; a suggestion row based on `isBestseller` or a fixed owner-chosen pairing is cheap and raises order value.
7. **Table QR pre-fills the table number** (`?table=7`). The table-number field exists; this removes a typing step for dine-in.
8. **Dietary / spice / allergen tags** on items and options (Jain, spicy level, contains nuts), shown as small badges and filterable. Needs a decision on wording with the owner.
9. **Search that forgives typos and Hindi/English spelling** ("panir", "chai/tea"). Current search is substring on name/description/ingredients.
10. **Estimated wait time** on the status page, from the POS's open-order count. Needs POS to publish a number (same way it publishes `public/cafeStatus`).
11. **Item sold-out reasons / back-in-stock time** ("Back at 5 pm") instead of just greyed out.

**Lower value / later**
12. Order-ready notification (browser notification while the tab is open; real push needs Cloud Functions = Blaze, which the project rules out).
13. Customer ratings after pickup (the POS firestore rules already mention `ratingSummary`: check what it covers before duplicating).
14. Owner analytics: top items, top add-ons, add-to-cart vs order ratio (anonymous counts only, no personal data).
15. Home-screen install prompt for regulars (PWA manifest).

## Part 8 — Suggested build order

| Release | Contents | Needs POS? |
|---|---|---|
| **2.0 — design and POS contract** | Owner decisions (below). Write the exact wire/data contract (extend section 3 into field-level tables like `phase25/08`). Prototype the sheet in `plan/` HTML like Phase 1. | No |
| **2.1 — POS understands options** | POS tolerant parse, live re-pricing, kitchen/counter/bill display, tests. Deployed with nothing sending options. | **Yes (POS repo)** |
| **2.2 — Admin option groups** | Option groups, item attach, draft/publish, Menu check warnings, kill switch. Options published but customers still see old UI (switch off). | No |
| **2.3 — Customer sheet + cart** | Customisation sheet, `lineKey` cart, edit line, revalidation, "same as last time". Switch turned on for staff/test first, then everyone. | No |
| **2.4 — Variants (sizes)** | `replacesBase` groups. | Yes (small) |
| **2.5 — Search and suggestions** | Typo-tolerant search (Part 10.4), cart suggestions (Part 10.2). Order again, table-QR, photos checklist. | No |
| **2.6 — Dietary tags** | Spice / Jain / allergen tags, badges, filters (Part 10.3). | No (POS optional: print allergens on the kitchen card) |
| **2.7 — Cancel or edit before claim** | Customer cancel + edit (Part 10.1). | **Yes (one POS rules branch + Counter filter)** |
| **2.8 — Combos / wait time** | Part 7 items 5 and 10. | Yes |

Testing for 2.1–2.3 reuses the existing recipes in cerebrum: local two-app emulator test (POS emulator with **real rules** + menu emulator), the real-rules Dart order-create check, and cart/revalidation unit tests with mutation checks.

## Part 9 — Decisions needed from the owner

1. **Paid extras and exact prices**: which items get which groups first? (Suggest start with Burgers and Sandwiches only.)
2. **Do variants (sizes) go in 2.4, or should they come first?** If many items have sizes today and are sold as separate items ("Tea small", "Tea large"), variants may matter more than extras.
3. **Should the POS cashier be able to add the same options on manual bills?** (Strongly recommended, otherwise walk-in customers cannot buy extras.)
4. **GST on add-ons**: same rate as the parent item (assumed). Confirm with the accountant if any add-on is taxed differently.
5. **Language**: English only, or English + Hindi option names?
6. **Billing-cafe schedule**: Phase 2.1 means a POS release first, and Phase 25 online payment must price options before it goes live. Which should go first?

---

## Part 10 — Detailed specs for four chosen improvements

These four were picked from Part 7 (items 4, 6, 8, 9). Each is independent of the options work in Parts 2–6, except where noted.

### 10.1 Cancel or edit an order before the cashier claims it

**Problem.** After Place Order the request waits as `PENDING` for up to 3 minutes. If the customer sees a mistake they can only wait for it to expire, or have it made wrongly. Updates on `customerOrderRequests` are cashier/admin only today (`firestore.rules` ~1649), so the customer has no way to change it.

**Behaviour.**
- On the order status page, while status is `PENDING`: two buttons, **Cancel order** and **Edit order**.
- **Cancel**: the request becomes `CANCELLED`. The status page shows "Order cancelled" with a button back to the menu.
- **Edit**: cancel the old request, put its lines back into the cart, go to checkout. Placing it creates a **new** request (new id, new 3-minute life). This avoids a risky "customer edits `lines`" rule: the customer never changes line content, only the status.
- Once the status is `CLAIMED` or later, both buttons disappear and the page says "The café has started your order, please tell the cashier." No customer cancel after claim.

**POS rules change (the "small POS rule").** A new update branch next to the claim branch, roughly:
- `resource.data.status == 'PENDING'`
- `request.resource.data.status == 'CANCELLED'`
- `request.time <= resource.data.expiresAt` (cannot cancel an already expired one)
- only `status` changes (use the file's existing `onlyChanged(['status'])` helper); no sign-in required.

Safety reasoning to confirm in review:
- The request id is random and chosen by the phone, and `get` is already public by id, so the id acts as the secret. Nobody can list requests (`list` stays cashier/admin only).
- Cancel and claim both start from `PENDING`, so whichever write reaches Firestore first wins; the other fails on the rule. The customer app must treat a rejected cancel as "the café already took your order" (re-read the doc and show the real status), never as a generic error. The Counter must likewise handle a claim that loses to a cancel (claim fails, the request leaves the list with a short message).
- Add rules tests for: cancel allowed; cancel after claim denied; cancel after expiry denied; cancel that also changes another field denied; changing `status` to anything other than `CANCELLED` denied.

**POS app changes.**
- The Counter pending list must hide `CANCELLED` (and not count it in the "new request" badge or sound). Check every place that reads `status == 'PENDING'` and the expiry tidy-up job, and make sure `CANCELLED` is treated as terminal.
- The cancel write uses the same REST path with App Check as the create (a `PATCH` with `updateMask=status`). Log failures to Bug Logs with the same no-personal-data rule as order create.

**This app.**
- `order_status_page.dart` (8 states today) gets a ninth: `CANCELLED`.
- New repository method `cancelRequest(id)` with one safe retry like `createRequest` (retry on network drop; treat a 403/409 as "re-read to learn the truth").
- Edit uses `cartProvider.replaceAll` with the old lines (including options after Phase 2.3) and keeps the customer's name, phone, table and order note filled in.
- The order-link banner and saved-last-order logic must forget a cancelled request so the menu stops showing "Your order is waiting".

**Edge cases.** Double-tap Cancel (guard against re-entry; see the re-entrancy test note in cerebrum). Cancel while offline (keep the button, show "no connection, try again"; do not pretend it worked). The request expires on its own while the customer is deciding (hide the buttons, show expired).

### 10.2 Cart suggestions ("Add a drink?")

**Goal.** Raise order value with a relevant one-tap add, without nagging.

**Data.**
- Item field **`suggestItemIds: []`** (max 3, owner picks) on the Item form, e.g. Burger suggests Fries and Cold coffee. Must be added to the `publishMenu()` hand-written item map (see cerebrum).
- Fallback when an item has none: a **section-level pairing** ("Burgers suggest the Drinks section"), then the bestsellers of a section marked "suggestible" (drinks, sides, desserts). The owner can turn suggestions off with one Settings switch (`cartSuggestionsEnabled`, added to `BusinessModel` so a Settings save does not erase it).

**Where it shows.**
- A single row **in the cart / checkout page**, titled "Add a drink?" or "Goes well with your order", with up to 3 small cards (name, price, `+ ADD`). Never a pop-up, and nothing before the customer has added something, so browsing is not interrupted.
- Not shown when the cart is empty, the café is closed, or self-ordering is off.

**Rules.**
- Never suggest something already in the cart, unavailable, sold out, outside its time window, or chef-only while the Chef section is hidden. Reuse `isAvailableAt` and the existing visibility logic.
- If a suggested item has a **required option group** (Part 2), `+ ADD` opens its customisation sheet instead of adding directly.
- Ranking: the owner's explicit list first, then the fallback. Show at most 3. Dismissing the row (X) hides it for that cart.
- Pure function `pickSuggestions(cart, menu, now)` in a Flutter-free file so it is unit tested without UI.

**Measuring.** No analytics store exists. The owner compares average order value before and after. Anonymous counts can come later (Part 7 item 14).

**Edge cases.** A suggestion whose price changes before submit is handled by the existing revalidation. A drink that is already a free option of the burger is not suggested twice.

### 10.3 Dietary, spice and allergen tags

The café is all vegetarian, so there is no veg/non-veg work. Tags cover **spice, Jain and allergens**.

**Fixed vocabulary** (a fixed list keeps filters reliable and translatable; the owner cannot invent free tags):
- Spice level: `mild`, `medium`, `hot` (single choice, optional).
- Diet: `jain`, `vegan`, `contains-egg` (some vegetarians avoid egg), `gluten-free`.
- Contains: `dairy`, `nuts`, `gluten`, `soy`, `sesame`, `mustard`.

**Data.**
- Item fields: `spiceLevel` (string or empty), `dietTags: []`, `allergens: []`, and a boolean **`allergensReviewed`**.
- Options (Part 3) carry the same `allergens`/`dietTags` (Extra cheese adds `dairy`, a multigrain bun adds `gluten`). A cart line's warning uses the item's tags plus its chosen options' tags.
- All fields go into `DraftItemModel` and the `publishMenu()` map (checklist in cerebrum).

**Why `allergensReviewed` matters.** An empty allergen list could mean "no allergens" or "nobody filled it in". Treating empty as safe is dangerous, so:
- The filter "Free from nuts" shows only items with `allergensReviewed == true` and no nuts. Unreviewed items are never shown as safe.
- Item detail shows "Allergen information not available, please ask staff" when not reviewed.
- Everywhere allergens appear there is a short line: "Ingredients can change; if you have a serious allergy, please tell the staff." (wording to agree with the owner, Hindi version if the café goes bilingual).

**Customer UI.**
- Small badges on item cards (spice, Jain) and the full list in the item detail sheet.
- A **Filter** control on the menu: spice level, Jain, and "Free from: nuts / dairy / gluten". It combines with section chips and search. A visible "Filtered: Jain ✕" bar shows while active, so customers do not think the menu is empty.
- A cart line that contains an allergen the customer filtered for shows a warning chip.

**Admin UI.**
- Item form gets a "Diet and allergens" block (chip pickers) and an "I have checked allergens for this item" checkbox.
- Menu check page counts items with `allergensReviewed == false`, so the owner can work through them. Bulk-apply tags to a section with Undo (existing bulk-op pattern).
- Gate the customer-facing filter and badges with `dietFiltersEnabled` in Settings (default off) until the owner has reviewed the main items.

**POS (optional but valuable).** Print allergens/Jain on the kitchen card. Not needed for the first release.

**Edge cases.** Hidden or inactive items must not count in filter results. Tag changes are draft changes (need Publish), so for an urgent allergen correction the owner should mark the item sold out (live) until publish.

### 10.4 Typo-tolerant search

**Today.** `ItemModel.matchesSearch` is a case-insensitive substring match on name, description and ingredients ([item_model.dart:161](../cafe_countryside_menu/lib/features/menu/models/item_model.dart#L161)). "panir", "chay", "burgar" or "cold cofee" find nothing, and Hindi/English variants never match.

**Design (client-side only; the whole menu is already in memory, so no extra Firestore reads).**
1. **Normalise** the query and the item text: lowercase, strip punctuation and accents, collapse spaces, plus a small spelling fold (`ee→i`, `oo→u`, `ph→f`, `w→v`, double letters → single, so "paneer" and "panir" match).
2. **Token match, not whole-string**: split the query into words; every word must match somewhere in name, aliases, description or ingredients. Word order does not matter ("coffee cold").
3. **Typo tolerance**: a query word of 4+ letters may match an item word within edit distance 1 (8+ letters: 2). Shorter words need an exact or prefix match so "tea" does not match "pea".
4. **Prefix match** on the last word, so results appear while typing.
5. **Aliases**: item field **`aliases`** (comma-separated, e.g. "chai, tea, cutting chai, चाय"), editable in the Item form and added to the `publishMenu()` map. Plus a small built-in list for common pairs (chai/tea, paneer/cottage cheese, fries/chips). Devanagari aliases let Hindi-typing customers find items with no transliteration code.
6. **Ranking**: exact name > name starts with > name word > alias > ingredient/description > fuzzy. When a typo was corrected, show "Showing results for 'paneer'".
7. **No results**: suggest the closest section chips or bestsellers instead of a bare "Nothing matches".

**Implementation notes.**
- One Flutter-free file (`search_match.dart`); index the normalised tokens once per menu version, not on every keystroke. Measure on a low-end phone with a 500-item menu.
- Keep `matchesSearch` as the entry point so `search_bar.dart` and the chef-only rule (search with no chip still finds chef-only items, cerebrum 2026-10-19) keep working.
- Hidden or inactive items are not searched; sold-out items still appear greyed.
- Tests: a table of query → expected top result (typos, Hindi alias, word order, 1–2 letter queries, empty query), a mutation check that the edit-distance guard is real, and a speed test with 500 generated items.

**Edge cases.** 1–2 letter queries use prefix-only to avoid noise. Numbers match names only. An alias that equals another item's name must not push that item down (aliases rank below names).
