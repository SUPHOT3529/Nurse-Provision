#!/usr/bin/env node
'use strict';

/**
 * Unit & Negative Test Suite for admin-reset-password.ts (v4.6 — Phase 2 A-11 Active Rule)
 * Usage:
 *   node tests/test_a11_edge.js
 *   EDGE_TS=Reference/admin-reset-password_v4.5.ts node tests/test_a11_edge.js   (MUST fail E1)
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const tsPath = process.env.EDGE_TS || path.resolve(__dirname, '../Nurse-Provision/admin-reset-password.ts');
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
const { createHandler } = sandbox.module.exports;

function makeMockEnv() {
  const ORG1 = 'org-a11-0001';
  const state = {
    updateCalls: 0,
    authUsers: [
      { id: ORG1, email: 'owner@smnc-nurse-schedule-mpuvzkn.app', password: 'pw0' },
      { id: 'u-adm-ok', email: 'adm_ok@smnc-nurse-schedule-mpuvzkn.app', password: 'pw0' },
      { id: 'u-adm-null', email: 'adm_null@smnc-nurse-schedule-mpuvzkn.app', password: 'pw0' },
      { id: 'u-adm-missing', email: 'adm_miss@smnc-nurse-schedule-mpuvzkn.app', password: 'pw0' },
      { id: 'u-adm-false', email: 'adm_false@smnc-nurse-schedule-mpuvzkn.app', password: 'pw0' },
      { id: 'u-nurse-target', email: 'nurse_t@smnc-nurse-schedule-mpuvzkn.app', password: 'pw0' },
    ],
    appUsers: [
      { id: ORG1, org_owner_id: ORG1, username: 'owner', role: 'admin', active: true, pw_must_change: false, pw_admin_set: false },
      { id: 'u-adm-ok', org_owner_id: ORG1, username: 'adm_ok', role: 'admin', active: true, pw_must_change: false, pw_admin_set: false },
      { id: 'u-adm-null', org_owner_id: ORG1, username: 'adm_null', role: 'admin', active: null, pw_must_change: false, pw_admin_set: false },
      { id: 'u-adm-missing', org_owner_id: ORG1, username: 'adm_miss', role: 'admin', pw_must_change: false, pw_admin_set: false },
      { id: 'u-adm-false', org_owner_id: ORG1, username: 'adm_false', role: 'admin', active: false, pw_must_change: false, pw_admin_set: false },
      { id: 'u-nurse-target', org_owner_id: ORG1, username: 'nurse_t', role: 'nurse', active: true, pw_must_change: false, pw_admin_set: false },
    ],
    dir: [
      { username_lower: 'nurse_t', email: 'nurse_t@smnc-nurse-schedule-mpuvzkn.app', org_owner_id: ORG1 },
    ],
    sched: [{ user_id: ORG1 }],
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
      const match = (r) => filters.every(([k, col, val]) => (k === 'eq' ? r[col] === val : k === 'neq' ? r[col] !== val : true));
      if (op === 'update') {
        for (let i = 0; i < rows.length; i++) {
          if (match(rows[i])) rows[i] = { ...rows[i], ...payload };
        }
        return { data: [], error: null };
      }
      if (op === 'upsert') {
        rows.push({ ...payload });
        return { data: payload, error: null };
      }
      if (op === 'delete') {
        return { data: null, error: null };
      }
      const matched = rows.filter(match);
      if (qOpts.head) return { count: matched.length, data: null, error: null };
      if (qOpts.maybeSingle) return { data: matched[0] || null, error: null };
      return { data: matched, error: null };
    };
    const q = {
      select(_c, sOpts) { op = 'select'; if (sOpts) Object.assign(qOpts, sOpts); return q; },
      update(obj) { op = 'update'; payload = obj; return q; },
      upsert(obj) { op = 'upsert'; payload = obj; return exec(); },
      delete() { op = 'delete'; return q; },
      eq(col, val) { filters.push(['eq', col, val]); return q; },
      neq(col, val) { filters.push(['neq', col, val]); return q; },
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
        async updateUserById(id, { password }) {
          state.updateCalls++;
          const u = state.authUsers.find((x) => x.id === id);
          if (!u) return { data: null, error: { message: 'not found' } };
          u.password = password;
          return { data: { user: u }, error: null };
        },
        async createUser({ email, password }) {
          const u = { id: 'u-created-1', email, password };
          state.authUsers.push(u);
          return { data: { user: u }, error: null };
        },
        async getUserById(id) {
          return { data: { user: state.authUsers.find((x) => x.id === id) || null }, error: null };
        },
        async deleteUser() { return { data: {}, error: null }; },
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

  async function call(token, body) {
    const req = new Request('https://mock.supabase.co/functions/v1/admin-reset-password', {
      method: 'POST',
      headers: {
        Origin: 'https://suphot3529.github.io',
        Authorization: 'Bearer ' + token,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(body),
    });
    const res = await handler(req);
    const json = await res.json();
    return { status: res.status, body: json };
  }

  return { state, call };
}

function fail(id, msg) {
  console.error(`A11_EDGE_FAIL ${id}: ${msg}`);
  process.exit(1);
}

async function main() {
  // E1: admin active: null -> reset nurse -> 403 inactive, no updateUserById
  {
    const { state, call } = makeMockEnv();
    const r = await call('u-adm-null', { action: 'reset', targetUserId: 'u-nurse-target', newPassword: 'NewPass!1234' });
    if (r.status !== 403 || !/inactive/i.test(String(r.body.error || '')) || state.updateCalls !== 0) {
      fail('E1', `expected 403 inactive & 0 updateCalls, got status=${r.status} err=${r.body.error} updateCalls=${state.updateCalls}`);
    }
    console.log('PASS [E1] admin active:null rejected 403 inactive');
  }

  // E2: admin missing active key -> reset nurse -> 403 inactive
  {
    const { state, call } = makeMockEnv();
    const r = await call('u-adm-missing', { action: 'reset', targetUserId: 'u-nurse-target', newPassword: 'NewPass!1234' });
    if (r.status !== 403 || !/inactive/i.test(String(r.body.error || '')) || state.updateCalls !== 0) {
      fail('E2', `expected 403 inactive, got status=${r.status} err=${r.body.error}`);
    }
    console.log('PASS [E2] admin missing active key rejected 403 inactive');
  }

  // E3: admin active: false -> create & delete -> 403 inactive both
  {
    const { call } = makeMockEnv();
    const rc = await call('u-adm-false', {
      action: 'create',
      username: 'new_u_a11',
      email: 'new_u_a11@smnc-nurse-schedule-mpuvzkn.app',
      password: 'NewPass!1234',
      role: 'nurse',
    });
    if (rc.status !== 403 || !/inactive/i.test(String(rc.body.error || ''))) {
      fail('E3', `create expected 403 inactive, got status=${rc.status} err=${rc.body.error}`);
    }
    const rd = await call('u-adm-false', { action: 'delete', targetUserId: 'u-nurse-target' });
    if (rd.status !== 403 || !/inactive/i.test(String(rd.body.error || ''))) {
      fail('E3', `delete expected 403 inactive, got status=${rd.status} err=${rd.body.error}`);
    }
    console.log('PASS [E3] admin active:false rejected 403 inactive on create & delete');
  }

  // E4: admin active: true -> reset nurse -> 200 & updateCalls === 1
  {
    const { state, call } = makeMockEnv();
    const r = await call('u-adm-ok', { action: 'reset', targetUserId: 'u-nurse-target', newPassword: 'NewPass!1234' });
    if (r.status !== 200 || !r.body.ok || state.updateCalls !== 1) {
      fail('E4', `expected 200 ok & 1 updateCall, got status=${r.status} body=${JSON.stringify(r.body)} updateCalls=${state.updateCalls}`);
    }
    console.log('PASS [E4] admin active:true reset succeeded 200 (updateCalls=1)');
  }

  console.log('ALL A-11 EDGE CASES PASSED');
}

main().catch((e) => {
  console.error('A11_EDGE_FAIL UNCAUGHT:', e);
  process.exit(1);
});
