// Seeds the LOCAL emulators (Auth + Firestore) with everything needed to try
// Phase 1b by hand: a full menu, every kind of admin user, strangers with and
// without a waiting request, history rows of every age, and recovery points.
//
// Refuses any non-local host. Run (emulators already running):
//   node tool/seed_local_team.mjs --fs localhost:8091 --auth localhost:9108
//
// Sign in with Google in the app, then pick one of the accounts in the Auth
// emulator's popup (they are listed because this script creates them).

const args = Object.fromEntries(process.argv.slice(2).reduce((a, x, i, all) => {
  if (x.startsWith('--')) a.push([x.slice(2), all[i + 1]]);
  return a;
}, []));
const FS = args.fs || 'localhost:8091';
const AUTH = args.auth || 'localhost:9108';
const PROJECT = args.project || 'why-not-cafe-menu-dev';
for (const h of [FS, AUTH]) {
  if (!/^(localhost|127\.0\.0\.1)(:\d+)?$/.test(h)) {
    console.error(`Refusing non-local host "${h}".`);
    process.exit(2);
  }
}
const DB = `projects/${PROJECT}/databases/(default)/documents`;

// ---- value encoding ---------------------------------------------------------
const ts = (d) => ({ __ts: new Date(d).toISOString() });
function enc(x) {
  if (x === null || x === undefined) return { nullValue: null };
  if (typeof x === 'string') return { stringValue: x };
  if (typeof x === 'boolean') return { booleanValue: x };
  if (typeof x === 'number') return Number.isInteger(x) ? { integerValue: String(x) } : { doubleValue: x };
  if (Array.isArray(x)) return { arrayValue: { values: x.map(enc) } };
  if (x.__ts) return { timestampValue: x.__ts };
  return { mapValue: { fields: Object.fromEntries(Object.entries(x).map(([k, v]) => [k, enc(v)])) } };
}
async function write(path, obj) {
  const res = await fetch(`http://${FS}/v1/${DB}:commit`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer owner' },
    body: JSON.stringify({ writes: [{ update: { name: `${DB}/${path}`, fields: Object.fromEntries(Object.entries(obj).map(([k, v]) => [k, enc(v)])) } }] }),
  });
  if (!res.ok) throw new Error(`write ${path}: ${res.status} ${await res.text()}`);
}

// ---- Auth emulator accounts (Google provider) -----------------------------------
async function account(email, name) {
  const sub = 'g-' + email.replace(/[^a-z0-9]/gi, '');
  const idToken = JSON.stringify({ sub, email, email_verified: true, name });
  const res = await fetch(`http://${AUTH}/identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=demo`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      requestUri: 'http://localhost',
      postBody: `id_token=${encodeURIComponent(idToken)}&providerId=google.com`,
      returnIdpCredential: true,
      returnSecureToken: true,
    }),
  });
  if (!res.ok) throw new Error(`account ${email}: ${res.status} ${await res.text()}`);
  return (await res.json()).localId;
}

const DAY = 864e5;
const now = Date.now();
const ago = (days, hours = 0) => now - days * DAY - hours * 36e5;

// ---- users ---------------------------------------------------------------------
const people = {
  jit: ['singh.jitendra1620@gmail.com', 'Jitendra Singh'],
  priya: ['priya.owner@example.com', 'Priya (second owner)'],
  anita: ['anita.manager@example.com', 'Anita Manager'],
  rahul: ['rahul.staff@example.com', 'Rahul Staff'],
  tablet: ['old.tablet@example.com', 'Old Tablet (turned off)'],
  odd: ['odd.role@example.com', 'Odd Role (typo role)'],
  legacy: ['legacy.manager@example.com', 'Legacy Manager (old doc)'],
  ravi: ['ravi.stranger@example.com', 'Ravi K (waiting, 3 tries)'],
  meera: ['meera.stranger@example.com', 'Meera S (waiting, 1 try)'],
  newbie: ['new.person@example.com', 'New Person (no request yet)'],
};
const uid = {};
for (const [k, [email, name]] of Object.entries(people)) uid[k] = await account(email, name);

