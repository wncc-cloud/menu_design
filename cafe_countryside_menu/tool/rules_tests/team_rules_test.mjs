// Rules tests for Phase 1b (plan/phase1b.md): admins (Team), adminRequests,
// adminActivity and menuRecovery.
//
// Run from cafe_countryside_menu/:
//   firebase emulators:exec --only firestore --project demo-menu-rules "node tool/rules_tests/team_rules_test.mjs"
//
// No npm packages: plain fetch against the Firestore emulator's REST API.
//  * `Authorization: Bearer owner` bypasses rules (used only to seed/inspect).
//  * An unsigned JWT acts as a signed-in user (the emulator accepts alg:none).
//  * No Authorization header = anonymous.

const HOST = process.env.FIRESTORE_EMULATOR_HOST;
if (!HOST) {
  console.error('FIRESTORE_EMULATOR_HOST is not set: run via `firebase emulators:exec`.');
  process.exit(2);
}
const PROJECT = process.env.GCLOUD_PROJECT || 'demo-menu-rules';
const DB = `projects/${PROJECT}/databases/(default)/documents`;
const BASE = `http://${HOST}/v1/${DB}`;

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
const jwt = (uid, email = `${uid}@example.com`, verified = true) =>
  `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    iss: `https://securetoken.google.com/${PROJECT}`, aud: PROJECT, sub: uid, user_id: uid, email,
    email_verified: verified,
    firebase: { identities: {}, sign_in_provider: 'google.com' },
  })}.`;

const OWNER_BYPASS = { Authorization: 'Bearer owner' };
const as = (uid, email, verified) => ({ Authorization: `Bearer ${jwt(uid, email, verified)}` });
const ANON = {};

const JIT_EMAIL = 'singh.jitendra1620@gmail.com';

// ---- value helpers ----------------------------------------------------------
const S = (v) => ({ stringValue: String(v) });
const I = (v) => ({ integerValue: String(v) });
const B = (v) => ({ booleanValue: v });
const T = (d) => ({ timestampValue: d.toISOString() });
const L = (...vs) => ({ arrayValue: { values: vs } });
const M = (fields) => ({ mapValue: { fields } });
const daysAgo = (n) => new Date(Date.now() - n * 864e5);

async function commit(headers, writes) {
  const res = await fetch(`http://${HOST}/v1/${DB}:commit`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', ...headers }, body: JSON.stringify({ writes }),
  });
  return res.status;
}
const nowT = (...paths) => paths.map((p) => ({ fieldPath: p, setToServerValue: 'REQUEST_TIME' }));

/** One write: create (precondition exists:false) with REQUEST_TIME fields. */
const create = (path, fields, times = [], { exists = false } = {}) => ({
  update: { name: `${DB}/${path}`, fields },
  ...(times.length ? { updateTransforms: nowT(...times) } : {}),
  ...(exists === false ? { currentDocument: { exists: false } } : {}),
});
/** One write: field-level update of an existing doc. */
const patch = (path, fields, times = []) => ({
  update: { name: `${DB}/${path}`, fields },
  updateMask: { fieldPaths: Object.keys(fields) },
  ...(times.length ? { updateTransforms: nowT(...times) } : {}),
  currentDocument: { exists: true },
});
const del = (path) => ({ delete: `${DB}/${path}` });

const seed = (path, fields) => commit(OWNER_BYPASS, [{ update: { name: `${DB}/${path}`, fields } }]);
const status = async (headers, path) => (await fetch(`${BASE}/${path}`, { headers })).status;

// ---- tiny harness -----------------------------------------------------------
let pass = 0;
const failures = [];
const ok = (name, s) => {
  if (s === 200) { pass++; console.log(`  PASS [ALLOW] ${name}`); }
  else { failures.push(`${name}: expected 200, got ${s}`); console.log(`  FAIL [ALLOW] ${name} (got ${s})`); }
};
const okRead = (name, s) => {
  if (s === 200 || s === 404) { pass++; console.log(`  PASS [ALLOW] ${name} (${s})`); }
  else { failures.push(`${name}: expected 200/404, got ${s}`); console.log(`  FAIL [ALLOW] ${name} (got ${s})`); }
};
const no = (name, s) => {
  if (s === 403 || s === 409) { pass++; console.log(`  PASS [DENY ] ${name} (${s})`); }
  else { failures.push(`${name}: expected 403/409, got ${s}`); console.log(`  FAIL [DENY ] ${name} (got ${s})`); }
};

