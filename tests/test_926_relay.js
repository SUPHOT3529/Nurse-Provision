#!/usr/bin/env node
// tests/test_926_relay.js · Reviewer fixture · kpi-drive-relay.ts (fake data, no network)
// Y1 a responsible nurse uploads, server fills in the secret, answer holds no secret   Y2 not responsible / inactive / no profile / bad session / other origin refused before Drive is touched
// Y3 wrong folder, name, type, content, size, note refused   Y4 cannot replace a file of another document or an approved copy   Y5 limit per person   Y6 Drive errors: no secret or address leaks, attempt logged   Y7 other ward never used
// Pass = "ALL RELAY-926 CASES PASSED"
'use strict';
const fs = require('fs'), path = require('path'), vm = require('vm'), { stripTypeScriptTypes } = require('module');
const f = process.env.RELAY_TS || path.resolve(__dirname, '../Nurse-Provision/kpi-drive-relay.ts');
let src = stripTypeScriptTypes(fs.readFileSync(f, 'utf8')).replace(/^import\s.*?;\s*$/gm, '').replace(/export function/g, 'function') + '\nmodule.exports = { createHandler };';
const box = { module: { exports: {} }, Response, Request, AbortSignal, Date, console, createClient: null, fetch: null, Deno: undefined };
vm.runInNewContext(src, box, { filename: f });
const TOKEN = 'SECRET'.repeat(8), URL_ = 'https://script.google.com/macros/s/AKtest_1/exec', NOW = Date.parse('2026-12-23T05:00:00Z');
let fails = 0; const C = (n, a, b) => { a = JSON.stringify(a); b = JSON.stringify(b); console.log(n, a.slice(0, 200)); if (a !== b) { fails++; console.log('Y926_FAIL', n, 'expected', b); } };
function env(o = {}) {
  const T = { app_users: [{ id: 'u1', org_owner_id: 'A', nurse_id: 'N1', display_name: 'ก', active: true }, { id: 'u2', org_owner_id: 'A', nurse_id: 'N2', display_name: 'ข', active: true }, { id: 'u3', org_owner_id: 'A', nurse_id: 'N1', active: false }, { id: 'u4', org_owner_id: 'A', nurse_id: 'N1', active: null }, { id: 'u5', org_owner_id: 'B', nurse_id: 'N1', active: true }],
    kpi_doc_owners: [{ org_owner_id: 'A', perm_key: 'dm', nurse_id: 'N1' }, { org_owner_id: 'A', perm_key: '_stroke', nurse_id: 'N1' }],
    ward_files: [{ org_owner_id: 'A', category: 'FILE KPI 2570', filename: 'IC.xlsx', perm_key: 'ic', deleted_at: null }, { org_owner_id: 'A', category: 'FILE KPI 2570', filename: 'N.xlsx', perm_key: null, deleted_at: null }, { org_owner_id: 'A', category: 'FILE KPI 2570', filename: 'DM.xlsx', perm_key: 'dm', deleted_at: null }],
    doc_audit_log: o.log || [], nurse_schedule_data: [{ user_id: 'A', g: { url: o.url || URL_, token: TOKEN, email: 'h@x.co' }, w: 'หอ' }, { user_id: 'B', g: { url: URL_, token: 'B'.repeat(40) } }] };
  const sent = [];
  const from = t => { let L = T[t].slice(), cnt = false; const q = { select: (_, p) => { cnt = !!(p && p.count); return q; }, eq: (k, v) => { L = L.filter(x => x[k] === v); return q; }, is: (k, v) => { L = L.filter(x => (x[k] ?? null) === v); return q; }, gte: (k, v) => { L = L.filter(x => x[k] >= v); return q; }, maybeSingle: async () => ({ data: L[0] || null, error: null }), insert: async r => { T[t].push(r); return { error: null }; }, then: (a, b) => Promise.resolve(cnt ? { count: L.length, error: null } : { data: L, error: null }).then(a, b) }; return q; };
  const h = box.module.exports.createHandler({ now: () => NOW, getEnv: k => k === 'ALLOWED_ORIGIN' ? '' : 'x', createClient: () => ({ from, auth: { getUser: async j => j.startsWith('u') ? { data: { user: { id: j } }, error: null } : { data: {}, error: { message: 'bad' } } } }),
    fetch: async (u, p) => { sent.push([u, JSON.parse(p.body)]); if (o.throw) throw new Error('cannot reach ' + u + TOKEN); return new Response(o.http ? 'x' + TOKEN : JSON.stringify(o.reply || { ok: true, fileId: 'F1', name: 'n', url: 'https://drive.google.com/x', folderUrl: 'https://drive.google.com/f', supabaseSynced: true, token: TOKEN }), { status: o.http || 200 }); } });
  return { T, sent, call: async (who, x, hd) => { const r = await h(new Request('https://f/x', { method: 'POST', headers: Object.assign({ Origin: 'https://suphot3529.github.io' }, who ? { Authorization: 'Bearer ' + who } : {}, hd), body: JSON.stringify(Object.assign({ permKey: 'dm', category: 'FILE KPI 2570', filename: 'DM.xlsx', note: 'ซิงก์ abc123', dataBase64: 'UEsDBAAAA' }, x)) })); const t = await r.text(); return [r.status, t]; } };
}
(async () => {
  let e = env(), r = await e.call('u1');
  C('Y1 ok', [r[0], JSON.parse(r[1]).fileId, r[1].includes('SECRET'), r[1].includes('script.google')], [200, 'F1', false, false]);
  C('Y1 to Drive', [e.sent[0][0], e.sent[0][1].token === TOKEN, e.sent[0][1].action, e.sent[0][1].by, e.sent[0][1].permKey, e.sent[0][1].mimeType.endsWith('sheet')], [URL_, true, 'upload', 'ก', 'dm', true]);
  C('Y1 log', e.T.doc_audit_log.map(x => [x.actor_uid, x.action, x.ok, x.org_owner_id]), [['u1', 'relay_upload', true, 'A']]);
  C('Y1 new name, last year, pdf, stroke', [(await e.call('u1', { permKey: '_stroke', filename: 'S.pdf', category: 'FILE KPI 2569', dataBase64: 'JVBERi0x' }))[0], e.sent[1][1].permKey], [200, '_stroke']);
  e = env(); const no = []; for (const w of ['u2', 'u3', 'u4', 'u5', 'u9', 'zz', null]) no.push((await e.call(w))[0]); C('Y2 Y7', [no, e.sent.length], [[403, 403, 403, 403, 403, 401, 401], 0]);
  C('Y2 origin', [(await e.call('u1', {}, { Origin: 'https://evil.example' }))[0], e.sent.length], [403, 0]);
  C('Y2 other document', (await e.call('u1', { permKey: 'ic' }))[1], '{"error":"forbidden_doc_owner_only"}');
  const bad = []; for (const x of [{ category: 'KPI' }, { category: 'FILE KPI 2571' }, { category: 'FILE KPI 2568' }, { permKey: 'dm,ic' }, { filename: 'a.exe' }, { filename: 'a.xlsx.html' }, { filename: '../a.xlsx' }, { filename: ' a.xlsx' }, { filename: 'a\n.xlsx' }, { filename: 'x'.repeat(140) + '.xlsx' }, { dataBase64: 'PGh0bWw+' }, { dataBase64: 'UEsDB<script>' }, { dataBase64: '' }, { note: 'x' }, { note: 'ซิงก์ abc123 [md5:0]' }]) bad.push((await e.call('u1', x))[0]);
  C('Y3', [bad.every(x => x === 400), (await e.call('u1', { dataBase64: 'UEsDB' + 'A'.repeat(11.3e6) }))[0], e.sent.length], [true, 413, 0]);
  C('Y4', [(await e.call('u1', { filename: 'IC.xlsx' }))[0], (await e.call('u1', { filename: 'N.xlsx' }))[0], (await e.call('u1', { filename: 'DM_อนุมัติ v1 19-01-70 09.41.07.pdf', dataBase64: 'JVBERi0x' }))[0], e.sent.length], [403, 403, 400, 0]);
  const L = (n, u, t) => Array.from({ length: n }, () => ({ actor_uid: u, action: 'relay_upload', created_at: new Date(NOW - t).toISOString() }));
  C('Y5', [(await env({ log: L(150, 'u1', 6e4) }).call('u1'))[0], (await env({ log: [...L(150, 'u1', 7e5), ...L(150, 'u2', 6e4)] }).call('u1'))[0]], [429, 200]);
  const out = []; for (const o of [{ throw: 1 }, { http: 500 }, { reply: { ok: false, error: 'bad ' + TOKEN } }, { reply: { ok: false, error: 'มีเครื่องอื่นกำลังซิงก์ไฟล์ KPI อยู่' } }, { url: 'https://evil.example/exec' }]) { const x = env(o), y = await x.call('u1'); out.push([...y, x.T.doc_audit_log.length]); if (/SECRET|script\.google/.test(y[1] + JSON.stringify(x.T.doc_audit_log))) { fails++; console.log('Y926_FAIL leak', y[1]); } }
  C('Y6', out, [[502, '{"error":"drive_unreachable"}', 1], [502, '{"error":"drive_http_500"}', 1], [502, '{"error":"drive_rejected"}', 1], [503, '{"error":"drive_busy"}', 1], [409, '{"error":"drive_not_linked"}', 0]]);
  if (fails) { console.log('FAILED', fails); process.exit(1); } console.log('ALL RELAY-926 CASES PASSED');
})();
