#!/usr/bin/env python3
# .924 KPI registry = tracked cases only (owner's decision 23 Dec 2026) · Reviewer fixture (fake patients)
# W1 HAPI and per-1,000 rates never use the registry as denominator, blank until ward totals are entered   W2 entry form refuses impossible totals and saves to the 'pi' document   W3 only the responsible nurse and the head (.956) may enter
# W4 IC, Nursing Outcome and ward statistics are not filled from the registry   W5 quarterly survey uses the surveyed count
# W6 old "send to head" button = the approval workflow, hidden for others and once sent   W7 stroke complications left blank are not counted as zero
# Pass = "ALL KPI-924 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
SWAL = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
DATA = r"""async () => { Object.assign(kpiDocOwnersMap, { pi: [__n[0]], _stroke: [__n[0]] }); kpiP1State.loadedAt = 1; kpiP1State.subsOk = true; kpiP1State.myDriveEmail = 'a@b.co';
  const P = (id, x) => Object.assign({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วย' + id, admit_date: '2027-01-02', nurse_id: __n[0], diseases: [], hapi: {}, old_src: 'ไม่มี', new_status: 'ติดตามอยู่' }, x);
  kpiRows = [P('1', { braden: 12, new_status: 'เกิด', new_date: '2027-01-05', new_stage: '2' }), P('2', { braden: 20 }), P('3', { diseases: ['_stroke'], hapi: { stroke: { type: 'Ischemic Stroke (I63)' } } }), P('4', { diseases: ['_stroke'], discharge_date: '2027-01-10', hapi: { stroke: { type: 'Ischemic Stroke (I63)', pneu: 'N', fall: 'Y' } } })];
  kpiDailyOk = true; kpiYm = { yBE: 2570, m: 1 }; await kpiDocCloudLoad(true); }"""
