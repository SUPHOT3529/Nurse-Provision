#!/usr/bin/env node
'use strict';

/**
 * Unit test for Nurse-Provision/admin-reset-password.ts (v4.4 — Phase 2 F-5 Password Policy)
 * Extends test_reset_pw_881.js: runs all 23 existing cases + v4.4 pw_admin_set / pw_must_change & rollback tests.
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

// Load and transpile admin-reset-password.ts (minimal TS-to-JS strip for Node 18/22)
const tsPath = path.resolve(__dirname, '../Nurse-Provision/admin-reset-password.ts');
let src = fs.readFileSync(tsPath, 'utf8');
src = src
  .replace(/^import\s+.*?;\s*$/gm, 'const createClient = () => { throw new Error("mock required"); };')
  .replace(/export\s+function\s+/g, 'function ')
  .replace(/const\s+ROLE_RANK:\s*Record<string,\s*number>\s*=/g, 'const ROLE_RANK =')
  .replace(/\(callerRole:\s*string(?:\s*\|\s*null\s*\|\s*undefined)?,\s*targetRole:\s*string\s*\|\s*null\s*\|\s*undefined\):\s*boolean/g, '(callerRole, targetRole)')
  .replace(/createHandler\(deps\?:\s*\{[\s\S]*?\}\)/g, 'createHandler(deps)')
  .replace(/\(k:\s*string\)\s*=>/g, '(k) =>')
  .replace(/async\s*\(req:\s*Request\):\s*Promise<Response>\s*=>/g, 'async (req) =>')
  .replace(/\(body:\s*unknown,\s*status\s*=\s*200\)/g, '(body, status = 200)')
  .replace(/let\s+(orgOwnerId|callerRole):\s*string;/g, 'let $1;')
  .replace(/let\s+(existingId|userId):\s*string\s*\|\s*null\s*=/g, 'let $1 =')
  .replace(/\(u:\s*\{[^}]*\}\)\s*=>/g, '(u) =>')
  .replace(/\s+as\s+string\s*\|\s*undefined/g, '')
  .replace(/\s+as\s+string/g, '')
  .replace(/\(e\s+as\s+Error\)/g, 'e')
  .replace(/getEnv\("SUPABASE_URL"\)!/g, 'getEnv("SUPABASE_URL")')
  .replace(/getEnv\("SUPABASE_SERVICE_ROLE_KEY"\)!/g, 'getEnv("SUPABASE_SERVICE_ROLE_KEY")');

src += '\nmodule.exports = { canManage, createHandler };\n';

const sandbox = {
  module: { exports: {} },
  exports: {},
  Response: globalThis.Response,
  Request: globalThis.Request,
  Headers: globalThis.Headers,
  console,
  Deno: undefined,
};
vm.runInNewContext(src, sandbox, { filename: tsPath });
const { canManage, createHandler } = sandbox.module.exports;

// In-memory Supabase mock with update() support + trigger simulation + failure injection
function makeMockEnv(opts = {}) {
  const ORG1 = 'org-1111';
  const ORG2 = 'org-2222';
  const state = {
    authUsers: [
      { id: ORG1, email: 'owner1@org.local', password: 'pw0' },
      { id: 'u-admin2', email: 'admin2@org.local', password: 'pw0' },
      { id: 'u-head1', email: 'head1@org.local', password: 'pw0' },
      { id: 'u-head2', email: 'head2@org.local', password: 'pw0' },
      { id: 'u-deputy1', email: 'deputy1@org.local', password: 'pw0' },
      { id: 'u-nurse1', email: 'nurse1@org.local', password: 'pw0' },
      { id: 'u-inactive', email: 'inactive@org.local', password: 'pw0' },
      { id: 'u-org2-nurse', email: 'org2nurse@org.local', password: 'pw0' },
      { id: 'u-unlinked', email: 'unlinked@external.local', password: 'secret_external_pw' },
      { id: 'u-orphan-dir', email: 'orphan_dir@org.local', password: 'old_orphan_pw' },
    ],
    appUsers: [
      { id: ORG1, org_owner_id: ORG1, username: 'owner1', role: 'admin', active: true, pw_must_change: false, pw_admin_set: false },
      { id: 'u-admin2', org_owner_id: ORG1, username: 'admin2', role: 'admin', active: true, pw_must_change: false, pw_admin_set: false },
      { id: 'u-head1', org_owner_id: ORG1, username: 'head1', role: 'head', active: true, pw_must_change: false, pw_admin_set: false },
      { id: 'u-head2', org_owner_id: ORG1, username: 'head2', role: 'head', active: true, pw_must_change: false, pw_admin_set: false },
      { id: 'u-deputy1', org_owner_id: ORG1, username: 'deputy1', role: 'deputy', active: true, pw_must_change: false, pw_admin_set: false },
      { id: 'u-nurse1', org_owner_id: ORG1, username: 'nurse1', role: 'nurse', active: true, pw_must_change: false, pw_admin_set: false },
      { id: 'u-inactive', org_owner_id: ORG1, username: 'inactive', role: 'admin', active: false, pw_must_change: false, pw_admin_set: false },
      { id: 'u-org2-nurse', org_owner_id: ORG2, username: 'org2nurse', role: 'nurse', active: true, pw_must_change: false, pw_admin_set: false },
    ],
    dir: [
      { username_lower: 'owner1', email: 'owner1@org.local', org_owner_id: ORG1 },
      { username_lower: 'admin2', email: 'admin2@org.local', org_owner_id: ORG1 },
      { username_lower: 'head1', email: 'head1@org.local', org_owner_id: ORG1 },
      { username_lower: 'head2', email: 'head2@org.local', org_owner_id: ORG1 },
      { username_lower: 'deputy1', email: 'deputy1@org.local', org_owner_id: ORG1 },
      { username_lower: 'nurse1', email: 'nurse1@org.local', org_owner_id: ORG1 },
      { username_lower: 'org2nurse', email: 'org2nurse@org.local', org_owner_id: ORG2 },
      { username_lower: 'orphan_dir', email: 'orphan_dir@org.local', org_owner_id: ORG1 },
    ],
    sched: [{ user_id: ORG1 }],
    seq: 1,
    updateUserSnapshots: [],
  };

  function getTable(name) {
    if (name === 'app_users') return state.appUsers;
    if (name === 'username_directory') return state.dir;
    if (name === 'nurse_schedule_data') return state.sched;
    return [];
  }

  function queryBuilder(table) {
    let op = 'select';
    let filters = [];
    let qOpts = {};
    let payload = null;
    const exec = async () => {
      const rows = getTable(table);
      const match = (r) => filters.every(([k, col, val]) => {
        if (k === 'eq') return r[col] === val;
        if (k === 'neq') return r[col] !== val;
        if (k === 'ilike') {
          const esc = String(val).replace(/\\([%_\\])/g, '$1').toLowerCase();
          return String(r[col] || '').toLowerCase() === esc;
        }
        return true;
      });
      if (op === 'upsert') {
        const pk = table === 'username_directory' ? 'username_lower' : 'id';
        const idx = rows.findIndex((r) => r[pk] === payload[pk]);
        if (idx >= 0) rows[idx] = { ...rows[idx], ...payload };
        else rows.push({ ...payload });
        return { data: payload, error: null };
      }
      if (op === 'update') {
        const updated = [];
        for (let i = 0; i < rows.length; i++) {
          if (match(rows[i])) {
            rows[i] = { ...rows[i], ...payload };
            updated.push(rows[i]);
          }
        }
        return { data: updated, error: null };
      }
      if (op === 'delete') {
        const keep = rows.filter((r) => !match(r));
        rows.length = 0;
        rows.push(...keep);
        return { data: null, error: null };
      }
      const matched = rows.filter(match);
      if (qOpts.head) return { count: matched.length, data: null, error: null };
      if (qOpts.maybeSingle) return { data: matched[0] || null, error: null };
      return { data: matched, error: null };
    };
    const q = {
      select(_cols, sOpts) { op = 'select'; if (sOpts) Object.assign(qOpts, sOpts); return q; },
      upsert(obj) { op = 'upsert'; payload = obj; return exec(); },
      update(obj) { op = 'update'; payload = obj; return q; },
      delete() { op = 'delete'; return q; },
      eq(col, val) { filters.push(['eq', col, val]); return q; },
      neq(col, val) { filters.push(['neq', col, val]); return q; },
      ilike(col, val) { filters.push(['ilike', col, val]); return q; },
      limit() { return q; },
      maybeSingle() { qOpts.maybeSingle = true; return exec(); },
      then(res, rej) { return exec().then(res, rej); },
    };
    return q;
  }

  const mockAdmin = {
    auth: {
      async getUser(token) {
        const u = state.authUsers.find((x) => x.id === token);
        if (!u) return { data: { user: null }, error: { message: 'bad token' } };
        return { data: { user: u }, error: null };
      },
      admin: {
        async createUser({ email, password }) {
          if (state.authUsers.some((u) => u.email === email)) {
            return { data: null, error: { message: 'User already registered' } };
          }
          const u = { id: 'u-new-' + (state.seq++), email, password };
          state.authUsers.push(u);
          return { data: { user: u }, error: null };
        },
        async listUsers({ page = 1, perPage = 200 }) {
          const start = (page - 1) * perPage;
          return { data: { users: state.authUsers.slice(start, start + perPage) }, error: null };
        },
        async getUserById(id) {
          const u = state.authUsers.find((x) => x.id === id) || null;
          return { data: { user: u }, error: null };
        },
        async updateUserById(id, { password }) {
          state.updateUserCalls = (state.updateUserCalls || 0) + 1;
          const au = state.appUsers.find((x) => x.id === id) || null;
          state.updateUserSnapshots.push({
            id,
            pw_admin_set: au ? au.pw_admin_set : undefined,
            pw_must_change: au ? au.pw_must_change : undefined,
          });
          if (opts.failUpdateUserById) {
            return { data: null, error: { message: opts.failUpdateUserById } };
          }
          const u = state.authUsers.find((x) => x.id === id);
          if (!u) return { data: null, error: { message: 'not found' } };
          // Simulate DB trigger trg_sec_pw_change_guard
          if (au && au.role !== 'admin') {
            if (au.pw_admin_set) {
              au.pw_admin_set = false;
              au.pw_must_change = true;
            } else if (au.pw_must_change) {
              au.pw_must_change = false;
            } else {
              return { data: null, error: { message: 'pw_change_locked' } };
            }
          }
          u.password = password;
          return { data: { user: u }, error: null };
        },
        async deleteUser(id) {
          const idx = state.authUsers.findIndex((x) => x.id === id);
          if (idx >= 0) state.authUsers.splice(idx, 1);
          return { data: {}, error: null };
        },
      },
    },
    from: queryBuilder,
  };

  const handler = createHandler({
    createClient: () => mockAdmin,
    getEnv: (k) => ({
      ALLOWED_ORIGIN: 'https://suphot3529.github.io',
      SUPABASE_URL: 'https://mock.supabase.co',
      SUPABASE_SERVICE_ROLE_KEY: 'mock_service_key',
    })[k],
  });

  async function call(callerToken, body) {
    const req = new Request('https://mock.supabase.co/functions/v1/admin-reset-password', {
      method: 'POST',
      headers: {
        'Origin': 'https://suphot3529.github.io',
        'Authorization': 'Bearer ' + callerToken,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(body),
    });
    const res = await handler(req);
    const json = await res.json();
    return { status: res.status, body: json };
  }

  return { ORG1, ORG2, state, call };
}

async function run() {
  let passed = 0;
  async function test(name, fn) {
    try {
      await fn();
      passed++;
      console.log(`PASS [${String(passed).padStart(2, '0')}] ${name}`);
    } catch (e) {
      console.error(`FAIL ${name}:`, e.message);
      process.exitCode = 1;
    }
  }

  // Unit checks for canManage (admin-only Addendum F1)
  assert.strictEqual(canManage('admin', 'head'), true);
  assert.strictEqual(canManage('admin', 'deputy'), true);
  assert.strictEqual(canManage('admin', 'nurse'), true);
  assert.strictEqual(canManage('admin', 'admin'), false);
  assert.strictEqual(canManage('head', 'deputy'), false);
  assert.strictEqual(canManage('head', 'nurse'), false);
  assert.strictEqual(canManage('head', 'head'), false);
  assert.strictEqual(canManage('head', 'admin'), false);
  assert.strictEqual(canManage('deputy', 'nurse'), false);
  assert.strictEqual(canManage('nurse', 'nurse'), false);
  assert.strictEqual(canManage(null, 'nurse'), false);

  // ---- Edge Function F1 (Addendum admin-only): 15 required cases ----
  await test('01. admin -> reset nurse = 200', async () => {
    const { call, state } = makeMockEnv();
    const r = await call('u-admin2', { action: 'reset', targetUserId: 'u-nurse1', newPassword: 'newpassword123' });
    assert.strictEqual(r.status, 200);
    assert.strictEqual(r.body.ok, true);
    assert.strictEqual(state.authUsers.find((u) => u.id === 'u-nurse1').password, 'newpassword123');
  });

  await test('02. admin -> reset head = 200', async () => {
    const { call, state } = makeMockEnv();
    const r = await call('u-admin2', { action: 'reset', targetUserId: 'u-head1', newPassword: 'newpassword123' });
    assert.strictEqual(r.status, 200);
    assert.strictEqual(r.body.ok, true);
    assert.strictEqual(state.authUsers.find((u) => u.id === 'u-head1').password, 'newpassword123');
  });

  await test('03. admin -> reset another admin = 403', async () => {
    const { call, ORG1 } = makeMockEnv();
    const r = await call(ORG1, { action: 'reset', targetUserId: 'u-admin2', newPassword: 'newpassword123' });
    assert.strictEqual(r.status, 403);
    assert.match(r.body.error, /insufficient role/i);
  });

  await test('04. admin -> reset self = 403', async () => {
    const { call } = makeMockEnv();
    const r = await call('u-admin2', { action: 'reset', targetUserId: 'u-admin2', newPassword: 'newpassword123' });
    assert.strictEqual(r.status, 403);
    assert.match(r.body.error, /own account/i);
  });

  await test('05. admin -> reset org owner = 403', async () => {
    const { call, ORG1 } = makeMockEnv();
    const r = await call('u-admin2', { action: 'reset', targetUserId: ORG1, newPassword: 'newpassword123' });
    assert.strictEqual(r.status, 403);
    assert.match(r.body.error, /organization owner/i);
  });

  await test('06. head -> reset nurse = 403', async () => {
    const { call } = makeMockEnv();
    const r = await call('u-head1', { action: 'reset', targetUserId: 'u-nurse1', newPassword: 'newpassword123' });
    assert.strictEqual(r.status, 403);
    assert.match(r.body.error, /only ward admin/i);
  });

  await test('07. deputy -> reset nurse = 403', async () => {
    const { call } = makeMockEnv();
    const r = await call('u-deputy1', { action: 'reset', targetUserId: 'u-nurse1', newPassword: 'newpassword123' });
    assert.strictEqual(r.status, 403);
    assert.match(r.body.error, /only ward admin/i);
  });

  await test('08. head -> create role=nurse = 403', async () => {
    const { call } = makeMockEnv();
    const r = await call('u-head1', { action: 'create', username: 'newnurse', email: 'newnurse@org.local', password: 'newpassword123', role: 'nurse' });
    assert.strictEqual(r.status, 403);
    assert.match(r.body.error, /only ward admin/i);
  });

  await test('09. admin -> create role=head = 200', async () => {
    const { call } = makeMockEnv();
    const r = await call('u-admin2', { action: 'create', username: 'newhead', email: 'newhead@org.local', password: 'newpassword123', role: 'head' });
    assert.strictEqual(r.status, 200);
    assert.strictEqual(r.body.ok, true);
    assert.strictEqual(r.body.repaired, false);
  });

  await test('10. admin -> create role=admin = 400 (invalid role)', async () => {
    const { call } = makeMockEnv();
    const r = await call('u-admin2', { action: 'create', username: 'newadm', email: 'newadm@org.local', password: 'newpassword123', role: 'admin' });
    assert.strictEqual(r.status, 400);
    assert.match(r.body.error, /invalid role/i);
  });

  await test('11. admin -> repair existing admin account = 403', async () => {
    const { call, ORG1 } = makeMockEnv();
    const r = await call(ORG1, { action: 'create', username: 'admin2', email: 'admin2@org.local', password: 'hijackpassword', role: 'nurse' });
    assert.strictEqual(r.status, 403);
    assert.match(r.body.error, /insufficient role/i);
  });

  await test('12. head -> delete nurse = 403', async () => {
    const { call } = makeMockEnv();
    const r = await call('u-head1', { action: 'delete', targetUserId: 'u-nurse1' });
    assert.strictEqual(r.status, 403);
    assert.match(r.body.error, /only ward admin/i);
  });

  await test('13. admin -> delete head = 200', async () => {
    const { call, state } = makeMockEnv();
    const r = await call('u-admin2', { action: 'delete', targetUserId: 'u-head1' });
    assert.strictEqual(r.status, 200);
    assert.strictEqual(r.body.ok, true);
    assert.strictEqual(state.appUsers.some((u) => u.id === 'u-head1'), false);
  });

  await test('14. admin -> reset cross-organization = 403', async () => {
    const { call } = makeMockEnv();
    const r = await call('u-admin2', { action: 'reset', targetUserId: 'u-org2-nurse', newPassword: 'newpassword123' });
    assert.strictEqual(r.status, 403);
    assert.match(r.body.error, /not in your organization/i);
  });

  await test('15. inactive caller (role=admin, active=false) = 403', async () => {
    const { call } = makeMockEnv();
    const r = await call('u-inactive', { action: 'reset', targetUserId: 'u-nurse1', newPassword: 'newpassword123' });
    assert.strictEqual(r.status, 403);
    assert.match(r.body.error, /inactive/i);
  });

  // ---- Web-side F1 side-effect tests (real functions extracted from Hospital/index.html) ----
  const htmlPath = [
    process.env.HOSPITAL_HTML,
    path.resolve(__dirname, '../Hospital/index.html'),
    path.resolve(__dirname, '../../work_885/Hospital/index.html'),
    path.resolve(__dirname, '../../work_883/Hospital/index.html'),
    path.resolve(__dirname, '../../Hospital/index.html'),
  ].find((p) => p && fs.existsSync(p));
  if (!htmlPath) throw new Error('Hospital/index.html not found (set HOSPITAL_HTML or extract alongside Hospital/index.html)');
  const htmlText = fs.readFileSync(htmlPath, 'utf8');

  function extractFn(name) {
    const re = new RegExp(`(?:async\\s+)?function\\s+${name}\\s*\\([^)]*\\)\\s*\\{`);
    const m = re.exec(htmlText);
    if (!m) throw new Error('Function not found in Hospital/index.html: ' + name);
    let i = m.index + m[0].length - 1, depth = 0, inStr = null, esc = false;
    for (; i < htmlText.length; i++) {
      const ch = htmlText[i];
      if (inStr) {
        if (esc) { esc = false; continue; }
        if (ch === '\\') { esc = true; continue; }
        if (ch === inStr) inStr = null;
        continue;
      }
      if (ch === "'" || ch === '"' || ch === '`') { inStr = ch; continue; }
      if (ch === '{') depth++;
      else if (ch === '}') { depth--; if (depth === 0) return htmlText.slice(m.index, i + 1); }
    }
    throw new Error('Unclosed function: ' + name);
  }

  const webCode = [
    extractFn('isAdmin'),
    extractFn('revokeAccountById'),
    extractFn('revokeNurseAccounts'),
    extractFn('revokeResultText'),
    extractFn('deleteNurse'),
  ].join('\n\n');

  function makeWebHarness({ role = 'head', nurses = [], authUsers = [], cloudAppUsers = [], fallbackRows = [], edgeOk = false }) {
    const calls = { warn: [], err: [], confirmAct: [], dangerConfirm: [], success: [] };
    const ctx = {
      console,
      currentLocalUser: { role },
      currentUser: { id: 'u-caller' },
      currentOrgOwnerId: 'org-1',
      state: { nurses: [...nurses], authUsers: [...authUsers], schedule: {}, leaves: {}, pinnedShifts: {}, otSchedule: {}, otCover: {}, otRed: {}, requestApplied: {}, autoFill: {}, absence: {}, weeklyOff: {}, dirty: false },
      mEsc: (s) => String(s || ''),
      parseCellKey: (k) => ({ nid: k.split('|')[1] }),
      refreshAllViews: () => {},
      Swal: { fire: () => {}, showLoading: () => {}, close: () => {} },
      showWarn: (t, m) => { calls.warn.push({ t, m }); },
      showError: (t, m) => { calls.err.push({ t, m }); },
      showSuccess: (t, m) => { calls.success.push({ t, m }); },
      dangerConfirm: async (t, m) => { calls.dangerConfirm.push({ t, m }); return { isConfirmed: true }; },
      confirmAct: async (t, m) => { calls.confirmAct.push({ t, m }); return { isConfirmed: true }; },
      invokeAdminFn: async () => edgeOk ? { ok: true } : { ok: false, error: 'forbidden: only ward admin can manage accounts' },
      fetchOrgAppUsers: async () => cloudAppUsers,
      supabaseClient: {
        from: (tbl) => ({
          update: () => ({
            eq: () => ({
              eq: () => ({
                select: async () => ({ data: fallbackRows, error: null }),
              }),
            }),
          }),
          delete: () => ({
            eq: () => ({
              eq: async () => ({ data: [], error: null }),
            }),
          }),
        }),
      },
    };
    vm.createContext(ctx);
    vm.runInContext(webCode, ctx);
    return { ctx, calls };
  }

  await test('W1. head deleteNurse with active account -> blocked with exact Thai warning', async () => {
    const { ctx, calls } = makeWebHarness({
      role: 'head',
      nurses: [{ id: 'N1', name: 'พยาบาล เอ' }],
      authUsers: [{ id: 'u-n1', nurseId: 'N1', username: 'nurse_a', role: 'nurse', active: true }],
    });
    await ctx.deleteNurse('N1');
    assert.strictEqual(ctx.state.nurses.length, 1, 'nurse must NOT be deleted');
    assert.strictEqual(calls.dangerConfirm.length, 0, 'must block before dangerConfirm');
    assert.strictEqual(calls.warn.length, 1);
    assert.strictEqual(calls.warn[0].m, 'พยาบาลคนนี้มีบัญชีเข้าใช้งาน · ให้แอดมินหอผู้ป่วยยกเลิกบัญชีก่อน จึงจะลบรายชื่อได้');
  });

  await test('W2. head deleteNurse without account -> deleted normally', async () => {
    const { ctx, calls } = makeWebHarness({
      role: 'head',
      nurses: [{ id: 'N2', name: 'พยาบาล บี' }],
      authUsers: [],
      cloudAppUsers: [],
    });
    await ctx.deleteNurse('N2');
    assert.strictEqual(ctx.state.nurses.length, 0, 'nurse without account should be deleted');
    assert.strictEqual(calls.success.length, 1);
  });

  await test('W3. revokeAccountById fallback returns 0 rows -> throws (never returns deactivated)', async () => {
    const { ctx } = makeWebHarness({
      role: 'head',
      edgeOk: false,
      fallbackRows: [],
    });
    await assert.rejects(
      () => ctx.revokeAccountById({ id: 'u-n1', username: 'nurse_a', role: 'nurse' }),
      /ไม่มีสิทธิ์ยกเลิกบัญชี/
    );
  });

  await test('W4. head deleteNurse when cloud has active account (stale local cache) -> stops without confirmAct', async () => {
    const { ctx, calls } = makeWebHarness({
      role: 'head',
      nurses: [{ id: 'N3', name: 'พยาบาล ซี' }],
      authUsers: [],
      cloudAppUsers: [{ id: 'u-n3', nurse_id: 'N3', username: 'nurse_c', role: 'nurse', active: true }],
      edgeOk: false,
      fallbackRows: [],
    });
    await ctx.deleteNurse('N3');
    assert.strictEqual(ctx.state.nurses.length, 1, 'nurse must NOT be deleted when revoke fails for non-admin');
    assert.strictEqual(calls.confirmAct.length, 0, 'must NOT show continue-delete confirmAct for non-admin');
    assert.strictEqual(calls.err.length, 1);
    assert.match(calls.err[0].m, /ให้แอดมินหอผู้ป่วยยกเลิกบัญชีก่อน/);
  });

  // ---- Round .881 (A-02a / A-03): 4 required cases ----
  await test('A1. admin create with unlinked Auth email (no app_users & no username_directory) = 409, no updateUserById', async () => {
    const { call, state } = makeMockEnv();
    const r = await call('u-admin2', {
      action: 'create',
      username: 'takeover1',
      email: 'unlinked@external.local',
      password: 'hackpassword123',
      role: 'nurse',
    });
    assert.strictEqual(r.status, 409);
    assert.strictEqual(r.body.error, 'username_taken');
    assert.match(r.body.detail, /unlinked/i);
    assert.strictEqual(state.updateUserCalls || 0, 0, 'must NOT call updateUserById');
    assert.strictEqual(state.authUsers.find((u) => u.id === 'u-unlinked').password, 'secret_external_pw');
  });

  await test('A1b. admin create orphan Auth account that HAS username_directory row in own org = 200 (repaired)', async () => {
    const { call, state } = makeMockEnv();
    const r = await call('u-admin2', {
      action: 'create',
      username: 'orphan_dir',
      email: 'orphan_dir@org.local',
      password: 'repairedpassword123',
      role: 'nurse',
    });
    assert.strictEqual(r.status, 200);
    assert.strictEqual(r.body.ok, true);
    assert.strictEqual(r.body.repaired, true);
    assert.strictEqual(state.authUsers.find((u) => u.id === 'u-orphan-dir').password, 'repairedpassword123');
    assert.strictEqual(state.appUsers.some((u) => u.id === 'u-orphan-dir' && u.role === 'nurse'), true);
  });

  await test('A2. admin create with owner username + new email = 409, username_directory unchanged', async () => {
    const { call, state } = makeMockEnv();
    const before = state.dir.find((d) => d.username_lower === 'owner1').email;
    const r = await call('u-admin2', {
      action: 'create',
      username: 'owner1',
      email: 'hijack_owner@org.local',
      password: 'newpassword123',
      role: 'nurse',
    });
    assert.strictEqual(r.status, 409);
    assert.strictEqual(r.body.error, 'username_taken');
    assert.match(r.body.detail, /another account/i);
    assert.strictEqual(state.dir.find((d) => d.username_lower === 'owner1').email, before);
  });

  await test('A3. admin create with head username + new email = 409, username_directory unchanged', async () => {
    const { call, state } = makeMockEnv();
    const before = state.dir.find((d) => d.username_lower === 'head1').email;
    const r = await call('u-admin2', {
      action: 'create',
      username: 'head1',
      email: 'hijack_head@org.local',
      password: 'newpassword123',
      role: 'nurse',
    });
    assert.strictEqual(r.status, 409);
    assert.strictEqual(r.body.error, 'username_taken');
    assert.match(r.body.detail, /another account/i);
    assert.strictEqual(state.dir.find((d) => d.username_lower === 'head1').email, before);
  });

  // ---- Round .884 (F-5 Password Policy v4.4): 6 new cases ----
  await test('F5-1. reset sets pw_admin_set=true & pw_must_change=true BEFORE updateUserById', async () => {
    const { call, state } = makeMockEnv();
    const r = await call('u-admin2', { action: 'reset', targetUserId: 'u-nurse1', newPassword: 'TempReset!2026' });
    assert.strictEqual(r.status, 200);
    assert.strictEqual(r.body.ok, true);
    assert.strictEqual(state.updateUserSnapshots.length, 1);
    assert.strictEqual(state.updateUserSnapshots[0].pw_admin_set, true, 'pw_admin_set must be true before updateUserById');
    assert.strictEqual(state.updateUserSnapshots[0].pw_must_change, true, 'pw_must_change must be true before updateUserById');
    const row = state.appUsers.find((u) => u.id === 'u-nurse1');
    assert.strictEqual(row.pw_admin_set, false, 'trigger resets pw_admin_set to false');
    assert.strictEqual(row.pw_must_change, true, 'pw_must_change remains true after reset');
  });

  await test('F5-2. reset when updateUserById fails -> rolls back pw_admin_set=false and returns 400', async () => {
    const { call, state } = makeMockEnv({ failUpdateUserById: 'auth service unavailable' });
    const r = await call('u-admin2', { action: 'reset', targetUserId: 'u-nurse1', newPassword: 'TempReset!2026' });
    assert.strictEqual(r.status, 400);
    assert.match(r.body.error, /auth service unavailable/i);
    assert.strictEqual(state.updateUserSnapshots[0].pw_admin_set, true, 'was set true before attempt');
    const row = state.appUsers.find((u) => u.id === 'u-nurse1');
    assert.strictEqual(row.pw_admin_set, false, 'pw_admin_set MUST be rolled back to false on failure');
  });

  await test('F5-3. create (new user) -> app_users upsert sets pw_must_change=true, pw_admin_set=false', async () => {
    const { call, state } = makeMockEnv();
    const r = await call('u-admin2', {
      action: 'create',
      username: 'fresh_nurse',
      email: 'fresh_nurse@org.local',
      password: 'FreshUser!2026',
      role: 'nurse',
    });
    assert.strictEqual(r.status, 200);
    assert.strictEqual(r.body.ok, true);
    assert.strictEqual(r.body.repaired, false);
    const row = state.appUsers.find((u) => u.id === r.body.userId);
    assert.ok(row, 'app_users row created');
    assert.strictEqual(row.pw_must_change, true);
    assert.strictEqual(row.pw_admin_set, false);
  });

  await test('F5-4. create (repair existing app_users row) -> sets pw_admin_set=true BEFORE updateUserById, final pw_must_change=true', async () => {
    const { call, state } = makeMockEnv();
    const r = await call('u-admin2', {
      action: 'create',
      username: 'nurse1',
      email: 'nurse1@org.local',
      password: 'RepairUser!2026',
      role: 'nurse',
    });
    assert.strictEqual(r.status, 200);
    assert.strictEqual(r.body.ok, true);
    assert.strictEqual(r.body.repaired, true);
    assert.strictEqual(state.updateUserSnapshots.length, 1);
    assert.strictEqual(state.updateUserSnapshots[0].pw_admin_set, true, 'pw_admin_set must be true before updateUserById');
    assert.strictEqual(state.updateUserSnapshots[0].pw_must_change, true);
    const row = state.appUsers.find((u) => u.id === 'u-nurse1');
    assert.strictEqual(row.pw_must_change, true);
    assert.strictEqual(row.pw_admin_set, false);
  });

  await test('F5-5. create (repair existing app_users row) when updateUserById fails -> rolls back pw_admin_set=false', async () => {
    const { call, state } = makeMockEnv({ failUpdateUserById: 'boom' });
    const r = await call('u-admin2', {
      action: 'create',
      username: 'nurse1',
      email: 'nurse1@org.local',
      password: 'RepairUser!2026',
      role: 'nurse',
    });
    assert.strictEqual(r.status, 400);
    assert.match(r.body.error, /boom/i);
    assert.strictEqual(state.updateUserSnapshots[0].pw_admin_set, true);
    const row = state.appUsers.find((u) => u.id === 'u-nurse1');
    assert.strictEqual(row.pw_admin_set, false, 'pw_admin_set MUST be rolled back to false on failure');
  });

  await test('F5-6. create (repair orphan with username_directory only) -> final app_users has pw_must_change=true', async () => {
    const { call, state } = makeMockEnv();
    const r = await call('u-admin2', {
      action: 'create',
      username: 'orphan_dir',
      email: 'orphan_dir@org.local',
      password: 'OrphanRepair!2026',
      role: 'nurse',
    });
    assert.strictEqual(r.status, 200);
    assert.strictEqual(r.body.repaired, true);
    const row = state.appUsers.find((u) => u.id === 'u-orphan-dir');
    assert.strictEqual(row.pw_must_change, true);
    assert.strictEqual(row.pw_admin_set, false);
  });

  // ---- Round .885 (F6-3 Rollback restores previous pw_must_change): 4 new cases ----
  await test('F6-3a. reset fails when prev pw_must_change=false -> rollback pw_admin_set=false & pw_must_change=false', async () => {
    const { call, state } = makeMockEnv({ failUpdateUserById: 'auth down' });
    const row = state.appUsers.find((u) => u.id === 'u-nurse1');
    row.pw_must_change = false;
    const r = await call('u-admin2', { action: 'reset', targetUserId: 'u-nurse1', newPassword: 'TempReset!2026' });
    assert.strictEqual(r.status, 400);
    assert.strictEqual(row.pw_admin_set, false);
    assert.strictEqual(row.pw_must_change, false, 'pw_must_change MUST be restored to false');
  });

  await test('F6-3b. reset fails when prev pw_must_change=true -> rollback pw_admin_set=false & pw_must_change=true', async () => {
    const { call, state } = makeMockEnv({ failUpdateUserById: 'auth down' });
    const row = state.appUsers.find((u) => u.id === 'u-nurse1');
    row.pw_must_change = true;
    const r = await call('u-admin2', { action: 'reset', targetUserId: 'u-nurse1', newPassword: 'TempReset!2026' });
    assert.strictEqual(r.status, 400);
    assert.strictEqual(row.pw_admin_set, false);
    assert.strictEqual(row.pw_must_change, true, 'pw_must_change MUST remain true');
  });

  await test('F6-3c. repair fails when prev pw_must_change=false -> rollback pw_admin_set=false & pw_must_change=false', async () => {
    const { call, state } = makeMockEnv({ failUpdateUserById: 'repair boom' });
    const row = state.appUsers.find((u) => u.id === 'u-nurse1');
    row.pw_must_change = false;
    const r = await call('u-admin2', { action: 'create', username: 'nurse1', email: 'nurse1@org.local', password: 'RepairUser!2026', role: 'nurse' });
    assert.strictEqual(r.status, 400);
    assert.strictEqual(row.pw_admin_set, false);
    assert.strictEqual(row.pw_must_change, false, 'pw_must_change MUST be restored to false');
  });

  await test('F6-3d. repair fails when prev pw_must_change=true -> rollback pw_admin_set=false & pw_must_change=true', async () => {
    const { call, state } = makeMockEnv({ failUpdateUserById: 'repair boom' });
    const row = state.appUsers.find((u) => u.id === 'u-nurse1');
    row.pw_must_change = true;
    const r = await call('u-admin2', { action: 'create', username: 'nurse1', email: 'nurse1@org.local', password: 'RepairUser!2026', role: 'nurse' });
    assert.strictEqual(r.status, 400);
    assert.strictEqual(row.pw_admin_set, false);
    assert.strictEqual(row.pw_must_change, true, 'pw_must_change MUST remain true');
  });

  console.log(`\nALL ${passed} F1/A-02a/A-03/F-5/F6-3 EDGE TESTS PASSED`);
}

run();