const adminFields = (uid, over = {}) => {
  const f = {
    uid: S(uid), email: S(`${uid}@example.com`), name: S('New Person'), role: S('staff'), active: B(true),
    linkedBy: S('owner1'), ...over,
  };
  for (const k of Object.keys(f)) if (f[k] === undefined) delete f[k];
  return f;
};
const newAdmin = (headers, uid, over = {}, { deleteRequest = true } = {}) =>
  commit(headers, [
    create(`admins/${uid}`, adminFields(uid, over), ['createdAt', 'linkedAt']),
    ...(deleteRequest ? [del(`adminRequests/${uid}`)] : []),
  ]);

const reqFields = (uid, over = {}) => {
  const f = { uid: S(uid), email: S(`${uid}@example.com`), displayName: S('Some One'), attempts: I(1), ...over };
  for (const k of Object.keys(f)) if (f[k] === undefined) delete f[k];
  return f;
};
const newReq = (headers, uid, over = {}, times = ['firstAt', 'lastAt']) =>
  commit(headers, [create(`adminRequests/${uid}`, reqFields(uid, over), times)]);

const actFields = (uid, over = {}) => {
  const f = {
    actorUid: S(uid), actorName: S('Rahul'), actorEmail: S(`${uid}@example.com`), actorRole: S('staff'),
    action: S('item.availability'), area: S('items'), summary: S('Sold out ON: Masala Chai - LIVE'),
    targetId: S('i1'), targetName: S('Masala Chai'), device: S('Chrome / Windows'), retainDays: I(7),
    schemaVersion: I(1), ...over,
  };
  for (const k of Object.keys(f)) if (f[k] === undefined) delete f[k];
  return f;
};
let actN = 0;
const newAct = (headers, uid, over = {}, times = ['at']) =>
  commit(headers, [create(`adminActivity/a${++actN}`, actFields(uid, over), times)]);

const recFields = (uid, over = {}) => {
  const f = {
    day: S('2026-11-16'), publishedBy: S(uid), publishedByName: S('Anita'), menuVersion: I(7),
    sections: L(M({ id: S('s1'), name: S('Tea') })), items: L(M({ id: S('i1'), name: S('Chai') })),
    sectionCount: I(1), itemCount: I(1), schemaVersion: I(1), ...over,
  };
  for (const k of Object.keys(f)) if (f[k] === undefined) delete f[k];
  return f;
};
let recN = 0;
const newRec = (headers, uid, over = {}, times = ['at']) =>
  commit(headers, [create(`menuRecovery/r${++recN}`, recFields(uid, over), times)]);

