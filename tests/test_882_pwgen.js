#!/usr/bin/env node
'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');
const { webcrypto } = require('crypto');

const htmlPath = process.env.HOSPITAL_HTML || path.resolve(__dirname, '../Hospital/index.html');
const html = fs.readFileSync(htmlPath, 'utf8');

function extractFn(src, name) {
  const re = new RegExp(`(?:async\\s+)?function\\s+${name}\\s*\\(`);
  const m = re.exec(src);
  if (!m) throw new Error(`Function not found in index.html: ${name}`);
  const start = m.index;
  const braceStart = src.indexOf('{', start);
  let depth = 0, i = braceStart;
  let inSingle = false, inDouble = false, inTpl = false, inLineCmt = false, inBlockCmt = false;
  for (; i < src.length; i++) {
    const ch = src[i], nx = src[i + 1];
    if (inLineCmt) { if (ch === '\n') inLineCmt = false; continue; }
    if (inBlockCmt) { if (ch === '*' && nx === '/') { inBlockCmt = false; i++; } continue; }
    if (inSingle) { if (ch === '\\') { i++; continue; } if (ch === "'") inSingle = false; continue; }
    if (inDouble) { if (ch === '\\') { i++; continue; } if (ch === '"') inDouble = false; continue; }
    if (inTpl) { if (ch === '\\') { i++; continue; } if (ch === '`') inTpl = false; continue; }
    if (ch === '/' && nx === '/') { inLineCmt = true; i++; continue; }
    if (ch === '/' && nx === '*') { inBlockCmt = true; i++; continue; }
    if (ch === "'") { inSingle = true; continue; }
    if (ch === '"') { inDouble = true; continue; }
    if (ch === '`') { inTpl = true; continue; }
    if (ch === '{') depth++;
    else if (ch === '}') {
      depth--;
      if (depth === 0) return src.slice(start, i + 1);
    }
  }
  throw new Error(`Unclosed function body: ${name}`);
}

const fnNames = [
  'validateUsername',
  'selfPwErr',
  'accLoginRpcErr',
  'accGenPw',
  'accSaveLogin',
  'adminCredSave',
  'adminCredApply',
];
const extracted = fnNames.map(n => extractFn(html, n)).join('\n\n');

function makeSandbox(overrides = {}) {
  const logs = { success: [], error: [], warn: [], info: [], badgeUpdates: 0, settingsRenders: 0, accRenders: 0 };
  const sb = {
    console,
    Uint32Array,
    Math: Object.create(Math),
    crypto: webcrypto,
    window: { crypto: webcrypto },
    globalThis: null,
    state: {
      dirty: false,
      authUsers: [],
    },
    currentUser: { id: 'adm-1', email: 'admin@ward.local' },
    currentLocalUser: { id: 'adm-1', username: 'AdminOld', role: 'admin' },
    currentOrgOwnerId: 'adm-1',
    ROLE_LABELS: { admin: 'ผู้ดูแลระบบ', head: 'หัวหน้าหอผู้ป่วย', deputy: 'รองหัวหน้า', nurse: 'พยาบาล' },
    supabaseClient: null,
    document: { getElementById: () => null },
    isAdmin: () => true,
    ensureAdminAccountExists: () => {},
    accOf: nid => (sb.state.authUsers || []).find(u => u.nurseId === nid && u.active !== false && u.role !== 'admin'),
    mEsc: s => String(s || ''),
    showSuccess: (t, m) => logs.success.push({ t, m }),
    showError: (t, m) => logs.error.push({ t, m }),
    showWarn: (t, m) => logs.warn.push({ t, m }),
    showInfo: (t, m) => logs.info.push({ t, m }),
    updateUserBadgeUI: () => { logs.badgeUpdates++; },
    renderSettingsPage: () => { logs.settingsRenders++; },
    renderAccountsPage: () => { logs.accRenders++; },
    ...overrides,
  };
  sb.globalThis = sb;
  vm.createContext(sb);
  vm.runInContext(extracted, sb);
  return { sb, logs };
}