const adminDoc = (k, role, over = {}) => ({
  uid: uid[k], email: people[k][0], name: people[k][1].replace(/ \(.*\)$/, ''), role, active: true, createdAt: ts(ago(40)), ...over,
});
await write(`admins/${uid.jit}`, adminDoc('jit', 'owner'));
await write(`admins/${uid.priya}`, adminDoc('priya', 'owner'));
await write(`admins/${uid.anita}`, adminDoc('anita', 'manager', { linkedBy: uid.jit, linkedAt: ts(ago(20)) }));
await write(`admins/${uid.rahul}`, adminDoc('rahul', 'staff', { linkedBy: uid.jit, linkedAt: ts(ago(10)) }));
await write(`admins/${uid.tablet}`, adminDoc('tablet', 'staff', { active: false }));
await write(`admins/${uid.odd}`, adminDoc('odd', 'Owner')); // capital O: treated as Staff by the app
// An OLD-style document: only the four fields people typed by hand (no uid, no createdAt).
await write(`admins/${uid.legacy}`, { email: people.legacy[0], name: 'Legacy Manager', role: 'manager', active: true });

await write(`adminRequests/${uid.ravi}`, { uid: uid.ravi, email: people.ravi[0], displayName: 'Ravi K', firstAt: ts(ago(2)), lastAt: ts(ago(0, 1)), attempts: 3 });
await write(`adminRequests/${uid.meera}`, { uid: uid.meera, email: people.meera[0], displayName: 'Meera S', firstAt: ts(ago(0, 5)), lastAt: ts(ago(0, 5)), attempts: 1 });

// ---- menu ----------------------------------------------------------------------
const secDefs = [
  ['sec-tea', 'Tea & Coffee', true],
  ['sec-snacks', 'Snacks', true],
  ['sec-meals', 'Meals', true],
  ['sec-pizza', 'Pizza & Pasta', true],
  ['sec-dessert', 'Desserts', true],
  ['sec-season', 'Seasonal (hidden)', false],
];
const itemDefs = [
  ['sec-tea', 'Masala Chai', 40, { isBestseller: true }], ['sec-tea', 'Cutting Chai', 25], ['sec-tea', 'Filter Coffee', 60],
  ['sec-tea', 'Cold Coffee', 110, { available: false }], ['sec-tea', 'Green Tea', 50],
  ['sec-snacks', 'Veg Sandwich', 90, { isBestseller: true }], ['sec-snacks', 'Samosa', 20], ['sec-snacks', 'French Fries', 80],
  ['sec-snacks', 'Paneer Tikka', 180, { isChefSpecial: true }], ['sec-snacks', 'Nachos', 140], ['sec-snacks', 'Hidden Snack', 99, { active: false }],
  ['sec-meals', 'Thali', 220, { isBestseller: true }], ['sec-meals', 'Dal Rice', 130], ['sec-meals', 'Paratha Plate', 120],
  ['sec-meals', 'Chole Bhature', 150, { available: false }], ['sec-meals', 'Chef Special Biryani', 260, { isChefSpecial: true, chefOnly: true }],
  ['sec-pizza', 'Margherita', 199], ['sec-pizza', 'Farmhouse', 289, { isBestseller: true }], ['sec-pizza', 'White Sauce Pasta', 220],
  ['sec-pizza', 'Red Sauce Pasta', 210], ['sec-pizza', 'Garlic Bread', 120],
  ['sec-dessert', 'Brownie', 120], ['sec-dessert', 'Gulab Jamun', 70], ['sec-dessert', 'Ice Cream Sundae', 160, { isChefSpecial: true }],
  ['sec-season', 'Pumpkin Latte', 150], ['sec-season', 'Eggnog', 150],
];
const t0 = ts(ago(60));
function build(variant = {}) {
  const sections = secDefs.map(([id, name, active], i) => ({ id, name, icon: '', sortOrder: i, active, businessId: 'default', createdAt: t0, updatedAt: t0 }));
  let items = itemDefs.map(([sectionId, name, price, o = {}], i) => ({
    id: `it-${i}`, sectionId, name, price, description: '', ingredients: '', imageUrl: '', cloudinaryPublicId: '', active: true, isVeg: true,
    isBestseller: false, available: true, availableFrom: '', availableTill: '', requiresKitchen: true, noteAllowed: true,
    isChefSpecial: false, chefOnly: false, sortOrder: i, businessId: 'default', createdAt: t0, updatedAt: t0, ...o,
  }));
  if (variant.priceFactor) items = items.map((it) => ({ ...it, price: Math.round(it.price * variant.priceFactor) }));
  if (variant.drop) items = items.filter((it) => !variant.drop.includes(it.name));
  if (variant.extra) items = [...items, ...variant.extra];
  return { sections, items };
}
const published = ({ sections, items }) => ({
  sections: sections.filter((s) => s.active).map(({ id, name, icon, sortOrder, active }) => ({ id, name, icon, sortOrder, active })),
  items: items
    .filter((i) => i.active && (sections.find((s) => s.id === i.sectionId)?.active || i.sectionId === 'chef-special-only'))
    .map(({ id, sectionId, name, price, description, ingredients, cloudinaryPublicId, isVeg, isBestseller, available, availableFrom, availableTill, requiresKitchen, noteAllowed, isChefSpecial, chefOnly, sortOrder }) =>
      ({ id, sectionId, name, price, description, ingredients, cloudinaryPublicId, isVeg, isBestseller, available, availableFrom, availableTill, requiresKitchen, noteAllowed, isChefSpecial, chefOnly, sortOrder })),
});

