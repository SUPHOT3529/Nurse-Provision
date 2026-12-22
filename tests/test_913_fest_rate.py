#!/usr/bin/env python3
# .913 festival OT rate by position · Reviewer fixture (fake data · no network)
# R1 defaults 1300 / 1040 / 780 by position   R2 an old saved festRate applies to nurses only   R3 settings inputs save per position
# R4 OT table: X เทศกาล per person, group sums and grand total agree   R5 document rate/amount   R6 non-festival month grand total unchanged shape
# Pass = "ALL FEST-913 CASES PASSED"
import argparse, os, sys
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'F913_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); pg = br.new_page(viewport={'width': 390, 'height': 844}); pg.clock.install(time='2026-12-22T10:00:00+07:00')
        errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.route('**/*', lambda r: r.continue_() if r.request.url.startswith('file:') else r.abort())
        pg.goto('file://' + path); pg.clock.run_for(2000); E = f'[{eng}] '
        pg.evaluate("""() => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
          currentLocalUser = { id: 'u', role: 'head', username: 'h', active: true }; window.hasEditAccess = () => true; window.saveAll = async () => {};
          state.requestWindow = { fest: { ny: ['12-29', '01-04'], sk: ['04-13', '04-15'] }, festDays: {} };
          const mk = (id, position, order) => ({ id, name: id, position, order, active: true });
          state.nurses = [mk('HEAD', 'หัวหน้าหอผู้ป่วย', 1), mk('RN', 'พยาบาลวิชาชีพ', 2), mk('TN', 'พยาบาลเทคนิค', 3), mk('PN', 'ผู้ช่วยพยาบาล', 4), mk('AIDE', 'พนักงานช่วยเหลือคนไข้', 5)];
          state.schedule = {}; state.otRed = {}; delete state.otSettings.festRate;
          switchTab('ot'); state.year = 2570; state.month = 1;
          for (const n of state.nurses) for (let d = 1; d <= 31; d++) state.schedule[k(n.id, d)] = n.id === 'HEAD' ? 'ช' : d <= 2 ? 'บ' : d === 3 ? 'ด' : 'X'; }""")
        RT = "() => Object.fromEntries(state.nurses.map(n => [n.id, otFestRate(n)]))"
        C(E + 'R1', pg.evaluate(RT), {'HEAD': 1300, 'RN': 1300, 'TN': 1300, 'PN': 1040, 'AIDE': 780})
        pg.evaluate("() => { state.otSettings.festRate = 1500; }")
        C(E + 'R2', pg.evaluate(RT), {'HEAD': 1500, 'RN': 1500, 'TN': 1500, 'PN': 1040, 'AIDE': 780})
        pg.evaluate("() => { setSchedGroup('all'); renderOT(); }"); pg.clock.run_for(500)
        pg.evaluate("() => { for (const [i, v] of [['rn', 1300], ['pn', 1050], ['other', 790]]) { const e = document.getElementById('otFest-' + i); e.value = v; } liveRecalcOT(); }"); pg.clock.run_for(2000)
        C(E + 'R3', pg.evaluate("() => [state.otSettings.festRate, state.otSettings.festRatePn, state.otSettings.festRateOther]"), [1300, 1050, 790])
        pg.evaluate("() => { state.otSettings.festRatePn = 1040; state.otSettings.festRateOther = 780; renderOT(); }")
        t = pg.evaluate("""() => { const num = x => +x.replace(/[^0-9.-]/g, ''), R = [...document.querySelectorAll('#otTable tbody tr')], cells = r => [...r.cells];
          const c = R.filter(r => r.querySelector('.ot-fest-c')).map(r => cells(r).slice(-2).map(x => num(x.textContent)));
          const last = cells(R[R.length - 1]), span = r => cells(r).reduce((a, x) => a + x.colSpan, 0);
          return { per: c.map(x => x[0]), sum: c.reduce((a, x) => a + x[1], 0), grand: last.slice(-2).map(x => num(x.textContent)), cols: span(R[R.length - 1]) === span(R.find(r => r.querySelector('.ot-fest-c'))) }; }""")
        C(E + 'R4 per person', t['per'], [5200, 3900, 3900, 3120, 2340]); C(E + 'R4 grand total', [t['grand'], t['cols']], [[18460, t['sum']], True])
        C(E + 'R5', pg.evaluate("""async () => { const o = {}; for (const g of ['jad', 'nong']) { const seen = []; const f = CanvasRenderingContext2D.prototype.fillText;
          CanvasRenderingContext2D.prototype.fillText = function (s) { seen.push(String(s)); return f.apply(this, arguments); };
          schedGroupOverride = g; try { await drawScheduleFormCanvas({ ot: true, pay: true, fest: true }); } finally { schedGroupOverride = null; CanvasRenderingContext2D.prototype.fillText = f; }
          o[g] = ['1300', '1040', '780', '3,120.00', '2,340.00', '5,460.00', '13,000.00'].filter(x => seen.includes(x)); } return o; }"""), {'jad': ['1300', '13,000.00'], 'nong': ['1040', '780', '3,120.00', '2,340.00', '5,460.00']})
        C(E + 'R6', pg.evaluate("""() => { state.month = 2; renderOT(); const R = [...document.querySelectorAll('#otTable tbody tr')], sp = r => [...r.cells].reduce((a, x) => a + x.colSpan, 0);
          return [document.querySelectorAll('.ot-fest-c').length, sp(R[R.length - 1]) === sp(R[1])]; }"""), [0, True])
        C(E + 'errors', errs, []); br.close()
if fails: print(f'FEST-913 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL FEST-913 CASES PASSED')