HAPI = "() => { const x = kpiHapiFY(2570).find(r => r.m === 1), c = kpiCalc({ yBE: 2570, m: 1 }); return [x.el, x.rk, x.rd, x.s24, x.pct, c.pdays, c.rate]; }"
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K924_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role):
            cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00'); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=SWAL) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:')) else r.abort())
            pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiPiTotEdit === 'function'"): return None
            pg.evaluate(SETUP, [role, False, {}]); pg.evaluate(DATA); return pg
        pg = page('head')
        if not pg: print('K924_FAIL no .924 functions in this build'); fails.append('W0'); break
        C(E + 'W1 blank', pg.evaluate(HAPI), [None, None, None, 1, None, 0, None])
        C(E + 'W3 admin may not, head may (.956)', pg.evaluate("() => { const u = currentLocalUser, r0 = u.role, o = []; for (const r of ['admin', 'head']) { u.role = r; kpiPiTotEdit(); o.push(Swal.getTitle().textContent.slice(0, 16)); Swal.close(); } u.role = r0; return o; }"), ['ไม่มีสิทธิ์แก้ไข', '✏️ ยอดรวมหอ · มก']); pg.clock.run_for(600)
        C(E + 'W7', pg.evaluate("() => { const c = kpiStrokeCalcRange(kpiRange({ yBE: 2570, m: 1 })); return [[c.pneu, c.cauti, c.pi2, c.fall], kpiGrpStat('_stroke', { yBE: 2570, m: 1 }).rows.filter(x => ['st_4.4', 'st_4.5', 'st_4.7'].includes(x.k)).map(x => x.ok), kpiStrkMiss(kpiRows[3]).slice(-2)]; }"), [[0, None, None, 1], [True, None, False], ['CAUTI', 'แผลกดทับ 2+']])
        C(E + 'W7 no case', pg.evaluate("() => kpiStrokeCalcRange(kpiRange({ yBE: 2569, m: 5 })).pneu"), 0); C(E + 'head errors', pg.errs, []); pg.context.close()
        pg = page('owner'); V = "() => (document.querySelector('.swal2-validation-message') || {}).textContent"
        def fill(**k):
            for i, v in k.items(): pg.fill('#pt_' + i, str(v))
            pg.evaluate("() => Swal.clickConfirm()"); pg.clock.run_for(400); pg.wait_for_timeout(200)
        pg.evaluate("() => { kpiPiTotEdit(); }"); pg.wait_for_selector('#pt_el', state='attached'); pg.clock.run_for(500)
        fill(el=2); C(E + 'W2 fewer than registry', pg.evaluate(V), 'ผู้ป่วยเข้าเกณฑ์น้อยกว่าในทะเบียน (4 ราย)')
        fill(el=100, rk=101); C(E + 'W2 risk over total', pg.evaluate(V), 'กลุ่มเสี่ยงมากกว่าผู้ป่วยเข้าเกณฑ์')
        fill(el=100, rk=10, rd=400); C(E + 'W2 days', pg.evaluate(V), 'วันนอนเกินจำนวนที่เป็นไปได้ (10 ราย × 31 วัน)')
        fill(el=100, rk=10, rd=200); C(E + 'W2 saved', pg.evaluate("() => __S.pi && __S.pi.data.piTot"), {'2570': {'1': {'el': 100, 'rk': 10, 'rd': 200}}}); pg.clock.run_for(3000); pg.wait_for_timeout(200)
        pg.evaluate("() => { Swal.close(); kpiDocCloud.P = Object.assign({}, kpiDocCloud.P, { stat: { v: 's', full: true, data: { stat: { '2570': { months: { '1': { bedDays: 400 } } } } } } }); }"); pg.clock.run_for(600)
        C(E + 'W1 ward totals', pg.evaluate(HAPI), [100, 10, 200, 1, 1, 400, 2.5]); C(E + 'W1 central', pg.evaluate("() => kpiCentralMiss(kpiCentralPlan('pi', '2570-01'))"), [])
        C(E + 'W4', pg.evaluate("() => { const st = kpiDocStore(), i = kpiDocIcEffective(st, 'X', '2570', 1), n = kpiDocNoEffective({ no: {}, ic: {}, icByDept: {} }, '2570', 1), s = kpiDocStatEffMonth({}); return [i.dc, i.days, n.days, n.prevDc, s.total, s.newAdm, s.bedDays]; }"), [''] * 7)
        C(E + 'W5', pg.evaluate("() => { const a = kpiHapiAt('2027-01-15'); kpiDocCloud.P.pi.data.piTot['2570']['1'].sv = 50; const b = kpiHapiAt('2027-01-15'); return [[a.n, a.den, a.pct], [b.n, b.den, b.pct]]; }"), [[1, None, None], [1, 50, 2]])
        C(E + 'W6 owner', pg.evaluate("() => [kpiDzSubKey('pi'), kpiDzSubKey('_stroke'), kpiDzSubKey('_stemi'), typeof kpiDzSendToHead]"), ['pi', '_stroke', '', 'undefined'])
        pg.evaluate("() => { __log.length = 0; window.__w6 = 0; kpiDzSubmit('pi').then(() => { __w6 = 1; }); }")   # .946 asks first when cases are incomplete: wait for that dialog, then "ส่งตรวจเลย"
        for _ in range(100):
            if pg.evaluate("() => { if (!__w6 && Swal.isVisible() && /^(ยังลงไม่ครบ|ยอดส่งส่วนกลางยังไม่ครบ)/.test(Swal.getTitle().textContent)) Swal.clickDeny(); return __w6; }"): break
            pg.clock.run_for(100); pg.wait_for_timeout(100)
        C(E + 'W6 submits', pg.evaluate("() => __log.filter(x => x[0] === 'kpi_doc_submit').map(x => [x[1].p_perm_key, x[1].p_period_key])"), [['pi', '2570-01']])
        C(E + 'W6 once sent', pg.evaluate("() => { kpiP1State.submissions = [{ perm_key: 'pi', period_key: '2570-01', status: 'waiting', version_no: 1 }]; return kpiDzSubKey('pi'); }"), ''); C(E + 'owner errors', pg.errs, []); pg.context.close()
        pg = page('nurse'); C(E + 'W3 W6 nurse', pg.evaluate("() => [kpiDzSubKey('pi'), kpiHapiHTML(kpiYm).includes('p1-pitot')]"), ['', False]); C(E + 'nurse errors', pg.errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-924 CASES PASSED')
