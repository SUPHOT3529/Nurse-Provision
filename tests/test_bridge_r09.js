#!/usr/bin/env node
/**
 * Unit & Negative Bug-Catching Test Suite for gdrive_bridge.gs v2.5 — R-09 Vault Sync & Reconcile
 * All IDs, emails, tokens, and URLs below are strictly synthetic test fixtures (no real secrets).
 *
 * Usage:
 *   node tests/test_bridge_r09.js              -> runs T1-T10 against AppsScript/gdrive_bridge.gs
 *   node tests/test_bridge_r09.js --negative   -> runs T1 against GDRIVE_BRIDGE_GS_OLD (Reference/gdrive_bridge_v2.4.gs);
 *                                                 MUST exit non-zero and print "R09_FAIL T1"
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

// Strictly synthetic fixtures (public repo safe)
const VALID_TOKEN = 'A'.repeat(40);
const MOCK_EMAIL = 'head.mock@example.local';
const MOCK_ROOT_ID = 'fake_root_folder_001';
const MOCK_OTHER_ID = 'fake_other_folder_999';
const MOCK_ORG_ID = '00000000-0000-4000-8000-000000000001';
const MOCK_FAKE_ORG_ID = '00000000-0000-4000-8000-999999999999';
const MOCK_WARD = 'หอผู้ป่วยอายุรกรรมชาย';
const MOCK_SB_URL = 'https://mock-project.supabase.local';
const MOCK_SB_KEY = 'mock_service_role_key_not_real_000000000000';

function makeIter(arr) {
  let i = 0;
  return { hasNext: () => i < arr.length, next: () => arr[i++] };
}

function makeMockFile(id, name, parents = [], opts = {}) {
  const mutations = [];
  const f = {
    _id: id,
    _name: name,
    _parents: [...parents],
    _trashed: !!opts.trashed,
    _desc: opts.desc || 'initial-desc',
    _mutations: mutations,
    getId: () => f._id,
    getName: () => f._name,
    setName: (n) => { mutations.push('setName'); f._name = String(n); },
    getMimeType: () => 'application/pdf',
    getSize: () => 1234,
    getUrl: () => 'https://drive.example.local/file/d/' + f._id + '/view',
    getLastUpdated: () => new Date('2026-12-16T00:00:00Z'),
    isTrashed: () => f._trashed,
    setTrashed: (v) => { mutations.push('setTrashed'); f._trashed = !!v; },
    getDescription: () => f._desc,
    setDescription: (d) => { f._desc = String(d || ''); },
    getSharingAccess: () => 'PRIVATE',
    setSharing: () => { mutations.push('setSharing'); },
    setShareableByEditors: () => {},
    addEditor: () => {},
    removeEditor: () => {},
    getEditors: () => [],
    getOwner: () => ({ getEmail: () => MOCK_EMAIL }),
    getParents: () => makeIter(f._parents),
    moveTo: (target) => { mutations.push('moveTo'); f._parents = [target]; },
  };
  return f;
}

function makeMockFolder(id, name, parents = []) {
  const folder = {
    _id: id,
    _name: name,
    _parents: [...parents],
    _files: [],
    _folders: [],
    getId: () => folder._id,
    getName: () => folder._name,
    isTrashed: () => false,
    getParents: () => makeIter(folder._parents),
    getFiles: () => makeIter(folder._files),
    getFilesByName: (n) => makeIter(folder._files.filter((x) => !x.isTrashed() && x.getName() === n)),
    getFolders: () => makeIter(folder._folders),
    getFoldersByName: (n) => makeIter(folder._folders.filter((x) => x.getName() === n)),
  };
  return folder;
}

function buildHarness(gsCode, opts = {}) {
  const propsMap = Object.assign(
    {
      SECRET_TOKEN: VALID_TOKEN,
      ALLOWED_EMAIL: MOCK_EMAIL,
      ROOT_FOLDER_ID: MOCK_ROOT_ID,
      ORG_OWNER_ID: MOCK_ORG_ID,
      WARD_NAME: MOCK_WARD,
      SUPABASE_URL: MOCK_SB_URL,
      SUPABASE_SERVICE_KEY: MOCK_SB_KEY,
    },
    opts.props || {}
  );

  const myDriveRoot = makeMockFolder('my_drive_root', 'My Drive');
  const rootFolder = makeMockFolder(MOCK_ROOT_ID, 'WardRoot', [myDriveRoot]);
  const rootKpi = makeMockFolder('root_kpi', 'KPI', [rootFolder]);
  const rootKpiYm = makeMockFolder('root_kpi_ym', '2569-12', [rootKpi]);
  const rootKpiDeep = makeMockFolder('root_kpi_deep', 'archive_sub', [rootKpiYm]);
  rootKpiYm._folders.push(rootKpiDeep);
  rootKpi._folders.push(rootKpiYm);
  rootFolder._folders.push(rootKpi);

  const rootSched = makeMockFolder('root_sched', 'ตารางเวร', [rootFolder]);
  rootFolder._folders.push(rootSched);

  const otherFolder = makeMockFolder(MOCK_OTHER_ID, 'OutsideFolder', [myDriveRoot]);

  // Fixture files A..F
  const fileA = makeMockFile('file_A_active', 'kpi_A.pdf', [rootKpi]);
  const fileB = makeMockFile('file_B_trashed', 'kpi_B_trashed.pdf', [rootKpi], { trashed: true });
  const fileD = makeMockFile('file_D_outside', 'outside_D.pdf', [otherFolder]);
  const fileE = makeMockFile('file_E_deep3', 'deep_E.pdf', [rootKpiDeep]);
  rootKpi._files.push(fileA, fileB);
  rootKpiDeep._files.push(fileE);
  otherFolder._files.push(fileD);

  // Extra files for T4 (truncation) or T8 (>50 outOfScope)
  const extraFiles = [];
  if (opts.extraInRoot) {
    for (let i = 0; i < opts.extraInRoot; i++) {
      const ef = makeMockFile(`file_extra_${i}`, `extra_${i}.pdf`, [rootKpi]);
      rootKpi._files.push(ef);
      extraFiles.push(ef);
    }
  }
  const extraOutside = [];
  if (opts.extraOutside) {
    for (let i = 0; i < opts.extraOutside; i++) {
      const of = makeMockFile(`file_oos_${i}`, `oos_${i}.pdf`, [otherFolder]);
      otherFolder._files.push(of);
      extraOutside.push(of);
    }
  }

  const allMockFiles = [fileA, fileB, fileD, fileE, ...extraFiles, ...extraOutside];
  const fileById = {};
  for (const f of allMockFiles) fileById[f.getId()] = f;

  const defaultDbRows = [
    { drive_file_id: 'file_A_active', filename: 'kpi_A.pdf', category: 'KPI' },
    { drive_file_id: 'file_B_trashed', filename: 'kpi_B_trashed.pdf', category: 'KPI' },
    { drive_file_id: 'file_C_gone', filename: 'kpi_C_gone.pdf', category: 'KPI' },
    { drive_file_id: 'file_D_outside', filename: 'outside_D.pdf', category: 'KPI' },
    { drive_file_id: 'file_E_deep3', filename: 'deep_E.pdf', category: 'KPI' },
    { drive_file_id: 'file_F_error', filename: 'kpi_F_error.pdf', category: 'KPI' },
    { drive_file_id: 'file_G_othercat_gone', filename: 'sched_G_gone.pdf', category: 'ตารางเวร' },
  ];
  for (const of of extraOutside) {
    defaultDbRows.push({ drive_file_id: of.getId(), filename: of.getName(), category: 'KPI' });
  }
  const dbRows = opts.dbRows || defaultDbRows;

  const fetchCalls = [];
  const sandbox = {
    PropertiesService: {
      getScriptProperties: () => ({
        getProperty: (k) => (k in propsMap ? propsMap[k] : null),
      }),
    },
    Session: {
      getActiveUser: () => ({ getEmail: () => propsMap.ALLOWED_EMAIL || '' }),
    },
    DriveApp: {
      Access: { PRIVATE: 'PRIVATE', ANYONE_WITH_LINK: 'ANYONE_WITH_LINK', ANYONE: 'ANYONE' },
      Permission: { NONE: 'NONE', VIEW: 'VIEW', EDIT: 'EDIT' },
      getFolderById: (id) => {
        if (id === MOCK_ROOT_ID) return rootFolder;
        if (id === MOCK_OTHER_ID) return otherFolder;
        throw new Error('Folder not found: ' + id);
      },
      getFileById: (id) => {
        if (id === 'file_C_gone' || id === 'file_G_othercat_gone') {
          throw new Error('No item with the given ID could be found, or you do not have permission to access it.');
        }
        if (id === 'file_F_error') {
          throw new Error('Service error: Drive temporary failure');
        }
        if (!fileById[id]) throw new Error('No item with the given ID: ' + id);
        return fileById[id];
      },
    },
    UrlFetchApp: {
      fetch: (url, params) => {
        const method = String((params && params.method) || 'get').toLowerCase();
        fetchCalls.push({ url, method, params });
        if (method === 'get' && url.includes('/rest/v1/ward_files')) {
          if (opts.getStatusCode && opts.getStatusCode !== 200) {
            return { getResponseCode: () => opts.getStatusCode, getContentText: () => '{"message":"mock error"}' };
          }
          const catMatch = url.match(/[?&]category=eq\.([^&]+)/);
          const filterCat = catMatch ? decodeURIComponent(catMatch[1]) : null;
          const filtered = filterCat ? dbRows.filter((r) => r.category === filterCat) : dbRows;
          return { getResponseCode: () => 200, getContentText: () => JSON.stringify(filtered) };
        }
        return { getResponseCode: () => 200, getContentText: () => '[]' };
      },
    },
    ContentService: {
      MimeType: { JSON: 'application/json' },
      createTextOutput: (txt) => ({ _text: txt, setMimeType: () => ({ _text: txt }) }),
    },
    Logger: { log: () => {} },
  };

  vm.createContext(sandbox);
  vm.runInContext(gsCode, sandbox);

  return {
    sandbox,
    allMockFiles,
    fetchCalls,
    post: (payload) => JSON.parse(sandbox.doPost({ postData: { contents: JSON.stringify(payload) } })._text),
  };
}

function getPatchIds(fetchCalls) {
  return fetchCalls
    .filter((c) => c.method === 'patch' && c.url.includes('/rest/v1/ward_files'))
    .map((c) => {
      const m = c.url.match(/drive_file_id=eq\.([^&]+)/);
      return m ? decodeURIComponent(m[1]) : '';
    });
}

function runT1(gsCode) {
  // Base 6 rows A..F only
  const baseRows = [
    { drive_file_id: 'file_A_active', filename: 'kpi_A.pdf', category: 'KPI' },
    { drive_file_id: 'file_B_trashed', filename: 'kpi_B_trashed.pdf', category: 'KPI' },
    { drive_file_id: 'file_C_gone', filename: 'kpi_C_gone.pdf', category: 'KPI' },
    { drive_file_id: 'file_D_outside', filename: 'outside_D.pdf', category: 'KPI' },
    { drive_file_id: 'file_E_deep3', filename: 'deep_E.pdf', category: 'KPI' },
    { drive_file_id: 'file_F_error', filename: 'kpi_F_error.pdf', category: 'KPI' },
  ];
  const env = buildHarness(gsCode, { dbRows: baseRows });
  const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'list' });
  assert.strictEqual(res.ok, true);
  assert(res.reconciled, 'missing reconciled object in list response');
  const patchedIds = getPatchIds(env.fetchCalls).sort();
  assert.deepStrictEqual(patchedIds, ['file_B_trashed', 'file_C_gone', 'file_D_outside'], `expected PATCH only B,C,D; got ${JSON.stringify(patchedIds)}`);
  assert.strictEqual(res.reconciled.removed, 3, `expected removed=3, got ${res.reconciled.removed}`);
  assert.strictEqual(res.reconciled.gone, 1);
  assert.strictEqual(res.reconciled.trashed, 1);
  assert.strictEqual(res.reconciled.outOfScope, 1);
  for (const c of env.fetchCalls.filter((x) => x.method === 'patch')) {
    const body = JSON.parse(c.params.payload);
    assert(body.deleted_at, 'PATCH must set deleted_at');
    assert.strictEqual(body.updated_by, 'drive-sync', 'PATCH must set updated_by=drive-sync');
  }
  return { env, res };
}

function runAllCases(gsCode) {
  const cases = [
    [
      'T1: list all categories -> PATCH deleted_at only B, C, D; removed=3',
      () => { runT1(gsCode); },
    ],
    [
      'T2: rows E (deep in root) and F (service error) -> not patched; kept=1, errors=1',
      () => {
        const { env, res } = runT1(gsCode);
        const patchedIds = getPatchIds(env.fetchCalls);
        assert(!patchedIds.includes('file_E_deep3'), 'E must not be patched');
        assert(!patchedIds.includes('file_F_error'), 'F must not be patched');
        assert.strictEqual(res.reconciled.kept, 1, `expected kept=1, got ${res.reconciled.kept}`);
        assert.strictEqual(res.reconciled.errors, 1, `expected errors=1, got ${res.reconciled.errors}`);
      },
    ],
    [
      'T3: zero Drive mutations (setTrashed/moveTo/setName/setSharing) on all mock files',
      () => {
        const { env } = runT1(gsCode);
        for (const f of env.allMockFiles) {
          assert.strictEqual(f._mutations.length, 0, `file ${f.getId()} mutated: ${JSON.stringify(f._mutations)}`);
        }
      },
    ],
    [
      'T4: items.length >= limit -> PATCH 0 times & warning:list_truncated',
      () => {
        const env = buildHarness(gsCode, { extraInRoot: 12 });
        const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'list', limit: 10 });
        assert.strictEqual(res.ok, true);
        assert.strictEqual(res.warning, 'list_truncated', `expected list_truncated, got ${res.warning}`);
        assert.strictEqual(res.reconciled, undefined, 'must skip reconcile when truncated');
        assert.strictEqual(getPatchIds(env.fetchCalls).length, 0, 'PATCH must be 0 when truncated');
      },
    ],
    [
      'T5: category:KPI -> GET URL has category=eq.KPI & other category untouched',
      () => {
        const env = buildHarness(gsCode);
        const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'list', category: 'KPI' });
        assert.strictEqual(res.ok, true);
        const getCall = env.fetchCalls.find((c) => c.method === 'get' && c.url.includes('/rest/v1/ward_files'));
        assert(getCall, 'expected GET to /rest/v1/ward_files');
        assert(getCall.url.includes('category=eq.KPI'), `GET URL missing category=eq.KPI: ${getCall.url}`);
        const patchedIds = getPatchIds(env.fetchCalls);
        assert(!patchedIds.includes('file_G_othercat_gone'), 'other category row must not be touched');
      },
    ],
    [
      'T6: ORG_OWNER_ID empty -> UrlFetchApp.fetch called 0 times & warning:org_not_configured',
      () => {
        const env = buildHarness(gsCode, { props: { ORG_OWNER_ID: '' } });
        const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'list' });
        assert.strictEqual(res.ok, true);
        assert.strictEqual(res.warning, 'org_not_configured');
        assert.strictEqual(env.fetchCalls.length, 0, `expected 0 UrlFetch calls, got ${env.fetchCalls.length}`);
      },
    ],
    [
      'T7: list upsert payload -> every record has ward=WARD_NAME, no note key, identical key sets',
      () => {
        const env = buildHarness(gsCode, { extraInRoot: 2 });
        const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'list' });
        assert.strictEqual(res.ok, true);
        const postCall = env.fetchCalls.find((c) => c.method === 'post' && c.url.includes('/rest/v1/ward_files'));
        assert(postCall, 'expected POST upsert to /rest/v1/ward_files');
        const records = JSON.parse(postCall.params.payload);
        assert(records.length >= 2, 'expected >= 2 upserted records');
        const refKeys = Object.keys(records[0]).sort();
        for (const r of records) {
          assert.strictEqual(r.ward, MOCK_WARD, `expected ward=${MOCK_WARD}, got ${r.ward}`);
          assert.strictEqual('note' in r, false, 'upsert record must NOT have note key');
          assert.deepStrictEqual(Object.keys(r).sort(), refKeys, 'all records must have identical keys');
        }
      },
    ],
    [
      'T8: outOfScopeFiles -> only {name}, no id/url of D, capped at <= 50',
      () => {
        const env = buildHarness(gsCode, { extraOutside: 55 });
        const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'list' });
        assert.strictEqual(res.ok, true);
        assert(Array.isArray(res.outOfScopeFiles), 'outOfScopeFiles must be array');
        assert(res.outOfScopeFiles.length > 0 && res.outOfScopeFiles.length <= 50, `expected 1..50, got ${res.outOfScopeFiles.length}`);
        for (const item of res.outOfScopeFiles) {
          assert.deepStrictEqual(Object.keys(item), ['name'], `only name key allowed, got ${JSON.stringify(item)}`);
        }
        const raw = JSON.stringify(res.outOfScopeFiles);
        assert(!raw.includes('file_D_outside'), 'must not leak id of D');
        assert(!raw.includes('drive.example.local'), 'must not leak url of D');
      },
    ],
    [
      'T9: fake orgOwnerId in list request -> GET & PATCH URLs use ORG_OWNER_ID from properties only',
      () => {
        const env = buildHarness(gsCode);
        const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'list', orgOwnerId: MOCK_FAKE_ORG_ID });
        assert.strictEqual(res.ok, true);
        const recCalls = env.fetchCalls.filter((c) => c.method === 'get' || c.method === 'patch');
        assert(recCalls.length >= 4, 'expected GET + PATCH calls in reconcile');
        for (const c of recCalls) {
          assert(c.url.includes(MOCK_ORG_ID), `URL must use ORG_OWNER_ID: ${c.url}`);
          assert(!c.url.includes(MOCK_FAKE_ORG_ID), `URL must NOT use fake orgOwnerId: ${c.url}`);
        }
      },
    ],
    [
      'T10: ping -> version:2.8',
      () => {
        const env = buildHarness(gsCode);
        const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'ping' });
        assert.strictEqual(res.ok, true);
        assert.strictEqual(res.version, '2.8', `expected version 2.8, got ${res.version}`);
      },
    ],
    [
      'T11: GET ward_files returns 500 -> PATCH 0 times, warning:reconcile_fetch_failed, no reconciled',
      () => {
        const env = buildHarness(gsCode, { getStatusCode: 500 });
        const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'list' });
        assert.strictEqual(res.ok, true);
        assert.strictEqual(res.warning, 'reconcile_fetch_failed', `expected reconcile_fetch_failed, got ${res.warning}`);
        assert.strictEqual(res.reconciled, undefined, 'must NOT return reconciled when GET fails');
        assert.strictEqual(getPatchIds(env.fetchCalls).length, 0, 'PATCH must be called 0 times when GET fails');
      },
    ],
    [
      'T12: WARD_NAME empty -> no record has ward key & identical key sets across all records',
      () => {
        const env = buildHarness(gsCode, { props: { WARD_NAME: '' }, extraInRoot: 2 });
        const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'list' });
        assert.strictEqual(res.ok, true);
        const postCall = env.fetchCalls.find((c) => c.method === 'post' && c.url.includes('/rest/v1/ward_files'));
        assert(postCall, 'expected POST upsert to /rest/v1/ward_files');
        const records = JSON.parse(postCall.params.payload);
        assert(records.length >= 2, 'expected >= 2 upserted records');
        const refKeys = Object.keys(records[0]).sort();
        for (const r of records) {
          assert.strictEqual('ward' in r, false, 'upsert record must NOT have ward key when WARD_NAME is empty');
          assert.deepStrictEqual(Object.keys(r).sort(), refKeys, 'all records must have identical keys');
        }
      },
    ],
  ];

  let passed = 0;
  for (const [name, fn] of cases) {
    fn();
    passed++;
    console.log(`PASS [${String(passed).padStart(2, '0')}] ${name}`);
  }
  console.log('\nALL R-09 CASES PASSED');
}

function main() {
  const args = process.argv.slice(2);
  if (args.includes('--negative')) {
    const oldPath =
      process.env.GDRIVE_BRIDGE_GS_OLD ||
      [
        path.resolve(__dirname, '../Reference/gdrive_bridge_v2.4.gs'),
        path.resolve(__dirname, '../../Reference/gdrive_bridge_v2.4.gs'),
      ].find((p) => fs.existsSync(p));
    if (!oldPath || !fs.existsSync(oldPath)) {
      console.error('R09_ERR old bridge file not found:', oldPath);
      process.exit(2);
    }
    const oldCode = fs.readFileSync(oldPath, 'utf8');
    try {
      runT1(oldCode);
      console.error('R09_UNEXPECTED_PASS T1 on old bridge:', oldPath);
      process.exit(0);
    } catch (err) {
      console.log(`R09_FAIL T1 (${err.message})`);
      process.exit(1);
    }
  }

  const gsPath = [
    process.env.GDRIVE_BRIDGE_GS,
    path.resolve(__dirname, '../AppsScript/gdrive_bridge.gs'),
    path.resolve(__dirname, '../../AppsScript/gdrive_bridge.gs'),
  ].find((p) => p && fs.existsSync(p));
  if (!gsPath) throw new Error('gdrive_bridge.gs not found');
  const gsCode = fs.readFileSync(gsPath, 'utf8');
  runAllCases(gsCode);
}

main();
