#!/usr/bin/env python3
# .953 the 7 documents that carry a patient list open only for the nurse the head assigned, the head and the ward admin · Reviewer fixture (fake patients, nothing leaves the page)
# R1 document cards: an unassigned nurse has no draft / open / export button on the 7 cards and reads why; the assigned nurse keeps them on the own card only; head and admin keep all 7 (390 and 1366 px, no side scroll)   R2 calling the document window or its PDF directly is refused with one plain message for everybody else, and opens for the three who may
# R3 taking the document away closes it at once, giving it back opens it   R4 a returned document: the assigned nurse still has the correct-it button, others do not   R5 the file sent to the ward Drive is still made for the assigned nurse and the head; for others nothing is made and no message pops up   R6 the 5 ward-level documents behave as before   R7 admin opens but is not the one who edits
# Pass = "ALL KPI-953 CASES PASSED"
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
    if got != exp: fails.append(n); print(f'K953_FAIL {n} expected {exp}')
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
        if not ev("() => typeof kpiCanAccessDzDoc === 'function' && typeof kpiP1DocCardHTML === 'function'"): print('K953_FAIL not in this build'); fails.append('R0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300); ev(HELP, MINE); may = lambda w, k: w in ('head', 'admin') or (w == 'owner' and k in MINE); T = 'เปิดเอกสารนี้ไม่ได้'
        # R1 · R6
        for w in (1366, 390):
            pg.set_viewport_size({'width': w, 'height': 844})
            for who in ('none', 'owner', 'head', 'admin'):
                o = ev("async w => { AS(w); return CARDS(); }", who)
                C(E + f'R1 {who} {w}', [[k for k in SEVEN if (o.get(k) or ['', 0])[0][:2] == '11'], [k for k in SEVEN if (o.get(k) or ['', 0])[1]], [k for k in SEVEN if '1' in (o.get(k) or [''])[0]], o['wide'], o['over']], [[k for k in SEVEN if may(who, k)], [k for k in SEVEN if not may(who, k)], [k for k in SEVEN if may(who, k)], False, False])
                C(E + f'R6 {who} {w}', [[(o.get(k) or ['?'])[0], (o.get(k) or ['', '?'])[1]] for k in WARD], [['0000', False]] * 5)
        pg.set_viewport_size({'width': 1366, 'height': 844})
        # R2
        for who in ('none', 'owner', 'head', 'admin'):
            C(E + f'R2 {who}', ev("async ([w, L]) => { AS(w); const o = {}; for (const k of L) o[k] = await CALL(k); return o; }", [who, SEVEN]), {k: [1, 1, 0, 0, ''] if may(who, k) else [0, 0, 1, 1, T] for k in SEVEN})
        # R3
        C(E + 'R3', ev("async () => { AS('owner'); const o = [], a = OWN.dm; o.push((await CALL('dm'))[0]); OWN.dm = []; o.push((await CALL('dm'))[0], (await CARDS()).dm[0]); OWN.dm = a; o.push((await CALL('dm'))[0], (await CARDS()).dm[0]); return o; }"), [1, 0, '0000', 1, '1111'])
        # R4
        C(E + 'R4', ev("""async () => { kpiP1State.submissions = [{ perm_key: 'dm', period_key: kpiP1Pk('dm', kpiP1PeriodKey(kpiYm)), status: 'rejected', version_no: 1, fy_be: 2570, submitted_by: __n[0], reviewed_at: '2026-12-25T02:41:07Z', review_note: 'x', snapshot_json: {} }]; const o = {};
          for (const w of ['none', 'owner', 'head', 'admin']) { AS(w); await CARDS(); const c = document.querySelector('#kpiWrap .kp1-doc-grid [data-doc="dm"]'); o[w] = [[...c.querySelectorAll('.kp1-btn[data-k="dz-doc"]')].length, [...c.querySelectorAll('.kp1-fbtn[data-k="dz-doc"]')].length]; } kpiP1State.submissions = []; return o; }"""), {'none': [0, 0], 'owner': [1, 1], 'head': [0, 1], 'admin': [0, 1]})
        # R5
        for who in ('none', 'owner', 'head'):
            C(E + f'R5 {who}', ev("""async ([w, L]) => { AS(w); __er = []; STUB(true); const o = []; for (const k of L) { const out = []; kpiFsWin = out; let p; try { p = kpiDzPreviewPdf(GV(k)); } finally { kpiFsWin = null; } await p; if (out.length === 1 && /\\.pdf$/.test(out[0].fn) && typeof out[0].html === 'function') o.push(k); } STUB(false); return [o, __er.length, __op > 99]; }""", [who, SEVEN]), [[k for k in SEVEN if may(who, k)], 0, False])
        # R7
        C(E + 'R7', ev("L => { const o = {}; for (const w of ['admin', 'owner', 'head']) { AS(w); o[w] = L.filter(k => kpiP1Doer(k)); } return o; }", SEVEN), {'admin': [], 'owner': [k for k in SEVEN if k in MINE], 'head': SEVEN})
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-953 CASES PASSED')
