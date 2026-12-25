#!/usr/bin/env node
/**
 * Unit & Negative Bug-Catching Test Suite for gdrive_bridge.gs v2.5 — A-12 Server-Side Scope Lock
 * All IDs, emails, tokens, and URLs below are strictly synthetic test fixtures (no real secrets).
 *
 * Cases:
 *  T1: download fileId outside root + request sends folderId=otherFolder -> rejected (and isFileInRoot(f, null) === false)
 *  T2: update / delete fileId outside root + request sends folderId=otherFolder -> rejected, file unmodified & untrashed
 *  T3: list sending folderId=otherFolder -> returns only files inside ROOT_FOLDER_ID
 *  T4: ROOT_FOLDER_ID empty -> upload/list/download/delete/revoke_public/kpi_share_sync all ok:false & getRootFolder not called
 *  T5: upload sending fake orgOwnerId -> Supabase payload uses ORG_OWNER_ID from Script Properties
 *  T6: ORG_OWNER_ID empty -> upload succeeds with warning:'org_not_configured' & UrlFetchApp.fetch not called
 *  T7: sheet_sync_ic sending fake sheetId/sheetUrl + fake ward -> openById uses IC_SHEET_ID & matches WARD_NAME row
 *  T8: IC_SHEET_ID (or WARD_NAME) empty -> sheet_sync_ic returns ok:false
 *  T9: ping -> version:'2.9', config:{root,org,icSheet}, no real IDs leaked (and bad token leaks no email)
 *  T10 (--negative / GDRIVE_BRIDGE_GS_OLD): run T1-T8 against v2.3 -> MUST fail >= 6 cases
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
const MOCK_IC_SHEET_ID = 'fake_ic_sheet_001';
const MOCK_FAKE_SHEET_ID = 'fake_attacker_sheet_999';
const MOCK_WARD = 'หอผู้ป่วยอายุรกรรมชาย';
const MOCK_FAKE_WARD = 'หอผู้ป่วยศัลยกรรมหญิง';
const MOCK_SB_URL = 'https://mock-project.supabase.local';
const MOCK_SB_KEY = 'mock_service_role_key_not_real_000000000000';

function makeIter(arr) {
  let i = 0;
  return { hasNext: () => i < arr.length, next: () => arr[i++] };
}

function makeMockFile(id, name, parents = [], content = 'mock-bytes') {
  const f = {
    _id: id,
    _name: name,
    _parents: [...parents],
    _trashed: false,
    _desc: 'initial-desc',
    _access: 'PRIVATE',
    _perm: 'NONE',
    _shareableByEditors: false,
    _editors: [],
    _content: Buffer.from(content),
    getId: () => f._id,
    getName: () => f._name,
    setName: (n) => { f._name = String(n); },
    getMimeType: () => 'application/pdf',
    getSize: () => f._content.length,
    getUrl: () => 'https://drive.example.local/file/d/' + f._id + '/view',
    getLastUpdated: () => new Date('2026-12-16T00:00:00Z'),
    isTrashed: () => f._trashed,
    setTrashed: (v) => { f._trashed = !!v; },
    getDescription: () => f._desc,
    setDescription: (d) => { f._desc = String(d || ''); },
    getSharingAccess: () => f._access,
    setSharing: (acc, perm) => { f._access = acc; f._perm = perm; },
    setShareableByEditors: (v) => { f._shareableByEditors = !!v; },
    addEditor: (em) => { f._editors.push(em); },
    removeEditor: () => {},
    getEditors: () => [],
    getOwner: () => ({ getEmail: () => MOCK_EMAIL }),
    getParents: () => makeIter(f._parents),
    moveTo: (target) => { f._parents = [target]; },
    getBlob: () => ({
      getContentType: () => 'application/pdf',
      getBytes: () => f._content,
    }),
  };
  return f;
}

function makeMockFolder(id, name, parents = []) {
  let seq = 1;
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
    createFolder: (n) => {
      const sub = makeMockFolder(`${id}_sub_${seq++}`, n, [folder]);
      folder._folders.push(sub);
      return sub;
    },
    createFile: (blob) => {
      const nf = makeMockFile(`${id}_file_${seq++}`, blob._name, [folder], blob._bytes);
      folder._files.push(nf);
      return nf;
    },
  };
  return folder;
}

function makeMockSheet(tabName, rows) {
  const writes = [];
  const grid = rows.map((r) => [...r]);
  return {
    _writes: writes,
    _grid: grid,
    getName: () => tabName,
    getLastRow: () => grid.length,
    getLastColumn: () => Math.max(...grid.map((r) => r.length)),
    getRange: (r, c, nr, nc) => {
      if (nr !== undefined && nc !== undefined) {
        return {
          getDisplayValues: () => {
            const out = [];
            for (let ri = 0; ri < nr; ri++) {
              const row = [];
              for (let ci = 0; ci < nc; ci++) {
                row.push((grid[r - 1 + ri] && grid[r - 1 + ri][c - 1 + ci]) || '');
              }
              out.push(row);
            }
            return out;
          },
        };
      }
      return {
        getFormula: () => '',
        setValue: (val) => {
          writes.push({ row: r, col: c, value: val });
          if (!grid[r - 1]) grid[r - 1] = [];
          grid[r - 1][c - 1] = val;
        },
      };
    },
  };
}

function buildHarness(gsCode, opts = {}) {
  const propsMap = Object.assign(
    {
      SECRET_TOKEN: VALID_TOKEN,
      ALLOWED_EMAIL: MOCK_EMAIL,
      ROOT_FOLDER_ID: MOCK_ROOT_ID,
      ORG_OWNER_ID: MOCK_ORG_ID,
      IC_SHEET_ID: MOCK_IC_SHEET_ID,
      WARD_NAME: MOCK_WARD,
      SUPABASE_URL: MOCK_SB_URL,
      SUPABASE_SERVICE_KEY: MOCK_SB_KEY,
    },
    opts.props || {}
  );

  // Build folder tree:
  //   rootFolder (MOCK_ROOT_ID) -> KPI -> ward_file.pdf
  //   otherFolder (MOCK_OTHER_ID) -> KPI -> secret_other.pdf (outside root!)
  const myDriveRoot = makeMockFolder('my_drive_root', 'My Drive');
  const rootFolder = makeMockFolder(MOCK_ROOT_ID, 'WardRoot', [myDriveRoot]);
  const rootKpi = makeMockFolder('root_kpi', 'KPI', [rootFolder]);
  const wardFile = makeMockFile('file_inside_01', 'ward_file.pdf', [rootKpi], 'ward-secret');
  rootKpi._files.push(wardFile);
  rootFolder._folders.push(rootKpi);

  const otherFolder = makeMockFolder(MOCK_OTHER_ID, 'OtherPersonalFolder', [myDriveRoot]);
  const otherKpi = makeMockFolder('other_kpi', 'KPI', [otherFolder]);
  const outsideFile = makeMockFile('file_outside_99', 'secret_other.pdf', [otherKpi], 'personal-secret');
  otherKpi._files.push(outsideFile);
  otherFolder._folders.push(otherKpi);

  const folderById = {
    [MOCK_ROOT_ID]: rootFolder,
    [MOCK_OTHER_ID]: otherFolder,
  };
  const fileById = {
    [wardFile.getId()]: wardFile,
    [outsideFile.getId()]: outsideFile,
  };

  let getRootFolderCalls = 0;
  const fetchCalls = [];
  const openSheetIds = [];

  const icTab = makeMockSheet('ธ.ค. 69', [
    ['ลำดับ', 'หอผู้ป่วย', 'จำหน่าย', 'วันนอน', 'จำนวน HAI', 'Rate', 'กรณีพบ', 'Device', 'สรุปรายปี', 'IC Round'],
    ['1', MOCK_FAKE_WARD, '', '', '', '', '', '', '', ''],
    ['2', MOCK_WARD, '', '', '', '', '', '', '', ''],
  ]);
  const spreadsheets = {
    [MOCK_IC_SHEET_ID]: {
      getName: () => 'IC Central Mock Sheet',
      getSheets: () => [icTab],
    },
    [MOCK_FAKE_SHEET_ID]: {
      getName: () => 'Attacker Sheet',
      getSheets: () => [makeMockSheet('ธ.ค. 69', [['ลำดับ', 'หอผู้ป่วย', 'จำหน่าย'], ['1', MOCK_FAKE_WARD, '']])],
    },
  };

  const sandbox = {
    PropertiesService: {
      getScriptProperties: () => ({
        getProperty: (k) => (k in propsMap ? propsMap[k] : null),
      }),
    },
    Session: {
      getActiveUser: () => ({ getEmail: () => propsMap.ALLOWED_EMAIL || '' }),
    },
    Utilities: {
      base64Decode: (b64) => Buffer.from(b64, 'base64'),
      base64Encode: (buf) => Buffer.from(buf).toString('base64'),
      newBlob: (bytes, mime, name) => ({ _bytes: bytes, _mime: mime, _name: name }),
    },
    DriveApp: {
      Access: { PRIVATE: 'PRIVATE', ANYONE_WITH_LINK: 'ANYONE_WITH_LINK', ANYONE: 'ANYONE' },
      Permission: { NONE: 'NONE', VIEW: 'VIEW', EDIT: 'EDIT' },
      getRootFolder: () => {
        getRootFolderCalls++;
        return myDriveRoot;
      },
      getFolderById: (id) => {
        if (!folderById[id]) throw new Error('Folder not found: ' + id);
        return folderById[id];
      },
      getFileById: (id) => {
        if (!fileById[id]) throw new Error('File not found: ' + id);
        return fileById[id];
      },
    },
    SpreadsheetApp: {
      openById: (id) => {
        openSheetIds.push(id);
        if (!spreadsheets[id]) throw new Error('Sheet not found: ' + id);
        return spreadsheets[id];
      },
      flush: () => {},
    },
    Drive: {
      Files: { create: () => {}, update: () => {}, get: () => ({ appProperties: {} }) },
      Permissions: { create: () => {} },
    },
    UrlFetchApp: {
      fetch: (url, params) => {
        fetchCalls.push({ url, params });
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
    wardFile,
    outsideFile,
    icTab,
    fetchCalls,
    openSheetIds,
    getRootFolderCalls: () => getRootFolderCalls,
    post: (payload) => JSON.parse(sandbox.doPost({ postData: { contents: JSON.stringify(payload) } })._text),
  };
}

function getCoreCases(gsCode) {
  return [
    [
      'T1: download fileId outside root + request folderId=otherFolder -> rejected & isFileInRoot(f, null)===false',
      () => {
        const env = buildHarness(gsCode);
        assert.strictEqual(env.sandbox.isFileInRoot(env.outsideFile, null), false, 'isFileInRoot(file, null) must be false');
        const res = env.post({
          token: VALID_TOKEN,
          email: MOCK_EMAIL,
          action: 'download',
          fileId: env.outsideFile.getId(),
          folderId: MOCK_OTHER_ID,
        });
        assert.strictEqual(res.ok, false, 'download outside root must be rejected');
        assert.strictEqual(res.dataBase64, undefined, 'must not return file content');
      },
    ],
    [
      'T2: update & delete fileId outside root + request folderId=otherFolder -> rejected & file intact',
      () => {
        const env = buildHarness(gsCode);
        const rUp = env.post({
          token: VALID_TOKEN,
          email: MOCK_EMAIL,
          action: 'update',
          fileId: env.outsideFile.getId(),
          folderId: MOCK_OTHER_ID,
          newName: 'hacked.pdf',
          note: 'hacked-note',
        });
        assert.strictEqual(rUp.ok, false, 'update outside root must be rejected');
        assert.strictEqual(env.outsideFile.getName(), 'secret_other.pdf', 'outside file name must not change');
        assert.strictEqual(env.outsideFile.getDescription(), 'initial-desc', 'outside file desc must not change');

        const rDel = env.post({
          token: VALID_TOKEN,
          email: MOCK_EMAIL,
          action: 'delete',
          fileId: env.outsideFile.getId(),
          folderId: MOCK_OTHER_ID,
        });
        assert.strictEqual(rDel.ok, false, 'delete outside root must be rejected');
        assert.strictEqual(env.outsideFile.isTrashed(), false, 'outside file must not be trashed');
      },
    ],
    [
      'T3: list sending folderId=otherFolder -> returns only files inside ROOT_FOLDER_ID',
      () => {
        const env = buildHarness(gsCode);
        const res = env.post({
          token: VALID_TOKEN,
          email: MOCK_EMAIL,
          action: 'list',
          folderId: MOCK_OTHER_ID,
        });
        assert.strictEqual(res.ok, true);
        const names = (res.files || []).map((f) => f.filename);
        assert(names.includes('ward_file.pdf'), 'must include file from ROOT_FOLDER_ID');
        assert(!names.includes('secret_other.pdf'), 'must NOT leak file from request folderId');
      },
    ],
    [
      'T4: ROOT_FOLDER_ID empty -> upload/list/download/delete/revoke_public/kpi_share_sync all ok:false & no getRootFolder',
      () => {
        const env = buildHarness(gsCode, { props: { ROOT_FOLDER_ID: '' } });
        const actions = [
          { action: 'upload', filename: 'a.pdf', category: 'KPI', dataBase64: Buffer.from('x').toString('base64') },
          { action: 'list' },
          { action: 'download', fileId: env.wardFile.getId() },
          { action: 'delete', fileId: env.wardFile.getId() },
          { action: 'revoke_public' },
          { action: 'kpi_share_sync', permKey: 'kpi_ic' },
        ];
        for (const req of actions) {
          const res = env.post(Object.assign({ token: VALID_TOKEN, email: MOCK_EMAIL }, req));
          assert.strictEqual(res.ok, false, `action=${req.action} must fail-closed when ROOT_FOLDER_ID is empty`);
        }
        assert.strictEqual(env.getRootFolderCalls(), 0, 'DriveApp.getRootFolder() must NEVER be called');
      },
    ],
    [
      'T5: upload sending fake orgOwnerId -> Supabase payload uses ORG_OWNER_ID from Script Properties',
      () => {
        const env = buildHarness(gsCode);
        const res = env.post({
          token: VALID_TOKEN,
          email: MOCK_EMAIL,
          action: 'upload',
          filename: 'kpi_test.pdf',
          category: 'KPI',
          permKey: 'kpi_ic',
          orgOwnerId: MOCK_FAKE_ORG_ID,
          dataBase64: Buffer.from('pdf-data').toString('base64'),
        });
        assert.strictEqual(res.ok, true);
        assert(env.fetchCalls.length >= 2, 'expected RPC + upsert calls to Supabase');
        for (const call of env.fetchCalls) {
          const bodyStr = String((call.params && call.params.payload) || '');
          assert(bodyStr.includes(MOCK_ORG_ID), `Supabase payload must use ORG_OWNER_ID: ${bodyStr}`);
          assert(!bodyStr.includes(MOCK_FAKE_ORG_ID), `Supabase payload must NOT use body.orgOwnerId: ${bodyStr}`);
        }
      },
    ],
    [
      'T6: ORG_OWNER_ID empty -> upload succeeds with warning:org_not_configured & no UrlFetch',
      () => {
        const env = buildHarness(gsCode, { props: { ORG_OWNER_ID: '' } });
        const res = env.post({
          token: VALID_TOKEN,
          email: MOCK_EMAIL,
          action: 'upload',
          filename: 'schedule.pdf',
          category: 'ตารางเวร',
          orgOwnerId: MOCK_FAKE_ORG_ID,
          dataBase64: Buffer.from('sched').toString('base64'),
        });
        assert.strictEqual(res.ok, true, 'upload must still succeed when ORG_OWNER_ID is empty');
        assert.strictEqual(res.warning, 'org_not_configured', 'must return warning: org_not_configured');
        assert.strictEqual(res.supabaseSynced, false);
        assert.strictEqual(env.fetchCalls.length, 0, 'UrlFetchApp.fetch must NOT be called when ORG_OWNER_ID is empty');
      },
    ],
    [
      'T7: sheet_sync_ic sending fake sheetId/sheetUrl + fake ward -> uses IC_SHEET_ID & matches WARD_NAME row',
      () => {
        const env = buildHarness(gsCode);
        const res = env.post({
          token: VALID_TOKEN,
          email: MOCK_EMAIL,
          action: 'sheet_sync_ic',
          sheetId: MOCK_FAKE_SHEET_ID,
          sheetUrl: `https://docs.google.com/spreadsheets/d/${MOCK_FAKE_SHEET_ID}/edit`,
          ward: MOCK_FAKE_WARD,
          tabName: 'ธ.ค. 69',
          record: { dc: 50, days: 200, hai: 2 },
        });
        assert.strictEqual(res.ok, true, `expected ok:true, got ${JSON.stringify(res)}`);
        assert.deepStrictEqual(env.openSheetIds, [MOCK_IC_SHEET_ID], 'openById must use IC_SHEET_ID only');
        assert.strictEqual(res.row, 3, 'must match WARD_NAME row (row 3), not attacker ward (row 2)');
        assert(env.icTab._writes.every((w) => w.row === 3), 'all writes must target WARD_NAME row 3');
      },
    ],
    [
      'T8: IC_SHEET_ID empty -> sheet_sync_ic returns ok:false',
      () => {
        const env = buildHarness(gsCode, { props: { IC_SHEET_ID: '' } });
        const res = env.post({
          token: VALID_TOKEN,
          email: MOCK_EMAIL,
          action: 'sheet_sync_ic',
          sheetId: MOCK_FAKE_SHEET_ID,
          ward: MOCK_FAKE_WARD,
          tabName: 'ธ.ค. 69',
        });
        assert.strictEqual(res.ok, false, 'sheet_sync_ic must fail when IC_SHEET_ID is empty');
        assert.strictEqual(env.openSheetIds.length, 0, 'must not call SpreadsheetApp.openById');
      },
    ],
  ];
}

function runT9(gsCode) {
  const env = buildHarness(gsCode);
  const res = env.post({ token: VALID_TOKEN, email: MOCK_EMAIL, action: 'ping' });
  assert.strictEqual(res.ok, true);
  assert.strictEqual(res.version, '2.9', `expected version 2.9, got ${res.version}`);
  assert.deepStrictEqual(res.config, { root: true, org: true, icSheet: true });
  const raw = JSON.stringify(res);
  assert(!raw.includes(MOCK_ROOT_ID), 'ping must not leak ROOT_FOLDER_ID');
  assert(!raw.includes(MOCK_ORG_ID), 'ping must not leak ORG_OWNER_ID');
  assert(!raw.includes(MOCK_IC_SHEET_ID), 'ping must not leak IC_SHEET_ID');

  // Bad token must NOT leak allowedEmail
  const bad = env.post({ token: 'B'.repeat(40), email: MOCK_EMAIL, action: 'ping' });
  assert.strictEqual(bad.ok, false);
  assert(!JSON.stringify(bad).includes(MOCK_EMAIL), 'bad token response must not leak allowedEmail');
}

function runNegativeT10(oldPath) {
  assert(oldPath && fs.existsSync(oldPath), `GDRIVE_BRIDGE_GS_OLD not found: ${oldPath}`);
  const oldCode = fs.readFileSync(oldPath, 'utf8');
  const cases = getCoreCases(oldCode);
  let failedOnOld = 0;
  console.log(`\n=== [T10 Negative] Running T1-T8 against v2.3 (${path.basename(oldPath)}) ===`);
  for (const [name, fn] of cases) {
    try {
      fn();
      console.log(`  [v2.3 unexpectedly passed] ${name}`);
    } catch (err) {
      failedOnOld++;
      console.log(`  [v2.3 CAUGHT BUG #${failedOnOld}] ${name} -> ${err.message}`);
    }
  }
  assert(failedOnOld >= 6, `T10 FAILED: expected >= 6 failures on v2.3, got only ${failedOnOld}`);
  console.log(`PASS [T10] Negative check caught ${failedOnOld}/8 vulnerabilities on v2.3 (>= 6 required)`);
}

function main() {
  const args = process.argv.slice(2);
  const negativeOnly = args.includes('--negative');

  if (negativeOnly) {
    const oldPath =
      process.env.GDRIVE_BRIDGE_GS_OLD ||
      [
        path.resolve(__dirname, '../Reference/gdrive_bridge_v2.3.gs'),
        path.resolve(__dirname, '../../Reference/gdrive_bridge_v2.3.gs'),
      ].find((p) => fs.existsSync(p));
    runNegativeT10(oldPath);
    return;
  }

  const gsPath = [
    process.env.GDRIVE_BRIDGE_GS,
    path.resolve(__dirname, '../AppsScript/gdrive_bridge.gs'),
    path.resolve(__dirname, '../../AppsScript/gdrive_bridge.gs'),
  ].find((p) => p && fs.existsSync(p));

  if (!gsPath) {
    throw new Error('gdrive_bridge.gs not found (set GDRIVE_BRIDGE_GS)');
  }
  const gsCode = fs.readFileSync(gsPath, 'utf8');

  let passed = 0;
  for (const [name, fn] of getCoreCases(gsCode)) {
    fn();
    passed++;
    console.log(`PASS [${String(passed).padStart(2, '0')}] ${name}`);
  }
  runT9(gsCode);
  passed++;
  console.log(`PASS [${String(passed).padStart(2, '0')}] T9: ping -> version:2.9, config:{root,org,icSheet}, no IDs leaked`);

  if (process.env.GDRIVE_BRIDGE_GS_OLD) {
    runNegativeT10(process.env.GDRIVE_BRIDGE_GS_OLD);
    passed++;
  }

  console.log(`\nALL ${passed} A-12 BRIDGE TESTS PASSED`);
}

main();
