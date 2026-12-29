#!/usr/bin/env python3
# .956 the head manages every KPI document, also the one she sent herself; an assigned nurse opens documents without a Google Drive address · Reviewer fixture (fake patients, nothing leaves the page)
# H1 the head's buttons on an own document, a nurse's document and one without an owner   H2 nurse and admin unchanged   H3 send, then approve in one go   H4 the address is asked only for Drive files and sending   H5 owners list unreadable is not "no permission"   H6 no extra duties for the head
# Pass = "ALL KPI-956 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SEVEN = ['pi', '_stroke', '_stemi', 'sepsis', 'dm', 'pc', 'phlebitis']; MINE = ['pi', 'dm', 'sepsis']; WARD = ['mr', 'ic', 'no', 'stat', 'risk']
HELP = r"""mine => { const own = kpiDocOwnersMap; Object.keys(own).forEach(k => delete own[k]); for (const d of KPI_P1_DOCS) own[d.key] = [mine.includes(d.key) ? __n[0] : __n[1]]; const hd = state.nurses.find(x => isHeadRole(x)), ot = state.nurses.find(x => x && x.active && ![__n[0], __n[1], hd.id].includes(x.id)); window.OWN = own;
  const who = { none: ['nurse', ot.id], owner: ['nurse', __n[0]], head: ['head', hd.id], admin: ['admin', null] }; window.AS = w => { const [r, n] = who[w]; currentLocalUser = { id: 'u-' + w, role: r, username: w, name: w, active: true, nurseId: n }; }; kpiTodoPop = () => {}; kpiFbarSync = async () => {}; kpiP1State.subsOk = true; kpiP1State.submissions = [];
  window.__er = []; window.__op = 0; window.__pdf = 0; const f0 = Swal.fire; window.STUB = on => { Swal.fire = !on ? f0 : async (...x) => { const o = typeof x[0] === 'object' ? x[0] : { title: x[0], html: x[1], icon: x[2] }; if (o.icon === 'error') __er.push(String(o.title || '').replace(/<[^>]*>/g, '').trim()); else __op++; return { isConfirmed: false }; }; };
  const p0 = pdsDialog; pdsDialog = o => kpiFsWin ? p0(o) : (__pdf++, Promise.resolve()); window.GV = k => KPI_P1_DOCS.find(d => d.key === k).gv;
  window.CARDS = async () => { kpiGv = '_ind_docs'; kpiView = 'docs'; kpiP1State.docSub = 'hub'; kpiP1State.hubF = ''; await renderKpi(); await W(40); const o = {}; for (const d of KPI_P1_DOCS) { const c = document.querySelector(`#kpiWrap .kp1-doc-grid [data-doc="${d.key}"]`), n = c ? c.textContent : ''; if (c) o[d.key] = [['dz-doc', 'dz-pdf', 'dz-xls', 'dz-gdocs'].map(k => +!!c.querySelector(`[data-k="${k}"]`)).join(''), /เปิดได้เฉพาะพยาบาลที่หัวหน้าหอมอบหมาย/.test(n), +!!c.querySelector('[data-k="p1-openform"]')]; } o.wide = document.documentElement.scrollWidth > innerWidth + 1; o.over = [...document.querySelectorAll('#kpiWrap .kp1-doc-grid .kp1-note946')].some(e => e.scrollWidth > e.clientWidth + 1 && getComputedStyle(e).display !== 'inline'); return o; };
  window.CALL = async k => { __er = []; __op = 0; __pdf = 0; STUB(true); kpiOpenDzDoc(GV(k)); await W(5); const w = __op, e1 = __er.length; await kpiDzPreviewPdf(GV(k)); STUB(false); return [w, __pdf, e1, __er.length - e1, [...new Set(__er)].join()]; }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K956_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-25T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500); ev = pg.evaluate
        if not ev("() => typeof kpiCanAccessDzDoc === 'function' && typeof kpiP1DocCardHTML === 'function' && typeof kpiP1Pk === 'function'"): print('K956_FAIL not in this build'); fails.append('H0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300); ev(HELP, MINE); may = lambda w, k: w in ('head', 'admin') or (w == 'owner' and k in MINE); T = 'เปิดเอกสารนี้ไม่ได้'
        ev("""() => { const b = [__n[0]]; window.PUT = (k, st, by, chg) => { kpiP1State.submissions = !st ? [] : [{ perm_key: k, period_key: kpiP1Pk(k, kpiP1PeriodKey(kpiYm)), status: st, version_no: 1, fy_be: 2570, submitted_by: by, data_changed_after_approve: !!chg, snapshot_json: {} }]; };
          window.BT = k => [...document.querySelectorAll(`#kpiWrap .kp1-doc-grid [data-doc="${k}"] [data-k^="p1-"]`)].filter(e => /submit$|approve|reject|sent|get/.test(e.dataset.k)).map(e => e.dataset.k.slice(3) + ':' + e.textContent.replace(/[^ก-๙]/g, '')); window.TXT = k => document.querySelector(`#kpiWrap .kp1-doc-grid [data-doc="${k}"]`).textContent; }""")
        # H1 the head: own document (dm), document of a nurse (pc), document without an owner (phlebitis)
        o = ev("""async () => { AS('head'); const me = String(kpiMe()), R = {}; OWN.dm = [kpiMe()]; OWN.phlebitis = []; for (const k of ['dm', 'pc', 'phlebitis']) { R[k] = []; for (const a of [[null], ['waiting', me], ['waiting', __n[1]], ['approved', me], ['approved', me, 1], ['rejected', me]]) { PUT(k, ...a); await CARDS(); R[k].push(BT(k).join()); } } return R; }""")
        W2, W1 = 'approve:อนุมัติ,reject:ดึงกลับมาแก้', 'approve:อนุมัติ,reject:ตีกลับ'
        X = lambda y: [f'submit:ส่ง{y}และอนุมัติ', W2, W1, 'get:ดาวน์โหลดไฟล์', f'submit:ส่งใหม่และอนุมัติ', f'submit:ส่ง{y}และอนุมัติ']
        C(E + 'H1', o, {'dm': X(''), 'pc': X('แทน'), 'phlebitis': X('')})
        C(E + 'H1 wide', ev("async () => { PUT('pc'); return (await CARDS()).wide; }"), False)
        # H2 the assigned nurse and the admin keep their own rules
        C(E + 'H2', ev("""async () => { const R = {}; for (const w of ['owner', 'none', 'admin']) { AS(w); OWN.dm = [__n[0]]; R[w] = []; for (const a of [[null], ['waiting', __n[0]], ['approved', __n[0]]]) { PUT('dm', ...a); await CARDS(); R[w].push(BT('dm').join()); } } return R; }"""), {'owner': ['submit:ส่งหัวหน้าตรวจ', '', 'get:ดาวน์โหลดไฟล์'], 'none': ['', '', ''], 'admin': ['', '', '']})
        # H3 send, then the approval question follows at once: yes approves, no leaves it waiting and says so
        C(E + 'H3', ev("""async () => { AS('head'); const K = [kpiP1SubmitDoc, kpiP1ReviewDoc, kpiDocAuto, Swal.fire, kpiFsKick], R = []; let L; kpiFsKick = () => {}; kpiDocAuto = async (k, f) => { if (f) L.push('pull'); return false; };
          kpiP1SubmitDoc = async k => { L.push('send ' + k); PUT(k, 'waiting', String(kpiMe())); return { ok: true }; }; kpiP1ReviewDoc = async (k, p, a) => { L.push(a + ' ' + k); PUT(k, 'approved', String(kpiMe())); return { ok: true }; };
          try { for (const yes of [true, false]) { L = []; Swal.fire = async x => { L.push(String(x.title)); return { isConfirmed: yes, isDenied: !yes }; }; PUT('phlebitis'); await CARDS(); const e = document.querySelector('#kpiWrap [data-doc="phlebitis"] [data-k="p1-submit"]'); await kpiP1HandleAction('p1-submit', e); await W(60); R.push(L.filter(x => !/ครบ|ยังไม่มี/.test(x))); } } finally { [kpiP1SubmitDoc, kpiP1ReviewDoc, kpiDocAuto, Swal.fire, kpiFsKick] = K; } return R; }"""), [['pull', 'send phlebitis', 'อนุมัติเอกสารนี้?', 'approve phlebitis', 'อนุมัติเอกสารแล้ว'], ['pull', 'send phlebitis', 'อนุมัติเอกสารนี้?', 'ส่งแล้ว ยังไม่ได้อนุมัติ']])
        # H4 no Google Drive address yet: looking, exporting and forms work; only Drive files and sending ask for it
        C(E + 'H4', ev("""async () => { AS('owner'); OWN.dm = [__n[0]]; PUT('dm'); kpiP1State.myDriveEmail = ''; const K = [kpiP1EnsureDriveEmail, kpiOpenDzDoc], R = {}; let n = 0, op = 0; kpiP1EnsureDriveEmail = async () => { n++; return false; }; kpiOpenDzDoc = () => { op++; }; try { for (const k of ['dz-doc', 'dz-gdocs', 'p1-submit']) { n = 0; await CARDS(); const b = document.querySelector(`#kpiWrap [data-doc="dm"] [data-k="${k}"]`); b.click(); await W(80); R[k] = n; } R.open = op; } finally { [kpiP1EnsureDriveEmail, kpiOpenDzDoc] = K; } await CARDS(); R.note = /เปิดดูและแก้เอกสารได้เลย/.test(document.getElementById('kpiWrap').textContent); return R; }"""), {'dz-doc': 0, 'dz-gdocs': 1, 'p1-submit': 1, 'open': 1, 'note': True})
        # H5 the list of owners could not be read: never told "no permission"; it is read again
        C(E + 'H5', ev("""async () => { const K = [kpiDocOwnersMap, kpiDocOwnersLoad], R = []; let n = 0; kpiDocOwnersLoad = async () => { n++; }; try { for (const w of ['owner', 'none']) { AS(w); kpiDocOwnersMap = null; n = 0; __er = []; STUB(true); kpiOpenDzDoc(GV('dm')); await W(20); STUB(false); R.push([__er.join(), n]); } } finally { [kpiDocOwnersMap, kpiDocOwnersLoad] = K; } return R; }"""), [['ยังอ่านสิทธิ์เอกสารไม่สำเร็จ', 1]] * 2)
        # H6 work of others does not become a duty of the head: no pulling of figures, no alarm
        C(E + 'H6', ev("() => { AS('head'); OWN.dm = [kpiMe()]; OWN.phlebitis = []; return ['dm', 'pc', 'phlebitis'].map(k => [kpiP1Doer(k), kpiP1Duty(k)]); }"), [[True, True], [True, False], [True, True]])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-956 CASES PASSED')