const current = build();
const pub = published(current);
await write('menu/current', { schemaVersion: 1, menuVersion: 12, updatedAt: ts(now), publishedBy: uid.anita, ...pub });
await write('menuDraft/data', { ...current, draftUpdatedAt: ts(now), updatedBy: uid.anita, lastPublishedAt: ts(now) });
await write('menu/lastPublishedDraft', { ...current, draftUpdatedAt: ts(now), updatedBy: uid.anita, lastPublishedAt: ts(now) });
await write('businesses/default', {
  businessId: 'default', cafeName: 'Why Not? Cafe Countryside (LOCAL TEST)', phone: '+91 90000 00000', instagram: 'whynotcafe',
  openingHours: '9:00 AM - 11:00 PM', selfOrderEnabled: true, tableNumberEnabled: true, tableNumberRequired: false,
  adminToolsEnabled: true, orderNoteEnabled: true, showBestsellersTab: true, themeColor: '#2E7D32', updatedAt: ts(now),
});

// ---- menu recovery points: 8 change days (3 are older than the last 5) ---------------
// Noon India time (06:30 UTC) of each day; the newest day has two publishes.
const noon = (daysBack, hourUtc = 6, min = 30) => {
  const d = new Date(now - daysBack * DAY);
  d.setUTCHours(hourUtc, min, 0, 0);
  return d.getTime();
};
const variants = [
  [0, 6, 30, { }, 'Anita'],                                   // today, same as live
  [0, 3, 0, { priceFactor: 0.9 }, 'Anita'],                    // today earlier, prices 10% lower
  [1, 6, 30, { drop: ['Eggnog'], extra: [] }, 'Anita'],
  [2, 6, 30, { priceFactor: 0.85 }, 'Rahul'],
  [4, 6, 30, { drop: ['Brownie', 'Gulab Jamun'] }, 'Anita'],
  [5, 6, 30, { priceFactor: 0.8 }, 'Anita'],
  [9, 6, 30, { drop: ['Farmhouse'] }, 'Jitendra'],             // older than the last 5 change days
  [12, 6, 30, { priceFactor: 0.7 }, 'Anita'],
  [20, 6, 30, { priceFactor: 0.6 }, 'Anita'],
];
let n = 0;
for (const [back, h, m, v, who] of variants) {
  const d = build(v);
  await write(`menuRecovery/seed-${String(++n).padStart(2, '0')}`, {
    at: ts(noon(back, h, m)), day: new Date(noon(back, h, m)).toISOString().slice(0, 10), publishedBy: uid.anita, publishedByName: who,
    menuVersion: 12 - n, sections: d.sections, items: d.items, sectionCount: d.sections.length, itemCount: d.items.length, schemaVersion: 1,
  });
}

