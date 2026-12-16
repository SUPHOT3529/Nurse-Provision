#!/usr/bin/env node
/**
 * Unit test for gdrive_bridge.gs v2.4 — P1-02 (A-04)
 * Covers:
 *  1. Upload category 'KPI' -> setSharing(PRIVATE, NONE) always + setShareableByEditors(false)
 *  2. Upload category 'เวชระเบียน_IC' -> setSharing(PRIVATE, NONE) always
 *  3. Upload with openAccess: true -> ignored, still setSharing(PRIVATE, NONE)
 *  4. Token < 32 chars (both request token & Script Property SECRET_TOKEN) -> rejected
 *  5. revoke_public: 1st call revokes ANYONE_WITH_LINK & ANYONE files -> 2nd call returns 0 (idempotent)
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const gsPath = [
  process.env.GDRIVE_BRIDGE_GS,
  path.resolve(__dirname, '../AppsScript/gdrive_bridge.gs'),
  path.resolve(__dirname, '../../work_881_in/AppsScript/gdrive_bridge.gs'),
  path.resolve(__dirname, '../../AppsScript/gdrive_bridge.gs'),
].find((p) => p && fs.existsSync(p));

if (!gsPath) {
  throw new Error('gdrive_bridge.gs not found (set GDRIVE_BRIDGE_GS or extract alongside AppsScript/gdrive_bridge.gs)');
}
const gsCode = fs.readFileSync(gsPath, 'utf8');

function makeIter(arr) {
  let i = 0;
  return { hasNext: () => i < arr.length, next: () => arr[i++] };
}

function makeMockFile(id, name, initAccess = 'PRIVATE') {
  const sharingCalls = [];
  const editors = new Set();
  const f = {
    _id: id,
    _name: name,
    _access: initAccess,
    _perm: initAccess === 'PRIVATE' ? 'NONE' : 'VIEW',
    _shareableByEditors: true,
    _trashed: false,
    _desc: '',
    _sharingCalls: sharingCalls,
    _editors: editors,
    getId: () => id,
    getName: () => name,
    getMimeType: () => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    getSize: () => 1234,
    getUrl: () => 'https://drive.google.com/file/d/' + id + '/view',
    getLastUpdated: () => new Date('2026-12-16T00:00:00Z'),
    isTrashed: () => f._trashed,
    setTrashed: (v) => { f._trashed = !!v; },
    getDescription: () => f._desc,
    setDescription: (d) => { f._desc = String(d || ''); },
    getSharingAccess: () => f._access,
    setSharing: (acc, perm) => {
      sharingCalls.push({ acc, perm });
      f._access = acc;
      f._perm = perm;
    },
    setShareableByEditors: (v) => { f._shareableByEditors = !!v; },
    addEditor: (em) => { editors.add(String(em).toLowerCase()); },
    getParents: () => makeIter([]),
  };
  return f;
}

function makeMockFolder(id, name, initFiles = [], initSubfolders = []) {
  const files = [...initFiles];
  const folders = [...initSubfolders];
  let seq = 1;
  const folder = {
    _id: id,
    _name: name,
    _files: files,
    _folders: folders,
    getId: () => id,
    getName: () => name,
    isTrashed: () => false,
    getFiles: () => makeIter(files),
    getFilesByName: (n) => makeIter(files.filter((x) => !x.isTrashed() && x.getName() === n)),
    getFolders: () => makeIter(folders),
    getFoldersByName: (n) => makeIter(folders.filter((x) => x.getName() === n)),
    createFolder: (n) => {
      const sub = makeMockFolder(`${id}_sub_${seq++}`, n);
      folders.push(sub);
      return sub;
    },
    createFile: (blob) => {
      const nf = makeMockFile(`${id}_file_${seq++}`, blob._name, 'ANYONE_WITH_LINK');
      files.push(nf);
      return nf;
    },
  };
  return folder;
}

function makeEnv(propsMap, rootFolder) {
  const sandbox = {
    PropertiesService: {
      getScriptProperties: () => ({ getProperty: (k) => (k in propsMap ? propsMap[k] : null) }),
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
      getRootFolder: () => rootFolder,
      getFolderById: (id) => (id && rootFolder && id === rootFolder.getId() ? rootFolder : null),
    },
    Drive: {
      Files: { create: () => {}, update: () => {}, get: () => ({ appProperties: {} }) },
      Permissions: { create: () => {} },
    },
    UrlFetchApp: {
      fetch: () => ({ getResponseCode: () => 200, getContentText: () => '[]' }),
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
    post: (payload) => JSON.parse(sandbox.doPost({ postData: { contents: JSON.stringify(payload) } })._text),
  };
}

const VALID_TOKEN = 'T'.repeat(40);
const BASE_PROPS = {
  SECRET_TOKEN: VALID_TOKEN,
  ALLOWED_EMAIL: 'head@hospital.go.th',
  KPI_EDITORS: 'kpi.editor@hospital.go.th',
  ROOT_FOLDER_ID: 'root',
};

let passed = 0;
function test(name, fn) {
  fn();
  passed++;
  console.log(`PASS [${String(passed).padStart(2, '0')}] ${name}`);
}

test('1. Upload category KPI -> setSharing(PRIVATE, NONE) always + shareableByEditors=false', () => {
  const root = makeMockFolder('root', 'WardRoot');
  const { post } = makeEnv(BASE_PROPS, root);
  const res = post({
    token: VALID_TOKEN,
    email: 'head@hospital.go.th',
    action: 'upload',
    filename: 'DM_2570.xlsx',
    category: 'KPI',
    periodYm: '2570-12',
    dataBase64: Buffer.from('mock-xlsx').toString('base64'),
  });
  assert.strictEqual(res.ok, true);
  const kpiDir = root._folders.find((f) => f.getName() === 'KPI');
  const ymDir = kpiDir._folders.find((f) => f.getName() === '2570-12');
  const f = ymDir._files[0];
  assert.strictEqual(f._access, 'PRIVATE');
  assert.strictEqual(f._perm, 'NONE');
  assert.strictEqual(f._shareableByEditors, false);
  assert(f._sharingCalls.some((c) => c.acc === 'PRIVATE' && c.perm === 'NONE'));
});

test('2. Upload category เวชระเบียน_IC -> setSharing(PRIVATE, NONE) always', () => {
  const root = makeMockFolder('root', 'WardRoot');
  const { post } = makeEnv(BASE_PROPS, root);
  const res = post({
    token: VALID_TOKEN,
    email: 'head@hospital.go.th',
    action: 'upload',
    filename: 'IC_2570.xlsx',
    category: 'เวชระเบียน_IC',
    dataBase64: Buffer.from('mock-ic').toString('base64'),
  });
  assert.strictEqual(res.ok, true);
  const icDir = root._folders.find((f) => f.getName() === 'เวชระเบียน_IC');
  const f = icDir._files[0];
  assert.strictEqual(f._access, 'PRIVATE');
  assert.strictEqual(f._perm, 'NONE');
  assert.strictEqual(f._shareableByEditors, false);
});

test('3. Upload with openAccess: true -> ignored, still setSharing(PRIVATE, NONE)', () => {
  const root = makeMockFolder('root', 'WardRoot');
  const { post } = makeEnv(BASE_PROPS, root);
  const res = post({
    token: VALID_TOKEN,
    email: 'head@hospital.go.th',
    action: 'upload',
    filename: 'MED_error_2570.xlsx',
    category: 'KPI',
    openAccess: true,
    dataBase64: Buffer.from('mock-med').toString('base64'),
  });
  assert.strictEqual(res.ok, true);
  const kpiDir = root._folders.find((f) => f.getName() === 'KPI');
  const f = kpiDir._files[0];
  assert.strictEqual(f._access, 'PRIVATE');
  assert.strictEqual(f._perm, 'NONE');
  assert(f._sharingCalls.every((c) => c.acc === 'PRIVATE' && c.perm === 'NONE'));
});

test('4a. Request token < 32 chars -> rejected', () => {
  const root = makeMockFolder('root', 'WardRoot');
  const { post } = makeEnv(BASE_PROPS, root);
  const res = post({ token: 'short_token_123', email: 'head@hospital.go.th', action: 'ping' });
  assert.strictEqual(res.ok, false);
  assert.match(res.error, /32/);
});

test('4b. Script property SECRET_TOKEN < 32 chars -> rejected even if matching', () => {
  const root = makeMockFolder('root', 'WardRoot');
  const { post } = makeEnv({ SECRET_TOKEN: 'short12345', ALLOWED_EMAIL: 'head@hospital.go.th', ROOT_FOLDER_ID: 'root' }, root);
  const res = post({ token: 'short12345', email: 'head@hospital.go.th', action: 'ping' });
  assert.strictEqual(res.ok, false);
  assert.match(res.error, /32/);
});

test('5. revoke_public 1st call revokes ANYONE_WITH_LINK & ANYONE -> 2nd call returns 0 (idempotent)', () => {
  const pub1 = makeMockFile('f_pub1', 'old_link.xlsx', 'ANYONE_WITH_LINK');
  const pub2 = makeMockFile('f_pub2', 'old_public.pdf', 'ANYONE');
  const priv = makeMockFile('f_priv', 'already_private.xlsx', 'PRIVATE');
  const sub = makeMockFolder('sub_kpi', 'KPI', [pub1, priv]);
  const root = makeMockFolder('root', 'WardRoot', [pub2], [sub]);
  const { post } = makeEnv(BASE_PROPS, root);

  const r1 = post({ token: VALID_TOKEN, email: 'head@hospital.go.th', action: 'revoke_public' });
  assert.strictEqual(r1.ok, true);
  assert.strictEqual(r1.revoked, 2);
  assert.strictEqual(pub1._access, 'PRIVATE');
  assert.strictEqual(pub2._access, 'PRIVATE');
  assert.strictEqual(priv._sharingCalls.length, 0);

  const r2 = post({ token: VALID_TOKEN, email: 'head@hospital.go.th', action: 'revoke_public' });
  assert.strictEqual(r2.ok, true);
  assert.strictEqual(r2.revoked, 0);
});

console.log(`\nALL ${passed} P1-02 BRIDGE TESTS PASSED`);
