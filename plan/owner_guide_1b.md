# Owner guide — Phase 1b: Team & access, Activity history, Menu recovery

Written for: the café owner (no technical knowledge needed). Status: built and tested on the computer, **not live yet**; going live is your decision.

## 1. Letting a new person in (no more console, no more copying codes)

1. Ask the person to open the admin address and press **Sign in with Google**.
2. They see **"Access requested"**. That is all they can do. (They can press **Check again** later, or **Sign out / use another account** if they used the wrong Gmail.)
3. You open **Dashboard → Team & access**. Under **Waiting for access** you see their email, name, how many times they tried and when.
4. Press **Link**, choose what they may do, press **Give access**:
   * **Staff** – only the sold-out switch.
   * **Manager** – edit items, sections and prices, promotions, and Publish. Not settings, not the team.
   * **Owner** – everything, including this page, history and restoring the menu. Give this to very few people.
5. They press **Check again** (or just reload) and they are in.

Not them? Press **Dismiss**. If they try again, they come back to the list. Lots of strangers? **Clear all requests**.

**Two Google accounts?** If someone tries with a personal and a work Gmail, you will see two requests. Link the one you expect and dismiss the other.

## 2. Changing or stopping access

On the same page, under **Team**: change the **role** with the dropdown, or use the **switch** to turn a person **off** (they are locked out at once, even if the page is open) and back **on**. You cannot change your own row, which makes sure the café can never be left with no owner. If two owners change the same person at the same moment, the second one is told and nothing is overwritten.

If the only owner's Google account is ever lost, add the owner again by hand in the Firebase console (a document `admins/<uid>` with `role: owner`, `active: true`), exactly as before.

## 3. Activity history ("who did what, where, when")

**Dashboard → Activity history** (owner only). Newest first, in India time, grouped by day. Each line says what happened, who (name and role), which part of the app, and the device ("Chrome / Windows"). Use the two drop-downs to look at one person or one area.

* **(draft)** = saved but customers do not see it until Publish. **LIVE** = customers see it now (sold-out switch, Publish, promotions, settings).
* Settings lines list which fields changed, never the values.
* It is an **honest trail, not a lock**: it cannot catch someone who deliberately works around the app. Tell your team that their actions are recorded with their name.
* "Where" means the screen and the item. The app cannot know a physical place or an internet address.

**Delete old history:** the red card at the top counts entries older than 7 days (access changes are kept 90 days). Press **Delete**, confirm. The server itself refuses to delete anything newer, whatever the app says. If it says your device clock may be wrong, fix the date and time of the computer.

## 4. Menu recovery (go back to an earlier menu)

Every time the menu is **published**, a copy is saved automatically. **Dashboard → Menu recovery** shows the **last 5 days on which something was published** (a quiet fortnight does not count), with the time and who published.

1. Press **Preview** next to the version you want. **What changes** lists every difference with your draft right now, item by item (for example "Masala Chai ₹55 → ₹40"); **Full menu** shows the whole menu as it was then.
2. Want only some of it? Every line has a check box. **Untick all**, then tick just the change(s) you want (for example one price); the button becomes "Restore 1 selected into draft". Leave everything ticked to restore the whole version.
3. Press the Restore button (the row also has a quick **Restore** button for the whole version).
3. It goes into your **draft**, not live. Check it, then press **Publish** like always. Changed your mind? **Discard** on the Publish bar returns to the live menu.

Good to know: sold-out switches keep their **current** state (restoring Monday's prices does not bring back Monday's sold-out list). Promotions, pop-up and settings are **not** restored, only sections and items. Restored prices are the old prices, even if you raised them on purpose since.

**Deleting old recovery points:** only the main owner account (`singh.jitendra1620@gmail.com`) can. The card "N older recovery points" appears at the bottom of the page for any owner, but only that account gets the **Delete** button, and the server refuses everyone else. Nothing is deleted automatically, so old points simply stay until that account clears them.

## 5. If something looks wrong

* A person says "access denied" although linked: they press **Check again**; if it says **Could not check**, it is their internet.
* A request does not appear: ask them to sign in again; it appears within seconds.
* To stop new requests or history for any reason, an engineer sets `create` to `if false` for that collection in the rules and deploys (kill switch, described next to each rule). The rest of the app is unaffected.

## 6. For whoever deploys (needs your OK each time)

1. Deploy the **rules first** (`firebase deploy --only firestore:rules`), then the app. The old app with the new rules is safe; the new app with the old rules is not (requests and history would silently not be saved).
2. Do not publish until the rules are live: the first Publish after that saves the first recovery point.
