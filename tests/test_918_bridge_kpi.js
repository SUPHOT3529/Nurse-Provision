#!/usr/bin/env node
// gdrive_bridge v2.6 · FILE KPI folder (synthetic fixtures only). Usage: node test_918_bridge_kpi.js [bridge.gs]
// B1 one folder, no month sub-folder, private + owner of that document   B2 same file updated in place (same id/link)   B3 edited by hand on Drive -> copy kept first
// B4 Drive API off -> new file created before the old one goes to trash, old row closed   B5 trashed file ignored   B6 empty file refused, old content untouched
// B7 other categories unchanged   B8 busy lock refused, lock always released   B9 no permKey -> nobody else   B10 list/ping report 2.6   B11 look-alike folder name is not a KPI folder
// Pass = "ALL BRIDGE-918 CASES PASSED"
const fs = require('fs'), path = require('path'), vm = require('vm'), crypto = require('crypto'), assert = require('assert');
const code = fs.readFileSync(process.argv[2] || path.join(__dirname, '../AppsScript/gdrive_bridge.gs'), 'utf8');
const it = a => { let i = 0; return { hasNext: () => i < a.length, next: () => a[i++] }; }, TOKEN = 'A'.repeat(40), HEAD = 'head@example.local';
function env(o = {}) {
  let n = 0, locked = false; const calls = [], byId = {}, X = { calls, byId };
  const mkFile = (name, bytes, dir) => { const f = { id: 'f' + (++n), name, bytes: Buffer.from(bytes), tr: false, desc: '', eds: [], acc: '', dir,
    getId: () => f.id, getName: () => f.name, isTrashed: () => f.tr, setTrashed: v => { f.tr = v; }, getDescription: () => f.desc, setDescription: d => { f.desc = d; }, setSharing: a => { f.acc = a; }, setShareableByEditors: () => {},
    addEditor: e => { if (!f.eds.includes(e)) f.eds.push(e); }, getMimeType: () => 'x', getSize: () => f.bytes.length, getUrl: () => 'https://drive.example.local/' + f.id, getLastUpdated: () => new Date(0), getParents: () => it([dir]),
    getBlob: () => ({ getBytes: () => [...f.bytes] }), makeCopy: (nm, d) => mkFile(nm, f.bytes, d) }; dir.files.push(f); byId[f.id] = f; return f; };
  const mkDir = (name, up) => { const d = { name, files: [], dirs: [], getId: () => 'd_' + name, getName: () => name, tr: false, isTrashed: () => d.tr, getUrl: () => 'https://drive.example.local/folders/' + name, getParents: () => it(up ? [up] : []),
    getFiles: () => it(d.files), getFolders: () => it(d.dirs), getFilesByName: x => it(d.files.filter(f => f.name === x)), getFoldersByName: x => it(d.dirs.filter(f => f.name === x)),
    createFolder: x => { const s = mkDir(x, d); d.dirs.push(s); return s; }, createFile: b => mkFile(b.name, b.bytes, d) }; return d; };
  X.root = mkDir('root'); X.lock = () => locked;
  const props = { SECRET_TOKEN: TOKEN, ALLOWED_EMAIL: HEAD, ROOT_FOLDER_ID: 'd_root', ORG_OWNER_ID: 'org', SUPABASE_URL: 'https://sb.example.local', SUPABASE_SERVICE_KEY: 'k' };
  const sb = { console, PropertiesService: { getScriptProperties: () => ({ getProperty: k => props[k] || null }) }, Session: { getActiveUser: () => ({ getEmail: () => HEAD }) },
    DriveApp: { getFolderById: () => X.root, getFileById: i => byId[i], Access: { PRIVATE: 'PRIVATE' }, Permission: { NONE: 'NONE' } },
    LockService: { getScriptLock: () => ({ tryLock: () => o.busy ? false : (locked = true), releaseLock: () => { locked = false; } }) },
    Utilities: { DigestAlgorithm: { MD5: 1 }, computeDigest: (a, b) => [...crypto.createHash('md5').update(Buffer.from(b.map(x => x & 255))).digest()].map(x => x > 127 ? x - 256 : x), base64Decode: s => [...Buffer.from(s, 'base64')], newBlob: (bytes, m, name) => ({ bytes, name }), formatDate: () => '2026-12-23 08.00' },
    ContentService: { MimeType: { JSON: 1 }, createTextOutput: t => ({ setMimeType: () => t }) }, Logger: { log() {} },
    UrlFetchApp: { fetch: (u, q) => { calls.push([q.method, u.split('/rest/v1/')[1], q.payload ? JSON.parse(q.payload) : null]); const e = /kpi_doc_editor_emails_for/.test(u); return { getResponseCode: () => 200, getContentText: () => e ? JSON.stringify(JSON.parse(q.payload).p_perm_key === 'dm' ? [{ email: 'dm@example.local' }] : []) : '[]' }; } } };
  if (!o.noApi) sb.Drive = { Files: { update: (r, id, blob) => { if (blob) byId[id].bytes = Buffer.from(blob.bytes); } } };
  vm.createContext(sb); vm.runInContext(code, sb);
  X.up = (name, txt, x) => JSON.parse(sb.doPost({ postData: { contents: JSON.stringify(Object.assign({ action: 'upload', token: TOKEN, email: HEAD, filename: name, category: 'FILE KPI 2570', periodYm: '2569-12', permKey: 'dm', note: 'ซิงก์ s1', dataBase64: Buffer.from(txt).toString('base64') }, x)) } }));
  X.dir = () => X.root.dirs.find(d => d.name === 'FILE KPI 2570'); X.live = () => X.dir().files.filter(f => !f.tr).map(f => [f.name, String(f.bytes)]); return X;
}
let bad = 0; const T = (n, f) => { try { f(); console.log('PASS ' + n); } catch (e) { bad++; console.log('B918_FAIL ' + n + ' ' + e.message.split('\n').slice(0, 6).join(' ')); } };
T('B1', () => { const e = env(), r = e.up('DM.xlsx', 'v1'); assert.deepStrictEqual([r.ok, r.folder, r.periodYm, e.dir().dirs.length, e.byId[r.fileId].acc, e.byId[r.fileId].eds], [true, 'FILE KPI 2570', null, 0, 'PRIVATE', ['dm@example.local']]);
  const row = e.calls.find(c => c[0] === 'post' && /^ward_files/.test(c[1]))[2][0]; assert.deepStrictEqual([row.category, row.perm_key, row.note, row.period_ym], ['FILE KPI 2570', 'dm', 'ซิงก์ s1', null]); });
