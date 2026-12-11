// Fix plan step 12: only owner and manager write the menu (menu/current, its snapshot) and the draft; any
// active admin (staff too) writes the live sold-out list menu/availability, with a fixed shape.
//
// Run from cafe_countryside_menu/:
//   firebase emulators:exec --only firestore --project demo-menu-rules "node tool/rules_tests/menu_prices_rules_test.mjs"

const HOST = process.env.FIRESTORE_EMULATOR_HOST;
if (!HOST) { console.error('Run via `firebase emulators:exec`.'); process.exit(2); }
const PROJECT = process.env.GCLOUD_PROJECT || 'demo-menu-rules';
const DB = `projects/${PROJECT}/databases/(default)/documents`;
const API = `http://${HOST}/v1/projects/${PROJECT}/databases/(default)/documents`;

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
const as = (uid) => ({ Authorization: `Bearer ${b64({ alg: 'none' })}.${b64({
  iss: `https://securetoken.google.com/${PROJECT}`, aud: PROJECT, sub: uid, user_id: uid, email: `${uid}@example.com`,
  firebase: { identities: {}, sign_in_provider: 'google.com' } })}.` });
const OWNER = { Authorization: 'Bearer owner' };
const S = (v) => ({ stringValue: v });
const B = (v) => ({ booleanValue: v });
const N = (v) => ({ integerValue: String(v) });
const L = (...v) => ({ arrayValue: { values: v.map(S) } });

const commit = async (headers, writes) => {
  const res = await fetch(`${API}:commit`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', ...headers }, body: JSON.stringify({ writes }),
  });
  return res.status;
};
const set = (path, fields, transforms = []) => ({
  update: { name: `${DB}/${path}`, fields },
  ...(transforms.length ? { updateTransforms: transforms } : {}),
});
const now = (field) => ({ fieldPath: field, setToServerValue: 'REQUEST_TIME' });

let pass = 0; const bad = [];
const ok = (name, cond, extra = '') => { if (cond) { pass++; console.log(`  PASS ${name}`); } else { bad.push(name); console.log(`  FAIL ${name} ${extra}`); } };
const allow = async (name, st) => ok(`[ALLOW] ${name}`, st === 200, `got ${st}`);
const deny = async (name, st) => ok(`[DENY] ${name}`, st === 403, `got ${st}`);

await fetch(`http://${HOST}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
await commit(OWNER, [
  set('admins/owner1', { active: B(true), role: S('owner') }),
  set('admins/manager1', { active: B(true), role: S('manager') }),
  set('admins/staff1', { active: B(true), role: S('staff') }),
  set('admins/gone1', { active: B(false), role: S('staff') }),
  set('menu/current', { menuVersion: N(1), items: L() }),
  set('menuDraft/data', { items: L() }),
]);

const priceWrite = () => [set('menu/current', { menuVersion: N(2), items: L('cheap') })];
const draftWrite = () => [set('menuDraft/data', { items: L('cheap') })];
const soldOut = (uid, list = ['a'], extra = {}) =>
  [set('menu/availability', { soldOut: L(...list), updatedBy: S(uid), ...extra }, [now('updatedAt')])];

console.log('\n=== the menu (prices) and the draft ===');
await deny('staff: write menu/current', await commit(as('staff1'), priceWrite()));
await deny('staff: write the draft', await commit(as('staff1'), draftWrite()));
await deny('staff: write the last-published snapshot', await commit(as('staff1'), [set('menu/lastPublishedDraft', { items: L() })]));
await allow('owner: write menu/current', await commit(as('owner1'), priceWrite()));
await allow('manager: write menu/current', await commit(as('manager1'), priceWrite()));
await allow('manager: write the draft', await commit(as('manager1'), draftWrite()));

console.log('\n=== the live sold-out list ===');
await allow('staff: mark an item sold out', await commit(as('staff1'), soldOut('staff1')));
await allow('staff: clear the list', await commit(as('staff1'), soldOut('staff1', [])));
await allow('owner: mark an item sold out', await commit(as('owner1'), soldOut('owner1', ['a', 'b'])));
await deny('staff: updatedBy someone else', await commit(as('staff1'), soldOut('owner1')));
await deny('staff: an extra field (a price)', await commit(as('staff1'), soldOut('staff1', ['a'], { price: N(1) })));
await deny('staff: soldOut not a list', await commit(as('staff1'),
  [set('menu/availability', { soldOut: S('a'), updatedBy: S('staff1') }, [now('updatedAt')])]));
await deny('staff: a list longer than 1500', await commit(as('staff1'),
  soldOut('staff1', Array.from({ length: 1501 }, (_, i) => `i${i}`))));
await deny('staff: without the server time', await commit(as('staff1'),
  [set('menu/availability', { soldOut: L('a'), updatedBy: S('staff1'), updatedAt: { timestampValue: '2026-01-01T00:00:00Z' } })]));
await deny('a disabled admin', await commit(as('gone1'), soldOut('gone1')));
await deny('signed in, not an admin', await commit(as('plain1'), soldOut('plain1')));
await deny('anonymous', await commit({}, soldOut('x')));
await deny('staff: delete the list', await commit(as('staff1'), [{ delete: `${DB}/menu/availability` }]));
{
  const res = await fetch(`${API}/menu/availability`);
  ok('[ALLOW] anyone can read the sold-out list', res.status === 200, `got ${res.status}`);
}

console.log(`\n${pass} passed, ${bad.length} failed`);
process.exit(bad.length ? 1 : 0);