// ---- activity history of every age -------------------------------------------------
const rows = [
  [0, 0.1, 'rahul', 'staff', 'Rahul Staff', 'items', 'item.availability', 'Sold out: Cold Coffee — LIVE', 7],
  [0, 0.5, 'anita', 'manager', 'Anita Manager', 'menu', 'menu.publish', 'Published the menu (3 changes) — LIVE', 7],
  [0, 0.7, 'anita', 'manager', 'Anita Manager', 'items', 'item.price', 'Changed price of "Masala Chai" ₹35 → ₹40 (draft)', 7],
  [0, 1.2, 'anita', 'manager', 'Anita Manager', 'items', 'item.move', 'Moved 2 items: Samosa, Nachos (draft)', 7],
  [0, 3, 'jit', 'owner', 'Jitendra Singh', 'settings', 'settings.save', 'Changed: openingHours — LIVE', 7],
  [0, 4, 'jit', 'owner', 'Jitendra Singh', 'access', 'access.link', 'Gave legacy.manager@example.com access as Manager', 90],
  [1, 2, 'rahul', 'staff', 'Rahul Staff', 'session', 'session.start', 'Opened the admin panel', 7],
  [1, 5, 'priya', 'owner', 'Priya (second owner)', 'promotions', 'promo.save', 'Saved promotions (2) and pop-up settings — LIVE', 7],
  [2, 1, 'anita', 'manager', 'Anita Manager', 'sections', 'section.add', 'Added section "Desserts" (draft)', 7],
  [3, 1, 'jit', 'owner', 'Jitendra Singh', 'access', 'access.role', 'Anita Manager: Staff → Manager', 90],
  [5, 2, 'rahul', 'staff', 'Rahul Staff', 'items', 'item.availability', 'Back in stock: Thali — LIVE', 7],
  [8, 2, 'anita', 'manager', 'Anita Manager', 'items', 'item.delete', 'Deleted item "Old Special" (draft)', 7],       // deletable (older than 7 days)
  [9, 3, 'rahul', 'staff', 'Rahul Staff', 'items', 'item.availability', 'Sold out: Dal Rice — LIVE', 7],              // deletable
  [11, 3, 'anita', 'manager', 'Anita Manager', 'menu', 'menu.publish', 'Published the menu (9 changes) — LIVE', 7],   // deletable
  [20, 1, 'jit', 'owner', 'Jitendra Singh', 'access', 'access.off', 'Turned access OFF for Old Tablet', 90],          // access: kept until 90 days
  [100, 1, 'jit', 'owner', 'Jitendra Singh', 'access', 'access.link', 'Gave old.person@example.com access as Staff', 90], // deletable (older than 90)
];
let a = 0;
for (const [d, h, who, role, name, area, action, summary, retain] of rows) {
  await write(`adminActivity/seed-${String(++a).padStart(2, '0')}`, {
    at: ts(ago(d, h)), actorUid: uid[who], actorName: name, actorEmail: people[who][0], actorRole: role, action, area, summary,
    device: who === 'rahul' ? 'Chrome / Android' : 'Chrome / Windows', retainDays: retain, schemaVersion: 1,
  });
}

console.log('\nSeeded. Sign in with Google and pick one of these accounts:\n');
const lines = [
  ['jit', 'OWNER, the ONLY one who can delete recovery points'],
  ['priya', 'OWNER (second owner): sees everything, cannot delete recovery points'],
  ['anita', 'MANAGER: edit/publish, no Team/History/Recovery'],
  ['rahul', 'STAFF: sold-out switch only'],
  ['tablet', 'TURNED OFF: "Access turned off"'],
  ['odd', 'role "Owner" (typo): treated as Staff, shown in red on the Team page'],
  ['legacy', 'OLD-style admin doc (no uid/createdAt), manager'],
  ['ravi', 'STRANGER with a waiting request (3 tries) - appears under Waiting for access'],
  ['meera', 'STRANGER with a waiting request (1 try)'],
  ['newbie', 'STRANGER with NO request yet: sign in and watch the request appear'],
];
for (const [k, d] of lines) console.log(`  ${people[k][0].padEnd(34)} ${d}`);
console.log(`\nMenu: ${current.sections.length} sections, ${current.items.length} items. Recovery points: ${variants.length} (8 distinct days, 3 older than the last 5). History rows: ${rows.length}.`);