T('B2', () => { const e = env(), a = e.up('DM.xlsx', 'v1'), b = e.up('DM.xlsx', 'v2'); assert.deepStrictEqual([b.fileId, b.url, b.inPlace, b.keptCopy, e.live()], [a.fileId, a.url, true, '', [['DM.xlsx', 'v2']]]); });
T('B3', () => { const e = env(), a = e.up('DM.xlsx', 'v1'); e.byId[a.fileId].bytes = Buffer.from('hand'); const b = e.up('DM.xlsx', 'v2'); assert.deepStrictEqual([b.fileId, e.live()], [a.fileId, [['DM.xlsx', 'v2'], ['DM (แก้มือ 2026-12-23 08.00).xlsx', 'hand']]]);
  e.up('DM.xlsx', 'v3'); assert.strictEqual(e.live().length, 2); });
T('B4', () => { const e = env({ noApi: 1 }), a = e.up('DM.xlsx', 'v1'), b = e.up('DM.xlsx', 'v2'); assert.notStrictEqual(a.fileId, b.fileId); assert.deepStrictEqual([e.live(), e.byId[a.fileId].tr, b.inPlace], [[['DM.xlsx', 'v2']], true, false]);
  assert.ok(e.calls.some(c => c[0] === 'patch' && c[1].includes(a.fileId) && c[2].deleted_at)); });
T('B5', () => { const e = env(), a = e.up('DM.xlsx', 'v1'); e.byId[a.fileId].tr = true; const b = e.up('DM.xlsx', 'v2'); assert.notStrictEqual(a.fileId, b.fileId); assert.deepStrictEqual(e.live(), [['DM.xlsx', 'v2']]); });
T('B6', () => { const e = env(); e.up('DM.xlsx', 'v1'); const b = e.up('DM.xlsx', '', { dataBase64: '=' }); assert.deepStrictEqual([b.ok, e.live(), e.lock()], [false, [['DM.xlsx', 'v1']], false]); });
T('B7', () => { const e = env(), r = e.up('a.pdf', 'x', { category: 'ตารางเวร', permKey: '' }); assert.deepStrictEqual([r.ok, r.periodYm, r.folder, e.root.dirs[0].name], [true, '2569-12', '2569-12', 'ตารางเวร']); });
T('B8', () => { const e = env({ busy: 1 }); assert.strictEqual(e.up('DM.xlsx', 'v1').ok, false); assert.strictEqual(e.dir(), undefined); const g = env(); g.up('DM.xlsx', 'v1'); assert.strictEqual(g.lock(), false); });
T('B9', () => { const e = env(), r = e.up('Service_Profile.pdf', 'x', { permKey: '' }); assert.deepStrictEqual([r.ok, e.byId[r.fileId].eds], [true, []]); });
T('B10', () => { const e = env(); e.up('DM.xlsx', 'v1'); const l = e.up('', '', { action: 'list' }); assert.deepStrictEqual([l.version, l.files.map(f => [f.filename, f.category])], ['2.6', [['DM.xlsx', 'FILE KPI 2570']]]); const p = e.up('', '', { action: 'ping' }); assert.deepStrictEqual([p.version, p.driveApi], ['2.6', true]); });
T('B11', () => { const e = env(), r = e.up('x.pdf', 'x', { category: 'FILE KPI 2570x' }); assert.deepStrictEqual([r.folder, e.byId[r.fileId].eds], ['2569-12', []]); });
T('B12 folder in trash is not reused', () => { const e = env(); e.up('DM.xlsx', 'v1'); e.dir().tr = true; e.up('DM.xlsx', 'v2'); const D = e.root.dirs.filter(d => d.name === 'FILE KPI 2570'); assert.deepStrictEqual([D.length, D[0].files.length, D[1].files.length], [2, 1, 1]); });
if (bad) process.exit(1); console.log('ALL BRIDGE-918 CASES PASSED');
