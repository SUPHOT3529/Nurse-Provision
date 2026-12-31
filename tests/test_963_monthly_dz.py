#!/usr/bin/env python3
# .963 disease assessment once a month per case · Reviewer fixture (fake data · no network)
# M1 one assessment in the month = complete, score from that assessment only   M2 none = 0   M3 admitted in the last 3 days = not counted, unless assessed
# M4 a second assessment is not blocked, still 1/1, score is the average of both   M5 a month without assessment counts 0, register "all" shows months
# M6 cards and register say cases, not days   M7 nurse who sees own cases only: figures from the database (p14); an old database shows "–", never the daily figures
# Pass = "ALL KPI-963 CASES PASSED"
import argparse, os, sys
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K963_FAIL {n} expected {exp}')
SETUP = r"""() => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  const hd = state.nurses.find(x => isHeadRole(x)), ns = state.nurses.filter(x => !isHeadRole(x)); currentLocalUser = { id: 'u1', role: 'head', nurseId: hd.id, active: true, username: 'h' };
  window.shouldForcePwChange = () => false; currentUser = { id: 'u1' }; currentOrgOwnerId = 'org-k'; kpiP1SyncCloud = async () => kpiP1State; kpiRtStart = () => {}; kpiLoad = async () => {}; persistAll = async () => {}; try { localStorage.clear(); } catch (e) {}
  const Z = [{ id: 'dza', name: 'โรคทดสอบ', items: [{ id: 'n', label: 'ค่า ก', type: 'num', tg: { op: 'ge', a: '5' } }, { id: 'y', label: 'ค่า ข', type: 'yn', tg: { v: 'ใช่' } }] }];
  state.orgInfo = Object.assign({}, state.orgInfo, { kpiDocs: {}, kpiCfg: Object.assign({}, (state.orgInfo || {}).kpiCfg, { dz: Z }) }); kpiSeeAll = true; kpiP1State.settings = {};
  window.mk = (id, ad, dc) => ({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วยทดสอบ ' + id, admit_date: ad, discharge_date: dc || null, nurse_id: ns[0].id, diseases: ['dza'], hapi: {}, new_status: 'ติดตามอยู่', braden: null });
  window.ev = (id, d, n, y) => kpiDailyPut({ id: id + d, record_id: id, d, dz: { dza: { n, y } } });
  window.set = (rows, evs) => { kpiRows = rows; kpiDaily.clear(); evs.forEach(e => ev(...e)); };
  window.calc = (m, y = 2570) => { const c = kpiDzCalc({ yBE: y, m }, KC().dz.find(z => z.id === 'dza')); return [c.n, c.need, c.done, c.score]; };
  kpiYm = { yBE: 2570, m: 1 }; kpiView = 'dash'; }"""
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        pg = br.new_page(viewport={'width': 1366, 'height': 860}, timezone_id='Asia/Bangkok'); pg.clock.install(time='2027-02-20T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.route('**/*', lambda r: r.continue_() if r.request.url.startswith('file:') else r.abort())
        pg.goto('file://' + path); pg.clock.run_for(1500); pg.evaluate(SETUP)
        S = lambda js: pg.evaluate('() => { ' + js + ' }')
        C(E + 'M1', S("set([mk('a', '2027-01-01')], [['a', '2027-01-10', 7, 'ใช่']]); return calc(1);"), [1, 1, 1, 100])
        C(E + 'M1 half', S("set([mk('a', '2027-01-01')], [['a', '2027-01-10', 2, 'ใช่']]); return calc(1);"), [1, 1, 1, 50])
        C(E + 'M2', S("set([mk('a', '2027-01-01')], []); return calc(1);"), [1, 1, 0, 0])
        C(E + 'M3', S("""const o = []; [['2027-01-28'], ['2027-01-29'], ['2027-01-29', '2027-01-31'], ['2027-01-29', null, 1]].forEach(([x, d, e]) => { set([mk('a', x, d)], e ? [['a', '2027-01-30', 7, 'ใช่']] : []); o.push(calc(1)); }); return o;"""),
          [[1, 1, 0, 0], [1, 0, 0, None], [1, 1, 0, 0], [1, 1, 1, 100]])
        C(E + 'M4', S("set([mk('a', '2027-01-01')], [['a', '2027-01-10', 7, 'ใช่'], ['a', '2027-01-20', 1, 'ใช่']]); return calc(1);"), [1, 1, 1, 75])
        C(E + 'M5', S("""set([mk('a', '2026-12-05')], [['a', '2026-12-10', 7, 'ใช่'], ['a', '2027-02-10', 7, 'ใช่']]); const z = KC().dz.find(q => q.id === 'dza');
          return [calc(12, 2569), calc(1), calc(2), kpiDzScore(kpiRows[0], z, { lo: '2026-12-05', hi: '9999-12-31' })];"""), [[1, 1, 1, 100], [1, 1, 0, 0], [1, 1, 1, 100], 66.7])
        S("set([mk('a', '2027-01-01'), mk('b', '2027-01-05')], [['a', '2027-01-10', 7, 'ใช่']]); switchTab('kpi');"); pg.clock.run_for(1200); pg.evaluate("async () => { kpiYm = { yBE: 2570, m: 1 }; kpiView = 'dash'; kpiGv = 'dza'; await renderKpi(); }"); pg.clock.run_for(900)   # opening the tab goes back to the present month
        t = pg.evaluate("() => document.getElementById('kpi').innerText") if pg.evaluate("() => !!document.getElementById('kpi')") else pg.evaluate("() => document.body.innerText")
        C(E + 'M6 dashboard', ['1/2 ราย' in t, 'วันคนไข้' in t], [True, False])
        if a.shots: pg.screenshot(path=a.shots + '_dash.png', full_page=False)
        C(E + 'M6 register', S("""const z = KC().dz.find(q => q.id === 'dza'), f = () => { const d = document.createElement('div'); d.innerHTML = kpiDzView(kpiRows, z); return [...d.querySelectorAll('tbody tr')].map(tr => (tr.innerText || tr.textContent).match(/\\d+\\/\\d+(ครั้ง|เดือน|วัน)/)?.[0]); };
          kpiRegAll = false; const x = f(); return x;"""), ['1/1ครั้ง', '0/1ครั้ง'])
        C(E + 'M7', S("""kpiSeeAll = false; kpiScope = { all: false }; currentLocalUser = { id: 'u2', role: 'nurse', nurseId: kpiRows[0].nurse_id, active: true, username: 'n' }; const X = { n: 9, need: 9, done: 6, score: 81.5, tf: 4, tp: 3, tx: 1 }; const o = [kpiNarrow()];
          kpiWardSumGet = () => ({ ex: { dz: { dza: Object.assign({ mo: 1 }, X) } } }); o.push(calc(1)); kpiWardSumGet = () => ({ ex: { dz: { dza: Object.assign({}, X, { need: 270, done: 9, score: 3.1 }) } } }); o.push(calc(1), typeof kpiDzNd === 'function' && kpiDzNd(kpiDzCalc({ yBE: 2570, m: 1 }, KC().dz.find(z => z.id === 'dza')))); return o;"""),
          [True, [9, 9, 6, 81.5], [9, None, None, None], '–'])
        C(E + 'errors', errs, []); br.close()
if fails: print(f'{len(fails)} FAILED: {fails[:12]}'); sys.exit(1)
print('ALL KPI-963 CASES PASSED')