(async () => {
  let passed = 0;
  function pass(id, desc) {
    passed++;
    console.log(`PASS [${id}] ${desc}`);
  }

  // P1, P2, P3, P4: 10,000 generated passwords
  {
    const mathProxy = Object.create(Math);
    mathProxy.random = () => { throw new Error('Math.random must NOT be called'); };
    const { sb } = makeSandbox({ Math: mathProxy });

    const seen = new Set();
    const ambigRe = /[0O1lI]/;
    for (let i = 0; i < 10000; i++) {
      const pw = sb.accGenPw();
      assert.strictEqual(pw.length, 12, `Expected length 12, got ${pw.length} (${pw})`);
      assert.strictEqual(sb.selfPwErr(pw), '', `selfPwErr failed on ${pw}: ${sb.selfPwErr(pw)}`);
      assert.strictEqual(ambigRe.test(pw), false, `Ambiguous char in ${pw}`);
      seen.add(pw);
    }
    pass('P1', 'accGenPw() x 10,000: all length === 12 and selfPwErr() === ""');
    pass('P2', 'accGenPw() x 10,000: zero ambiguous chars (0 O 1 l I)');
    pass('P3', 'accGenPw() x 10,000: zero Math.random calls (stub throws)');
    assert.strictEqual(seen.size, 10000, `Expected 10,000 unique passwords, got ${seen.size}`);
    pass('P4', 'accGenPw() x 10,000: 100% unique (10,000/10,000)');
  }

  // P5: adminCredApply when RPC returns error (adminObj.id='admin', currentUser.id=uuid) -> uses currentUser.id, no success, local state unchanged
  {
    const adminUuid = '88200000-0000-4000-8000-000000000001';
    const adminObj = { id: 'admin', username: 'AdminOld', role: 'admin', active: true };
    let rpcCalled = null;
    const { sb, logs } = makeSandbox({
      state: { dirty: false, authUsers: [adminObj] },
      currentUser: { id: adminUuid, email: 'admin@ward.local' },
      currentLocalUser: { id: adminUuid, username: 'AdminOld', role: 'admin' },
      supabaseClient: {
        auth: { updateUser: async () => ({ error: null }) },
        rpc: async (fn, args) => {
          rpcCalled = { fn, args };
          return { data: null, error: { message: 'username_taken' } };
        },
      },
    });
    await sb.adminCredApply(adminObj, { isConfirmed: true, value: { username: 'TakenUser', password: '' } });
    assert.ok(rpcCalled && rpcCalled.fn === 'acc_update_login', 'Expected rpc("acc_update_login")');
    assert.strictEqual(rpcCalled.args.p_user_id, adminUuid, `Expected p_user_id === currentUser.id (${adminUuid}), got ${rpcCalled.args.p_user_id}`);
    assert.strictEqual(logs.success.length, 0, 'Must NOT show success on RPC error');
    assert.strictEqual(logs.error.length, 1, 'Must show error on RPC failure');
    assert.match(logs.error[0].m, /ถูกใช้งานแล้ว/, `Expected Thai error message, got: ${logs.error[0].m}`);
    assert.strictEqual(adminObj.username, 'AdminOld', 'admin.username must remain unchanged');
    assert.strictEqual(sb.currentLocalUser.username, 'AdminOld', 'currentLocalUser.username must remain unchanged');
    assert.strictEqual(sb.state.dirty, false, 'state.dirty must remain false');
    pass('P5', 'adminCredApply on RPC error (admin.id="admin", currentUser.id=uuid) -> p_user_id===currentUser.id, no success, state unchanged');
  }

  // P6: accSaveLogin when RPC returns username_taken -> Thai message, local state unchanged
  {
    const nurseAcc = { id: 'u-n1', nurseId: 'N1', username: 'nurse_old', role: 'nurse', active: true };
    const dom = {
      acU: { value: 'nurse_taken' },
      acR: { value: 'head' },
    };
    let rpcCalled = null;
    const { sb, logs } = makeSandbox({
      state: { dirty: false, authUsers: [nurseAcc] },
      document: { getElementById: id => dom[id] || null },
      supabaseClient: {
        rpc: async (fn, args) => {
          rpcCalled = { fn, args };
          return { data: null, error: { message: 'username_taken' } };
        },
      },
    });
    await sb.accSaveLogin('N1');
    assert.ok(rpcCalled && rpcCalled.fn === 'acc_update_login', 'Expected rpc("acc_update_login")');
    assert.strictEqual(rpcCalled.args.p_user_id, 'u-n1');
    assert.strictEqual(rpcCalled.args.p_new_username, 'nurse_taken');
    assert.strictEqual(rpcCalled.args.p_role, 'head');
    assert.strictEqual(logs.success.length, 0, 'Must NOT show success on username_taken');
    assert.strictEqual(logs.error.length, 1, 'Must show error on username_taken');
    assert.match(logs.error[0].m, /ถูกใช้งานแล้ว/, `Expected Thai error message, got: ${logs.error[0].m}`);
    assert.strictEqual(nurseAcc.username, 'nurse_old', 'acc.username must remain unchanged');
    assert.strictEqual(nurseAcc.role, 'nurse', 'acc.role must remain unchanged');
    assert.strictEqual(sb.state.dirty, false, 'state.dirty must remain false');
    pass('P6', 'accSaveLogin on RPC username_taken -> Thai error, local state unchanged');
  }

  // P7: adminCredApply success (adminObj.id='admin', currentUser.id=uuid) -> updates admin.username & currentLocalUser.username, shows success once; also blocks when currentUser.id missing
  {
    const adminUuid = '88200000-0000-4000-8000-000000000001';
    const adminObj = { id: 'admin', username: 'AdminOld', role: 'admin', active: true };
    let rpcCalled = null;
    const { sb, logs } = makeSandbox({
      state: { dirty: false, authUsers: [adminObj] },
      currentUser: { id: adminUuid, email: 'admin@ward.local' },
      currentLocalUser: { id: adminUuid, username: 'AdminOld', role: 'admin' },
      supabaseClient: {
        auth: { updateUser: async () => ({ error: null }) },
        rpc: async (fn, args) => {
          rpcCalled = { fn, args };
          return { data: { ok: true, username: args.p_new_username }, error: null };
        },
      },
    });
    await sb.adminCredApply(adminObj, { isConfirmed: true, value: { username: 'AdminNew882', password: '' } });
    assert.ok(rpcCalled && rpcCalled.fn === 'acc_update_login', 'Expected rpc("acc_update_login")');
    assert.strictEqual(rpcCalled.args.p_user_id, adminUuid, 'Expected p_user_id === currentUser.id');
    assert.strictEqual(adminObj.username, 'AdminNew882', 'admin.username must update to AdminNew882');
    assert.strictEqual(sb.currentLocalUser.username, 'AdminNew882', 'currentLocalUser.username must update to AdminNew882');
    assert.strictEqual(logs.success.length, 1, `Expected 1 success call, got ${logs.success.length}`);
    assert.strictEqual(logs.error.length, 0, 'Expected 0 error calls');
    assert.strictEqual(logs.badgeUpdates, 1, 'Expected badge UI updated once');

    // Missing currentUser.id guard -> Thai error, RPC never called
    let rpcCalledNoId = false;
    const adminObj2 = { id: 'admin', username: 'AdminOld', role: 'admin', active: true };
    const { sb: sb2, logs: logs2 } = makeSandbox({
      state: { dirty: false, authUsers: [adminObj2] },
      currentUser: { email: 'admin@ward.local' },
      currentLocalUser: { id: adminUuid, username: 'AdminOld', role: 'admin' },
      supabaseClient: {
        rpc: async () => { rpcCalledNoId = true; return { data: null, error: null }; },
      },
    });
    await sb2.adminCredApply(adminObj2, { isConfirmed: true, value: { username: 'AdminNew882', password: '' } });
    assert.strictEqual(rpcCalledNoId, false, 'RPC must NOT be called when currentUser.id is missing');
    assert.strictEqual(logs2.error.length, 1, 'Expected Thai error when currentUser.id is missing');
    assert.strictEqual(logs2.success.length, 0, 'Must NOT show success when currentUser.id is missing');
    pass('P7', 'adminCredApply success -> admin.username & currentLocalUser.username updated + 1 success (and missing currentUser.id blocked without RPC)');
  }

  console.log(`\nALL ${passed} ROUND .882 PWGEN/LOGIN TESTS PASSED`);
})().catch(err => {
  console.error('FAIL:', err);
  process.exit(1);
});
