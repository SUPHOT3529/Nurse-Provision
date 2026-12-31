#!/usr/bin/env python3
# .963 one patient, one disease, one assessment a month; several diseases must all be assessed · Reviewer fixture (fake data · no network)
# D1 two diseases, one assessed = not complete, the missing one is named   D2 both assessed (same day or different days) = complete   D3 pressure injury counts as a disease, built-in and custom diseases too
# D4 records from before the tab log count for every built-in disease   D5 a late admission stays exempt, also half assessed   D6 discharge: the discharge month needs every disease, earlier months any assessment
# D7 to-do line, my cases and team page name what is left   D8 the form marks the finished disease, opens the missing one, saving says what is left, then that all is done; a second assessment is not blocked
# D9 marks follow the month, not the day: register button, my-case card, follow-up list (assessed this month without a missed target = not listed), manual says once a month per disease
# Pass = "ALL KPI-963 EVERY-DISEASE CASES PASSED"
import argparse, os, re, sys
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
src = lambda f, k: re.search(k + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP = src('test_915_kpi_link.py', 'SETUP'); DATA = src('test_942_keep_input.py', 'DATA'); SWAL = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K963_FAIL {n} expected {exp}')
MORE = r"""() => { const t = kpiToday(), M = t.slice(0, 7); window.M = M; const pm = new Date(Date.UTC(+M.slice(0, 4), +M.slice(5) - 2, 5)).toISOString().slice(0, 10); window.PM = pm.slice(0, 7);
  window.R = (id, dz, x) => Object.assign({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วย' + id, admit_date: M + '-01', nurse_id: __n[0], diseases: dz, hapi: {}, old_src: 'ไม่มี', new_status: 'ติดตามอยู่', bi: null, braden: null }, x);
  window.EV = (id, d, tabs, dz, x) => kpiDailyPut(Object.assign({ id: id + d, record_id: id, d, dz: Object.assign({ _logs: tabs.map(tab => ({ t: '08:00', tab, lv: 's' })) }, dz) }, x));
  window.SET = rows => { kpiRows = rows; kpiDaily.clear(); }; window.K = r => { const e = kpiP1CheckMonthlyEval(r, kpiNowYm()); return [e.ok, e.reason]; }; }"""
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        pg = br.new_page(viewport={'width': 1366, 'height': 860}, timezone_id='Asia/Bangkok'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=SWAL) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:')) else r.abort())
        pg.clock.set_fixed_time('2026-12-20T10:00:00+07:00')
        pg.goto('file://' + path); pg.wait_for_timeout(1500); pg.evaluate(SETUP, ['owner', False, {}]); pg.evaluate(DATA); pg.evaluate("() => switchTab('kpi')"); pg.wait_for_timeout(300)
        pg.evaluate(MORE); S = lambda js: pg.evaluate('async () => { ' + js + ' }'); D = "const r = R('1', ['_dm', '_stroke']); SET([r]); "
        C(E + 'D1', S(D + "const o = [K(r)]; EV('1', M + '-10', ['_dm']); o.push(K(r)); return o;"), [[False, 'ยังไม่ประเมินเดือนนี้'], [False, 'ยังไม่ประเมิน: Stroke HA']])
        C(E + 'D2', S(D + "EV('1', M + '-10', ['_dm']); EV('1', M + '-12', ['_stroke']); const o = [K(r)[0]]; SET([r]); EV('1', M + '-10', ['_dm', '_stroke']); o.push(K(r)[0]); EV('1', M + '-15', ['_dm']); o.push(K(r)[0]); return o;"), [True, True, True])
        C(E + 'D3', S("""state.orgInfo.kpiCfg = Object.assign({}, state.orgInfo.kpiCfg, { dz: [{ id: 'zz', name: 'โรคทดสอบ', code: 'ZZ', items: [{ id: 'n', label: 'ค่า ก', type: 'num' }] }] }); const r = R('1', ['_dm', 'zz'], { bi: 8, braden: 13 }); SET([r]); const o = [];
          EV('1', M + '-10', ['_dm']); o.push(kpiEvMiss(r, kpiRange(kpiNowYm()))); EV('1', M + '-11', ['pi'], {}, { bi: 9 }); o.push(kpiEvMiss(r, kpiRange(kpiNowYm()))); EV('1', M + '-12', ['zz'], { zz: { n: '5' } }); o.push(kpiEvMiss(r, kpiRange(kpiNowYm()))); return o;""") if pg.evaluate("() => typeof kpiEvMiss === 'function'") else 'no kpiEvMiss', [['pi', 'zz'], ['zz'], []])
        C(E + 'D4', S(D + "kpiDailyPut({ id: 'o', record_id: '1', d: M + '-10', dz: { _dm: { dtx: '100' } } }); return K(r)[0];"), True)
        C(E + 'D5', S("const r = R('1', ['_dm', '_stroke'], { admit_date: M + '-30' }), o = []; SET([r]); o.push(K(r)[0]); EV('1', M + '-30', ['_dm']); o.push(K(r)[0]); r.admit_date = M + '-05'; o.push(K(r)[0]); return o;"), [True, True, False])
        C(E + 'D6', S("""const r = R('1', ['_dm', '_stroke'], { admit_date: PM + '-05' }), q = () => { const x = kpiP1CanDischarge(r); return [x.allowed, x.missing.length, /Stroke/.test(x.missing.join())]; }, o = []; SET([r]); o.push(q()); EV('1', PM + '-10', ['_dm']); o.push(q());
          EV('1', M + '-10', ['_dm']); o.push(q()); EV('1', M + '-11', ['_stroke']); o.push(q()); return o;"""), [[False, 2, False], [False, 1, False], [False, 1, True], [True, 0, False]])
        C(E + 'D7', S("""const a = R('1', ['_dm', '_stroke']), b = R('2', ['_dm']); SET([a, b]); EV('1', M + '-10', ['_dm']); EV('2', M + '-10', ['_dm']); const ev = kpiTodoFor(__n[0], false).filter(x => x.g === 'ev' || x.g === 'stk').map(x => /เหลือ Stroke/.test(x.x));
          kpiView = 'my'; await renderKpi(); const t = document.getElementById('kpiWrap').innerText; const d = document.createElement('div'); kpiTeamNurse = __n[0]; d.innerHTML = kpiTeamHTML(); kpiTeamNurse = 'all'; return [ev, /1\\s*\\/\\s*2/.test(t), /เหลือ Stroke/.test(d.textContent)];"""), [[True], True, True])
        C(E + 'D9', S("""const Z = { id: 'zz', name: 'โรคทดสอบ', code: 'ZZ', items: [{ id: 'n', label: 'ค่า ก', type: 'num', tg: { op: 'ge', a: '5' } }] }; state.orgInfo.kpiCfg = Object.assign({}, state.orgInfo.kpiCfg, { dz: [Z] });
          SET([R('1', ['zz']), R('2', ['zz', '_dm']), R('3', ['zz']), R('4', ['zz'])]); EV('1', M + '-10', ['zz'], { zz: { n: '7' } }); EV('2', M + '-11', ['zz'], { zz: { n: '8' } }); EV('3', M + '-12', ['zz'], { zz: { n: '1' } });
          const T = h => { const d = document.createElement('div'); d.innerHTML = h; return d; }, reg = kpiRows.map(r => /✓/.test(T(kpiDailyCell(r)).textContent));
          kpiView = 'dash'; kpiGv = 'zz'; await renderKpi(); const wl = [...document.querySelectorAll('.kd-wr')].map(b => b.dataset.id); kpiGv = 'all'; kpiView = 'my'; await renderKpi(); const my = [...document.querySelectorAll('.my-c')].sort((x, y) => x.dataset.id - y.dataset.id).map(b => b.querySelector('.my-s').textContent);
          return [reg, wl, my];"""), [[True, False, True, False], ['3', '4'], ['✓ ครบเดือนนี้', 'เหลือ เบาหวาน (DM)', '✓ ครบเดือนนี้', 'ยังไม่ประเมิน']])
        C(E + 'D9 wording', [w for w in ('บันทึกวันละ 1 ครั้ง', '<small>รายวัน</small>', 'กดประเมินรายวัน', 'ประเมินวันนี้แล้วกี่ราย') if w in open(path, encoding='utf-8').read()], [])
        S(D + "r.hapi = {}; EV('1', M + '-10', ['_dm']); await OPEN('1');"); pg.wait_for_timeout(400)
        OK = "[...document.querySelectorAll('#dyBox [data-k=\"dytab\"]')].filter(b => b.querySelector('.dy-ok')).map(b => b.dataset.v)"
        C(E + 'D8 form', S("return [" + OK + ", kpiDyTab];"), [['_dm'], '_stroke'])
        if a.shots: pg.screenshot(path=a.shots + '_form.png')
        SAVE = "document.querySelector('input[name=dyCs]').click(); document.querySelector('#dyBox [data-k=\"dy-save\"]').click(); await W(500); const t = Swal.getHtmlContainer().textContent; "
        C(E + 'D8 left', S(D + "await OPEN('1'); TAB('_dm'); Z('dmDtx', '77'); " + SAVE + "return [/ยังเหลือ: Stroke/.test(t), K(kpiRows[0])[0]];"), [True, False])
        if a.shots: pg.wait_for_timeout(300); pg.screenshot(path=a.shots + '_saved.png')
        C(E + 'D8 all', S("Swal.close(); await W(300); await OPEN('1'); const tab = kpiDyTab; TAB('_stroke'); " + SAVE + "Swal.close(); return [tab, /ครบทุกโรคแล้ว/.test(t), K(kpiRows[0])[0]];"), ['_stroke', True, True])
        C(E + 'D8 again', S("await W(300); await OPEN('1'); TAB('_dm'); Z('dmDtx', '80'); const n = __w.length; " + SAVE + "Swal.close(); return [__w.length > n, K(kpiRows[0])[0]];"), [True, True])
        if a.shots:   # pictures of the disease dashboard, register and team page
            S("Swal.close(); const L = [1, 2, 3, 4].map(i => R('' + i, i === 2 ? ['zz', '_dm'] : ['zz'], i === 4 ? { admit_date: M + '-02' } : {})); SET(L); EV('1', M + '-10', ['zz'], { zz: { n: '5' } }); EV('2', M + '-10', ['_dm']); EV('3', M + '-12', ['zz'], { zz: { n: '7' } });")
            for v, g in (('dash', 'zz'), ('reg', 'zz'), ('team', 'all')):
                S(f"kpiView = '{v}'; kpiGv = '{g}'; kpiTeamNurse = '{v}' === 'team' ? __n[0] : 'all'; await renderKpi();"); pg.wait_for_timeout(1500); pg.screenshot(path=a.shots + f'_{v}.png')
        C(E + 'errors', errs, []); br.close()
if fails: print(f'{len(fails)} FAILED: {fails[:12]}'); sys.exit(1)
print('ALL KPI-963 EVERY-DISEASE CASES PASSED')
