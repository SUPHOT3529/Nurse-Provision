#!/usr/bin/env python3
# .950 ward admin looks only: figures of documents, cases and the Service Profile are edited by the head and the responsible nurse · Reviewer fixture (fake patients, nothing leaves the page)
# V1 who may edit / see each document   V2 saving through the page: admin's figures are refused before anything is sent, links are saved, a responsible admin and the head save   V3 a file record written for the admin (link only) passes, a figure does not   V4 cases: admin only sees: never adds / edits / deletes / transfers (.954), except an own case
# V5 Service Profile belongs to the head   V6 personal statistics: one "edited after approval" for the nurse who did it, never for head / admin / unknown   V7 choosing another month clears the "only ..." filter, "mine" stays   V8 small words: 8 of n patients, month names do not overlap   V9 every document page of the admin has no open figure box, at 390 and 1366 px without side scroll
# V10 a view-only case with several diseases: every disease tab opens, all fields stay locked, no "save" words   V11 the form page tells a viewer to look, not to fill in; the documents choice in the register opens the documents
# Pass = "ALL KPI-950 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
HELP = r"""() => { Object.keys(kpiDocOwnersMap).forEach(k => delete kpiDocOwnersMap[k]); Object.assign(kpiDocOwnersMap, { sepsis: [__n[0]], dm: [__n[0]], ic: [__n[1]] }); const hd = state.nurses.find(x => isHeadRole(x)), ot = state.nurses.find(x => x && x.active && ![__n[0], __n[1], hd.id].includes(x.id));
  window.AS = (r, nid) => { currentLocalUser = { id: r + (nid || ''), role: r, username: r, name: r, active: true, nurseId: r === 'head' ? hd.id : nid || null }; }; window.OT = ot.id; window.HD = hd.id; kpiTodoPop = () => {}; kpiFbarSync = async () => {};
  window.__sv = []; window.__er = []; window.__op = 0; Swal.fire = async (...x) => { const o = typeof x[0] === 'object' ? x[0] : { title: x[0], html: x[1], icon: x[2] }; if (o.icon === 'error') __er.push(String(o.title || '').replace(/<[^>]*>/g, '').trim() + '|' + String(o.html || o.text || '').replace(/<[^>]*>/g, '')); else __op++; return { isConfirmed: false }; }; kpiDocCloud.mode = 'on'; kpiDocCloud.key = kpiDocCloudKey(); kpiDocCloud.P = {};
  const r0 = supabaseClient.rpc; supabaseClient.rpc = (n, p) => { if (n === 'kpi_doc_data_save') { __sv.push(p.p_perm_key); return Promise.resolve({ data: { ok: true, v: 'v' + __sv.length }, error: null }); } return r0(n, p); };
  window.SAVE = async fn => { __sv = []; __er = []; const s = kpiDocStore(); fn(s); let x = ''; try { await kpiDocPersist(s); } catch (e) { x = 'stopped'; } return [__sv.slice(), __er.map(t => t.split('|')[1]), x]; }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K950_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        cx = br.new_context(viewport={'width': 1366, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-25T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500); ev = pg.evaluate
        if not ev("() => typeof kpiCanEditDoc === 'function' && typeof kpiPfEditor === 'function'"): print('K950_FAIL not in this build'); fails.append('V0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev(HELP); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300)
        # V1
        C(E + 'V1', ev("""() => { const K = ['sepsis', 'ic', 'no'], o = {}; for (const [t, r, n] of [['admin', 'admin'], ['admin owner', 'admin', __n[0]], ['head', 'head'], ['owner', 'nurse', __n[0]], ['other', 'nurse', OT]]) { AS(r, n); o[t] = [K.map(k => +kpiCanAccessDzDoc(k)).join(''), K.map(k => +kpiCanEditDoc(k)).join('')]; } return o; }"""),
          {'admin': ['111', '000'], 'admin owner': ['111', '100'], 'head': ['111', '111'], 'owner': ['100', '100'], 'other': ['000', '000']})
        # V2
        NO = 'เฉพาะหัวหน้าหอและพยาบาลผู้รับผิดชอบเอกสารนี้'; FIG = "s => { s.dm = { '2570': { 1: { admitTotal: %d } } }; }"
        ev("() => AS('admin')"); C(E + 'V2 admin figure', ev(f"() => SAVE({FIG % 4})"), [[], [NO], 'stopped'])
        C(E + 'V2 admin link', ev("() => SAVE(s => { s.icUrl = 'https://docs.google.com/x'; })"), [['ic'], [], ''])
        C(E + 'V2 admin link and figure', ev("() => SAVE(s => { s.icUrl = 'https://docs.google.com/y'; s.ic = { '2570': { 1: { a: 1 } } }; })")[1:], [[NO], 'stopped'])
        ev("() => AS('admin', __n[0])"); C(E + 'V2 admin responsible', ev(f"() => SAVE({FIG % 5})"), [['dm'], [], ''])
        ev("() => AS('head')"); C(E + 'V2 head', ev(f"() => SAVE({FIG % 6})"), [['dm'], [], ''])
        ev("() => AS('nurse', __n[0])"); C(E + 'V2 responsible nurse', ev(f"() => SAVE({FIG % 7})"), [['dm'], [], ''])
        # V3
        C(E + 'V3', ev("""async () => { const o = []; AS('admin'); __sv = []; o.push(await kpiDocPatch('dm', m => { m.gdocs = { x: 1 }; }), await kpiDocPatch('dm', m => { m.dm = { '2570': { 1: { admitTotal: 99 } } }; }), __sv.slice()); return o; }"""), [True, False, ['dm']])
        # V4
        C(E + 'V4', ev("""() => { const r = kpiRows.find(x => x.id === '1'), o = {}; for (const [t, u, n] of [['admin', 'admin'], ['admin own case', 'admin', __n[0]], ['head', 'head'], ['own nurse', 'nurse', __n[0]], ['other', 'nurse', OT]]) { AS(u, n); o[t] = [kpiCanEditCase(r), kpiCanDeleteCase(r), kpiCanTransferCase(r), kpiNoAdd()]; } return o; }"""),
          {'admin': [False, False, False, True], 'admin own case': [True, True, True, False], 'head': [True, True, True, False], 'own nurse': [True, True, True, False], 'other': [False, False, False, False]})
        C(E + 'V4 add', ev("async () => { const o = []; for (const r of ['admin', 'head']) { AS(r); kpiGv = 'all'; kpiView = 'reg'; await renderKpi(); await W(100); o.push(document.querySelectorAll('#kpiWrap [data-k=add]').length); } AS('admin'); __er = []; const n0 = __op; await kpiEdit(null); o.push(__er[0].split('|')[0], __op > n0); return o; }"), [0, 1, 'แอดมินเพิ่มผู้ป่วยไม่ได้', False])
        # V5
        C(E + 'V5', ev("async () => { const o = []; for (const r of ['admin', 'head']) { AS(r); kpiView = 'docs'; kpiP1State.docSub = 'sp'; await renderKpi(); await W(100); o.push([...document.querySelectorAll('#kpiWrap [data-k=p1-sp-save], #kpiWrap [data-k=p1-sp-edit]')].length); } AS('admin'); __er = []; await kpiSpEditModal(); o.push(__er.length); return o; }"), [0, 2, 1])
        # V6
        C(E + 'V6', ev("""() => { state.authUsers = [{ id: 'uh', role: 'head', nurseId: HD }, { id: 'ua', role: 'admin', nurseId: '' }, { id: 'un', role: 'nurse', nurseId: __n[1] }]; const f = e => String(kpiPfEditor(e) || '');
          return [f({ actor_nurse: __n[0], detail_json: { role: 'nurse' } }) === String(__n[0]), f({ actor_uid: 'un', actor_nurse: null, detail_json: {} }) === String(__n[1]), f({ actor_uid: 'uh', detail_json: {} }), f({ actor_uid: 'ua', detail_json: {} }), f({ actor_nurse: HD, detail_json: { role: 'head' } }), f({ actor_uid: 'gone', detail_json: {} })]; }"""), [True, True, '', '', '', ''])
        C(E + 'V6 counted apart', ev("""() => { const e = (id, t, by, x) => Object.assign({ id, perm_key: 'dm', period_key: '2569-12', event_type: t, actor_nurse: by, detail_json: {}, created_at: '2026-12-20T03:00:00Z' }, x); const c = ev => { const w = kpiPfCalc({ ev, fx: [], events: ev, fix: [] }, 2570).find(x => String(x.n.id) === String(__n[0])); return w ? [w.err, w.chg, w.L.filter(x => x.k === 'chg').length] : null; };
          return c([e(1, 'submit', __n[0]), e(2, 'data_changed', __n[0], { detail_json: { role: 'nurse' } }), e(3, 'data_changed', HD, { detail_json: { role: 'head' } })]); }"""), [0, 1, 1])
        # V7
        C(E + 'V7', ev("async () => { AS('head'); const o = []; for (const f of ['wait', 'mine']) { kpiYm = { yBE: 2569, m: 12 }; kpiP1State.hubF = f; pageMonthPick(2569, 12); o.push(kpiP1State.hubF); pageMonthPick(2569, 11); await W(50); o.push(kpiP1State.hubF); } kpiP1State.hubF = null; kpiYm = kpiNowYm(); return o; }"), ['wait', None, 'mine', 'mine'])
        # V8
        C(E + 'V8', ev("() => [kdWlN(3), kdWlN(8), kdWlN(14), [0, 1, 2, 3].map(i => kdXl(20, 12, 8 + i)), [0, 1].map(i => kdXl(30, 12, i))]"), ['3 ราย', '8 ราย', 'แสดง 8 จาก 14 ราย', [False, True, False, True], [True, True]])
        # V9
        for w in (390, 1366):
            pg.set_viewport_size({'width': w, 'height': 844})
            C(E + f'V9 {w}', ev("""async () => { AS('admin'); kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = 'forms'; const bad = []; let n = 0; for (const d of KPI_P1_DOCS) { kpiDocTab = d.key; await renderKpi(); await W(30); const w = document.querySelector('.kdoc-page'); if (!w) { bad.push(d.key + ' none'); continue; }
              n += !!w.querySelector('.kdoc-ro'); if ([...w.querySelectorAll('input, textarea')].some(e => e.getClientRects().length && !e.matches(':disabled') && !e.readOnly && !/-q$/.test(e.dataset.k || ''))) bad.push(d.key + ' open'); if ([...w.querySelectorAll('button')].some(e => e.getClientRects().length && /บันทึก|ดึงข้อมูล|ดึงยอด|เพิ่ม/.test(e.textContent))) bad.push(d.key + ' button'); if (document.documentElement.scrollWidth > innerWidth + 1) bad.push(d.key + ' wide'); } return [n >= 9, bad]; }"""), [True, []])
        # V10
        for w in (390, 1366):
            pg.set_viewport_size({'width': w, 'height': 844})
            C(E + f'V10 {w}', ev("""async () => { const o = {}; for (const r of ['admin', 'head']) { AS(r); const c = kpiRows.find(x => x.id === '1'); c.diseases = [...new Set([...(c.diseases || []), '_stroke', '_stemi'])]; kpiDyR = c.id; kpiDyD = null; kpiDyTab = ''; kpiView = 'daily'; await renderKpi(); await W(60); const b = document.getElementById('dyBox'), T = [...b.querySelectorAll('[data-k=dytab]')], on = () => [...b.querySelectorAll('[data-dyt]')].filter(x => x.getClientRects().length).map(x => x.dataset.dyt).join(), ok = []; for (const x of T) { x.click(); await W(20); ok.push(on() === x.dataset.v); }
              const F = [...b.querySelectorAll('[data-dyt] input, [data-dyt] select, [data-dyt] textarea, [name=dyCs], #dyN'), ]; o[r] = [T.length > 1, ok.every(Boolean), F.length > 9, F.filter(x => x.matches(':disabled')).length === (r === 'admin' ? F.length : 0) || r === 'head', /บันทึกการประเมิน/.test(b.textContent), document.documentElement.scrollWidth <= innerWidth + 1]; } return o; }"""), {'admin': [True, True, True, True, False, True], 'head': [True, True, True, True, True, True]})
        # V11
        C(E + 'V11', ev("""async () => { const o = []; kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = 'forms'; kpiDocTab = 'mr'; for (const r of ['admin', 'head']) { AS(r); await renderKpi(); await W(30); o.push(document.querySelector('.kdoc-top h3').textContent, /กรอก →|บันทึกให้อัตโนมัติ/.test(document.querySelector('.kdoc-page').textContent)); }
          AS('head'); kpiGv = 'all'; kpiView = 'reg'; await renderKpi(); await W(60); const s = document.querySelector('#kpiWrap [data-k=gvs]'); s.value = '_ind_docs'; s.dispatchEvent(new Event('change', { bubbles: true })); await W(200); o.push(kpiView, !!document.querySelector('.kdoc-page')); return o; }"""), ['👁️ ดูแบบฟอร์มเอกสาร', False, '📝 กรอกแบบฟอร์มเอกสาร', True, 'docs', True])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-950 CASES PASSED')