async function main() {
  await fetch(`http://${HOST}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });

  const A = (uid, role, active = true, extra = {}) =>
    seed(`admins/${uid}`, { active: B(active), role: S(role), email: S(`${uid}@example.com`), ...extra });
  await A('owner1', 'owner');
  await A('owner2', 'owner');
  await A('mgr1', 'manager');
  await A('staff1', 'staff');
  await A('staff2', 'staff'); // never changed by a test
  await A('off1', 'owner', false);
  await A('odd1', 'staff', true, { legacyNote: S('typed by hand'), name: S('Odd') }); // old doc, extra field, no uid/createdAt
  await A('jit1', 'owner');
  await seed('admins/mgrJ', { active: B(true), role: S('manager'), email: S(JIT_EMAIL) });
  // plain1/plain2 are signed in but NOT admins.

  const OWN = as('owner1');
  const OWN2 = as('owner2');
  const MGR = as('mgr1');
  const STAFF = as('staff1');
  const OFF = as('off1');
  const PLAIN1 = as('plain1');
  const PLAIN2 = as('plain2');
  const JIT = as('jit1', JIT_EMAIL);

  console.log('\n=== 1. admins: reading ===');
  okRead('a person reads their OWN doc (staff)', await status(STAFF, 'admins/staff1'));
  okRead('non-admin reads own (missing) doc, as the app does', await status(PLAIN1, 'admins/plain1'));
  no('staff cannot read another admin doc', await status(STAFF, 'admins/owner1'));
  no('manager cannot read another admin doc', await status(MGR, 'admins/owner1'));
  okRead('owner reads another admin doc', await status(OWN, 'admins/staff1'));
  ok('owner lists all admins', await status(OWN, 'admins'));
  no('manager cannot list admins', await status(MGR, 'admins'));
  no('staff cannot list admins', await status(STAFF, 'admins'));
  no('anonymous cannot list admins', await status(ANON, 'admins'));
  no('inactive owner cannot list admins', await status(OFF, 'admins'));

  console.log('\n=== 2. admins: Link (create) ===');
  await seed('adminRequests/new1', reqFields('new1'));
  await seed('adminRequests/new2', reqFields('new2'));
  await seed('adminRequests/new3', reqFields('new3'));
  await seed('adminRequests/new4', reqFields('new4'));
  await seed('adminRequests/new5', reqFields('new5'));
  await seed('adminRequests/new6', reqFields('new6'));
  await seed('adminRequests/new7', reqFields('new7'));
  await seed('adminRequests/new8', reqFields('new8'));
  no('manager cannot link', await newAdmin(MGR, 'new1'));
  no('staff cannot link', await newAdmin(STAFF, 'new1'));
  no('without deleting the request in the same batch', await newAdmin(OWN, 'new1', {}, { deleteRequest: false }));
  no('email different from the one in the request', await newAdmin(OWN, 'new1', { email: S('evil@example.com') }));
  no('role outside the three', await newAdmin(OWN, 'new1', { role: S('god') }));
  no('role capitalised', await newAdmin(OWN, 'new1', { role: S('Owner') }));
  no('active=false on create', await newAdmin(OWN, 'new1', { active: B(false) }));
  no('extra key on create', await newAdmin(OWN, 'new1', { isRoot: B(true) }));
  no('missing key (linkedBy)', await newAdmin(OWN, 'new1', { linkedBy: undefined }));
  no('linkedBy is somebody else', await newAdmin(OWN, 'new1', { linkedBy: S('owner2') }));
  no('uid field differs from doc id', await newAdmin(OWN, 'new1', { uid: S('other') }));
  no('name too long', await newAdmin(OWN, 'new1', { name: S('x'.repeat(101)) }));
  no('no request exists for this uid', await newAdmin(OWN, 'ghost1'));
  no('createdAt not server time',
    await commit(OWN, [create('admins/new1', { ...adminFields('new1'), createdAt: T(daysAgo(900)) }, ['linkedAt']), del('adminRequests/new1')]));
  no('owner cannot link their own uid', await newAdmin(OWN, 'owner1'));
  ok('owner links new1 as staff (+ request deleted)', await newAdmin(OWN, 'new1'));
  ok('owner links new2 as manager', await newAdmin(OWN, 'new2', { role: S('manager') }));
  ok('owner links new3 as owner', await newAdmin(OWN, 'new3', { role: S('owner') }));
  no('linking an already linked uid fails (create precondition)', await newAdmin(OWN, 'new1'));

  console.log('\n=== 3. admins: change role / turn off ===');
  const upd = (headers, uid, fields, times = ['updatedAt']) => commit(headers, [patch(`admins/${uid}`, fields, times)]);
  ok('owner changes staff1 -> manager', await upd(OWN, 'staff1', { role: S('manager'), updatedBy: S('owner1') }));
  ok('owner turns staff1 off', await upd(OWN, 'staff1', { active: B(false), updatedBy: S('owner1') }));
  ok('owner turns staff1 on', await upd(OWN, 'staff1', { active: B(true), updatedBy: S('owner1') }));
  ok('owner renames staff1', await upd(OWN, 'staff1', { name: S('Rahul K'), updatedBy: S('owner1') }));
  ok('owner edits an OLD doc with extra/missing fields (odd1)', await upd(OWN, 'odd1', { role: S('manager'), updatedBy: S('owner1') }));
  ok('one owner demotes the other owner', await upd(OWN, 'owner2', { role: S('staff'), updatedBy: S('owner1') }));
  no('demoted owner can no longer manage (owner2 is staff now)', await upd(OWN2, 'owner1', { role: S('staff'), updatedBy: S('owner2') }));
  no('owner cannot edit OWN doc (role)', await upd(OWN, 'owner1', { role: S('staff'), updatedBy: S('owner1') }));
  no('owner cannot turn OWN doc off', await upd(OWN, 'owner1', { active: B(false), updatedBy: S('owner1') }));
  no('manager cannot change a role', await upd(MGR, 'staff1', { role: S('owner'), updatedBy: S('mgr1') }));
  no('staff cannot promote self', await upd(STAFF, 'staff1', { role: S('owner'), updatedBy: S('staff1') }));
  no('email cannot be changed', await upd(OWN, 'staff1', { email: S('x@example.com'), updatedBy: S('owner1') }));
  no('uid cannot be changed', await upd(OWN, 'staff1', { uid: S('zzz'), updatedBy: S('owner1') }));
  no('role outside the three', await upd(OWN, 'staff1', { role: S('superuser'), updatedBy: S('owner1') }));
  no('active not a bool', await upd(OWN, 'staff1', { active: S('yes'), updatedBy: S('owner1') }));
  no('updatedBy is somebody else', await upd(OWN, 'staff1', { role: S('staff'), updatedBy: S('owner2') }));

  console.log('\n=== 4. admins: delete ===');
  no('owner cannot delete OWN doc', await commit(OWN, [del('admins/owner1')]));
  no('manager cannot delete', await commit(MGR, [del('admins/odd1')]));
  ok('owner deletes another admin', await commit(OWN, [del('admins/odd1')]));

  console.log('\n=== 5. adminRequests: a stranger leaves a note ===');
  ok('plain1 creates own request', await newReq(PLAIN1, 'plain1'));
  no('second create for the same uid', await newReq(PLAIN1, 'plain1'));
  no('plain2 writes a note for plain1 (id mismatch)', await commit(PLAIN2, [create('adminRequests/plain1', reqFields('plain1'), ['firstAt', 'lastAt'])]));
  no('uid field differs', await newReq(PLAIN2, 'plain2', { uid: S('plain1') }));
  no('email differs from the Google account', await newReq(PLAIN2, 'plain2', { email: S('ceo@example.com') }));
  no('attempts 5 on create', await newReq(PLAIN2, 'plain2', { attempts: I(5) }));
  no('firstAt not server time',
    await commit(PLAIN2, [create('adminRequests/plain2', { ...reqFields('plain2'), firstAt: T(daysAgo(3)) }, ['lastAt'])]));
  no('extra key', await newReq(PLAIN2, 'plain2', { role: S('owner') }));
  no('displayName too long', await newReq(PLAIN2, 'plain2', { displayName: S('x'.repeat(101)) }));
  no('unverified email', await newReq(as('plain2', 'plain2@example.com', false), 'plain2'));
  no('anonymous', await newReq(ANON, 'plain2'));
  no('an existing admin (staff1) cannot create one', await newReq(STAFF, 'staff1'));
  no('a turned-off admin cannot create one', await newReq(OFF, 'off1'));
  ok('plain2 creates without a displayName', await newReq(PLAIN2, 'plain2', { displayName: undefined }));

  console.log('\n=== 6. adminRequests: another try, reading, dismissing ===');
  const again = (headers, uid, fields, times = ['lastAt']) => commit(headers, [patch(`adminRequests/${uid}`, fields, times)]);
  ok('second try: attempts 2 + lastAt', await again(PLAIN1, 'plain1', { attempts: I(2) }));
  no('attempts jumps by 2', await again(PLAIN1, 'plain1', { attempts: I(4) }));
  no('attempts goes down', await again(PLAIN1, 'plain1', { attempts: I(1) }));
  no('email changed on update', await again(PLAIN1, 'plain1', { attempts: I(3), email: S('x@example.com') }));
  no('lastAt not server time', await commit(PLAIN1, [{ ...patch('adminRequests/plain1', { attempts: I(3), lastAt: T(daysAgo(1)) }) }]));
  no('plain2 touches plain1 request', await again(PLAIN2, 'plain1', { attempts: I(3) }));
  await seed('adminRequests/cap1', reqFields('cap1', { attempts: I(999) }));
  no('attempts above 999', await again(as('cap1'), 'cap1', { attempts: I(1000) }));
  ok('owner lists requests', await status(OWN, 'adminRequests'));
  no('plain1 cannot read own request', await status(PLAIN1, 'adminRequests/plain1'));
  no('plain1 cannot list requests', await status(PLAIN1, 'adminRequests'));
  no('manager cannot list requests', await status(MGR, 'adminRequests'));
  no('anonymous cannot list requests', await status(ANON, 'adminRequests'));
  no('plain1 cannot delete own request', await commit(PLAIN1, [del('adminRequests/plain1')]));
  ok('owner dismisses a request', await commit(OWN, [del('adminRequests/plain2')]));

  console.log('\n=== 6b. adminRequests: exactly what the app sends on a repeat try ===');
  // The app first tries a plain set() (a create). On an existing doc that is an UPDATE of
  // firstAt/attempts, which must be refused; it then sends update(lastAt, attempts: increment(1)).
  const reqName = `${DB}/adminRequests/plain1`;
  no('plain set over an existing request is refused (the app then falls back to increment)',
    await commit(PLAIN1, [{ update: { name: reqName, fields: reqFields('plain1', { attempts: I(1) }) }, updateTransforms: nowT('firstAt', 'lastAt') }]));
  ok('update with the increment(1) transform + server lastAt',
    await commit(PLAIN1, [{ update: { name: reqName, fields: {} }, updateMask: { fieldPaths: [] },
      updateTransforms: [...nowT('lastAt'), { fieldPath: 'attempts', increment: I(1) }], currentDocument: { exists: true } }]));
  no('increment by 2 is refused',
    await commit(PLAIN1, [{ update: { name: reqName, fields: {} }, updateMask: { fieldPaths: [] },
      updateTransforms: [...nowT('lastAt'), { fieldPath: 'attempts', increment: I(2) }], currentDocument: { exists: true } }]));

  console.log('\n=== 7. adminActivity: create ===');
  ok('staff writes own row', await newAct(STAFF, 'staff1'));
  ok('manager writes own row', await newAct(MGR, 'mgr1', { actorRole: S('manager') }));
  ok('owner writes own row with 90-day retention', await newAct(OWN, 'owner1', { actorRole: S('owner'), retainDays: I(90), area: S('access') }));
  ok('row without the optional fields', await newAct(STAFF, 'staff1', { targetId: undefined, targetName: undefined, device: undefined, actorName: undefined, actorEmail: undefined }));
  ok('row with clientAt', await newAct(STAFF, 'staff1', { clientAt: T(new Date()) }));
  no('non-admin', await newAct(PLAIN1, 'plain1'));
  no('inactive admin', await newAct(OFF, 'off1', { actorRole: S('owner') }));
  no('anonymous', await newAct(ANON, 'staff1'));
  no('actorUid of somebody else', await newAct(STAFF, 'staff1', { actorUid: S('owner1') }));
  no('at is not server time', await newAct(STAFF, 'staff1', {}, []));
  no('at is a past date', await commit(STAFF, [create('adminActivity/x1', { ...actFields('staff1'), at: T(daysAgo(30)) })]));
  no('retainDays 30', await newAct(STAFF, 'staff1', { retainDays: I(30) }));
  no('retainDays 0', await newAct(STAFF, 'staff1', { retainDays: I(0) }));
  no('retainDays as text', await newAct(STAFF, 'staff1', { retainDays: S('7') }));
  no('extra key', await newAct(STAFF, 'staff1', { isFake: B(true) }));
  no('summary 301 chars', await newAct(STAFF, 'staff1', { summary: S('x'.repeat(301)) }));
  no('actorRole god', await newAct(STAFF, 'staff1', { actorRole: S('god') }));
  no('schemaVersion 2', await newAct(STAFF, 'staff1', { schemaVersion: I(2) }));
  no('missing action', await newAct(STAFF, 'staff1', { action: undefined }));
  no('overwriting an existing row (create precondition)', await commit(STAFF, [create('adminActivity/a1', actFields('staff1'), ['at'])]));
  no('overwriting an existing row with a plain set', await commit(STAFF, [{ update: { name: `${DB}/adminActivity/a1`, fields: { ...actFields('staff1'), at: T(new Date()) } } }]));

  console.log('\n=== 8. adminActivity: read, update, delete ===');
  ok('owner lists history', await status(OWN, 'adminActivity'));
  no('manager cannot list history', await status(MGR, 'adminActivity'));
  no('staff cannot list history', await status(STAFF, 'adminActivity'));
  no('anonymous cannot list history', await status(ANON, 'adminActivity'));
  no('update of a row (even by owner)', await commit(OWN, [patch('adminActivity/a1', { summary: S('rewritten') })]));
  await seed('adminActivity/old8', actFields('staff1', { at: T(daysAgo(8)) }));
  await seed('adminActivity/old6', actFields('staff1', { at: T(daysAgo(6)) }));
  await seed('adminActivity/acc20', actFields('owner1', { at: T(daysAgo(20)), retainDays: I(90), actorRole: S('owner') }));
  await seed('adminActivity/acc100', actFields('owner1', { at: T(daysAgo(100)), retainDays: I(90), actorRole: S('owner') }));
  no('owner cannot delete a FRESH row', await commit(OWN, [del('adminActivity/a1')]));
  no('owner cannot delete a 6-day-old row', await commit(OWN, [del('adminActivity/old6')]));
  no('manager cannot delete an 8-day-old row', await commit(MGR, [del('adminActivity/old8')]));
  no('staff cannot delete an 8-day-old row', await commit(STAFF, [del('adminActivity/old8')]));
  ok('owner deletes an 8-day-old row', await commit(OWN, [del('adminActivity/old8')]));
  no('owner cannot delete a 20-day-old ACCESS row (kept 90 days)', await commit(OWN, [del('adminActivity/acc20')]));
  ok('owner deletes a 100-day-old access row', await commit(OWN, [del('adminActivity/acc100')]));
  no('one fresh row in a batch blocks the whole batch', await commit(OWN, [del('adminActivity/old6'), del('adminActivity/a1')]));

  console.log('\n=== 9. menuRecovery: create ===');
  ok('manager saves a recovery point', await newRec(MGR, 'mgr1'));
  ok('owner saves a recovery point', await newRec(OWN, 'owner1'));
  ok('without publishedByName / menuVersion', await newRec(MGR, 'mgr1', { publishedByName: undefined, menuVersion: undefined }));
  no('staff cannot', await newRec(as('staff2'), 'staff2'));
  no('non-admin cannot', await newRec(PLAIN1, 'plain1'));
  no('anonymous cannot', await newRec(ANON, 'mgr1'));
  no('inactive owner cannot', await newRec(OFF, 'off1'));
  no('publishedBy of somebody else', await newRec(MGR, 'mgr1', { publishedBy: S('owner1') }));
  no('day in the wrong format', await newRec(MGR, 'mgr1', { day: S('16/11/2026') }));
  no('day with extra text', await newRec(MGR, 'mgr1', { day: S('2026-11-16; drop') }));
  no('items not a list', await newRec(MGR, 'mgr1', { items: S('nope') }));
  no('sections not a list', await newRec(MGR, 'mgr1', { sections: I(3) }));
  no('extra key', await newRec(MGR, 'mgr1', { note: S('x') }));
  no('missing itemCount', await newRec(MGR, 'mgr1', { itemCount: undefined }));
  no('at not server time', await newRec(MGR, 'mgr1', {}, []));
  no('schemaVersion 2', await newRec(MGR, 'mgr1', { schemaVersion: I(2) }));
  no('overwrite an existing point', await commit(MGR, [create('menuRecovery/r1', recFields('mgr1'), ['at'])]));

  console.log('\n=== 10. menuRecovery: read, update, delete (only the named owner) ===');
  ok('owner lists recovery points', await status(OWN, 'menuRecovery'));
  no('manager cannot list them', await status(MGR, 'menuRecovery'));
  no('staff cannot list them', await status(STAFF, 'menuRecovery'));
  no('anonymous cannot list them', await status(ANON, 'menuRecovery'));
  no('update of a point (even by owner)', await commit(OWN, [patch('menuRecovery/r1', { itemCount: I(99) })]));
  no('ordinary owner cannot delete', await commit(OWN, [del('menuRecovery/r1')]));
  no('another owner cannot delete', await commit(as('owner2', 'owner2@example.com'), [del('menuRecovery/r1')]));
  no('manager cannot delete', await commit(MGR, [del('menuRecovery/r1')]));
  no('manager with the named email cannot delete (not an owner)', await commit(as('mgrJ', JIT_EMAIL), [del('menuRecovery/r1')]));
  no('named email but UNVERIFIED', await commit(as('jit1', JIT_EMAIL, false), [del('menuRecovery/r1')]));
  no('anonymous cannot delete', await commit(ANON, [del('menuRecovery/r1')]));
  ok('the named owner deletes a point', await commit(JIT, [del('menuRecovery/r1')]));
  ok('named email in other capitals still works', await commit(as('jit1', 'Singh.Jitendra1620@Gmail.com'), [del('menuRecovery/r2')]));
  await A('jit1', 'staff'); // demoted: must lose the power
  no('the named account demoted to staff cannot delete', await commit(JIT, [del('menuRecovery/r3')]));

  console.log('\n=== 11. Old rules unchanged ===');
  ok('admin can still read menuDraft', await status(MGR, 'menuDraft/data') === 404 ? 200 : 0);
  no('anonymous cannot read menuDraft', await status(ANON, 'menuDraft/data'));

  console.log(`\n${pass} passed, ${failures.length} failed`);
  if (failures.length) { console.log(failures.map((f) => ' - ' + f).join('\n')); process.exitCode = 1; }
}

main().catch((e) => { console.error(e); process.exitCode = 2; });
