#!/usr/bin/env python3
# .964 automatic scheduling gives no nights to the head nurse; the head can still enter them · Reviewer fixture (fake staff · no network)
# N1 the real ⚡ button (dialog → arrange), both modes, several times: head has no ด / ชด, still works ช / บ, the other nurses cover every night, shared evenly
# N2 "fill empty cells": nights entered by the head stay exactly as entered (also three in a row), nothing added   N3 "clear and arrange again": a locked night stays, no other night
# N4 too few nurses: head still has no night, the missing nights are reported   N5 automatic refill after a Request Day   N6 the head enters a night by hand   N7 dialog and guide say so
# Pass = "ALL NIGHT-964 CASES PASSED"
import argparse, os
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; swal = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'N964_FAIL {n} expected {exp}')
JS = r"""() => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  currentLocalUser = { id: 'u', role: 'head', nurseId: 'HEAD', username: 'h', active: true }; window.hasEditAccess = () => true; window.saveAll = async () => {}; window.persistAll = async () => {}; window.shouldForcePwChange = () => false;
  window.CREW = (rn, aide) => { const mk = (id, position, order) => ({ id, name: id, position, order, active: true }); state.nurses = [mk('HEAD', 'หัวหน้าหอผู้ป่วย', 1)]; for (let i = 1; i <= rn; i++) state.nurses.push(mk('RN' + i, 'พยาบาลวิชาชีพ', 1 + i)); for (let i = 1; i <= aide; i++) state.nurses.push(mk('PN' + i, 'ผู้ช่วยพยาบาล', 50 + i)); };
  window.CLEAR = () => { for (const s of ['schedule', 'otSchedule', 'otRed', 'pinnedShifts', 'leaves', 'requestApplied', 'autoFill', 'otCover']) state[s] = {}; state.year = 2570; state.month = 2; refreshAllViews(); };
  window.NIGHTS = id => { const L = []; for (let d = 1; d <= 28; d++) if (dayParts(id, dateOf(d)).includes('ด')) L.push(d); return L; };
  window.OUT = () => { const R = state.nurses.filter(n => /^RN/.test(n.id)), N = R.map(n => NIGHTS(n.id).length), H = [...Array(28)].flatMap((_, d) => dayParts('HEAD', dateOf(d + 1))); let need = 0, left = 0; const P = state.nurses.filter(n => grpKey(n) === 'jad'); for (let d = 1; d <= 28; d++) left += Math.max(0, groupNeedLeft(P, d, 'jad')['ด']);
    return { head: NIGHTS('HEAD'), work: H.length, spread: Math.max(...N) - Math.min(...N), min: Math.min(...N), left }; }; }"""
t = open(path, encoding='utf-8').read()
if 'ไม่ลงเวรดึก (ด / ชด) ให้หัวหน้าหอ' not in t: print('N964_FAIL not in this build'); raise SystemExit(1)
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); pg = br.new_page(viewport={'width': 1366, 'height': 768}); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); E = f'[{eng}] '; ev = pg.evaluate
        pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=swal) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith('file:') else r.abort())
        pg.goto('file://' + path); pg.wait_for_timeout(1500); ev(JS); ev("() => { CREW(16, 6); switchTab('schedule'); CLEAR(); }")
        def run(mode):   # the real button and its dialog
            ev("() => { window.__done = null; Promise.resolve(runAutoScheduleV4()).then(() => { __done = 1; }); }"); pg.wait_for_selector('input[name=asMode]', timeout=8000); t = ev("() => document.querySelector('.swal2-html-container').textContent")
            pg.check(f'input[name=asMode][value={mode}]'); pg.click('.swal2-confirm'); pg.wait_for_function('() => __done === 1', timeout=90000); pg.wait_for_timeout(400)
            r = ev("() => document.querySelector('.swal2-popup').textContent"); ev("() => Swal.close()"); pg.wait_for_timeout(350); return t, r
        for i, m in enumerate(('fill', 'fresh', 'fresh')):
            if m == 'fill': ev("() => CLEAR()")
            txt, _ = run(m); o = ev("() => OUT()"); print(o)
            C(f'{E}N1 {m} {i + 1}', [o['head'], o['work'] >= 8, o['left'], o['min'] >= 3, o['spread'] <= 3], [[], True, 0, True, True])
        C(E + 'N7 dialog', 'ไม่ลงเวรดึกให้หัวหน้าหอ' in txt, True)
        for own in ({10: 'ด', 20: 'ชด'}, {5: 'ด', 6: 'ด', 7: 'ด'}):
            ev("o => { CLEAR(); for (const d in o) setShift('HEAD', +d, o[d]); }", own); run('fill')
            C(f'{E}N2 own nights {list(own)}', ev("o => [NIGHTS('HEAD'), Object.keys(o).map(d => getShift('HEAD', +d))]", own), [sorted(own), list(own.values())])
        ev("() => { CLEAR(); setShift('HEAD', 12, 'ด'); state.pinnedShifts[k('HEAD', 12)] = 'ด'; setShift('HEAD', 15, 'ด'); }"); run('fresh'); C(E + 'N3 locked night', ev("() => [NIGHTS('HEAD'), getShift('HEAD', 12)]"), [[12], 'ด'])
        ev("() => { CREW(7, 3); CLEAR(); setShift('HEAD', 9, 'ด'); }"); _, r = run('fill'); o = ev("() => OUT()"); print(o); C(E + 'N4 few nurses', [o['head'], ev("() => getShift('HEAD', 9)"), o['left'] > 0, 'ขาด' in r], [[9], 'ด', True, True])
        ev("() => { CREW(16, 6); CLEAR(); }")
        for i in range(3):
            ev("() => { CLEAR(); const P = state.nurses.filter(n => n.active); autoRunBest(P, 'fill', P, 6); }"); o = ev("() => OUT()"); C(f'{E}N5 refill {i + 1}', [o['head'], o['work'] >= 8, o['left']], [[], True, 0])
        ev("() => { CLEAR(); openCellPicker('HEAD', 8, 'reg'); }"); pg.wait_for_timeout(500); B = pg.locator('.cp-b', has_text='ด').filter(visible=True); L = [x.strip() for x in B.all_inner_texts()]; i = next((i for i, x in enumerate(L) if x.split()[0] == 'ด'), None); print('buttons', L)
        if i is not None: B.nth(i).click(); pg.wait_for_timeout(300); pg.locator('.cp-ok').click(); pg.wait_for_timeout(600)
        C(E + 'N6 by hand', ev("() => [getShift('HEAD', 8), NIGHTS('HEAD')]"), ['ด', [8]])
        C(E + 'errors', errs, []); br.close()
C('N7 guide', 'ไม่ลงเวรดึก (ด / ชด) ให้หัวหน้าหอ' in t, True)
print(f'FAILED {len(fails)}' if fails else 'ALL NIGHT-964 CASES PASSED'); raise SystemExit(1 if fails else 0)
