#!/usr/bin/env python3
# .911 festival OT days follow the range in ⚙️ ตั้งค่าขอวันหยุดเทศกาล · Reviewer fixture (fake data · no network)
# F1 default range → OT days = days in range only   F2 custom range (Dec 29 – Jan 4 · Apr 10 – 17)
# F3 per-year override list still wins             F4 settings: moving the range moves the day list (unless edited by hand)
# F5 festival OT document counts บ/ด of a nurse on a day inside the new range
# Pass = "ALL FEST-911 CASES PASSED"
import argparse, os, sys
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html)
fails = []
def F(m): fails.append(m); print('F911_FAIL ' + m)
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); pg = br.new_page(); pg.clock.install(time='2026-12-22T10:00:00+07:00')
        pg.route('**/*', lambda r: r.continue_() if r.request.url.startswith('file:') else r.abort())
        pg.goto('file://' + path); pg.clock.run_for(1500)
        pg.evaluate("() => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none'; state.requestWindow = { fest: { ny: ['12-31', '01-01'], sk: ['04-13', '04-15'] }, festDays: {} }; }")
        T = lambda y, m, d: pg.evaluate("([y, m, d]) => isFestOTDay(y, m, d)", [y, m, d])
        f1 = [T(2569, 12, 30), T(2569, 12, 31), T(2570, 1, 1), T(2570, 1, 2), T(2570, 4, 12), T(2570, 4, 13), T(2570, 4, 15), T(2570, 4, 16)]
        print(f'[{eng}] F1 {f1}')
        if f1 != [False, True, True, False, False, True, True, False]: F(f'F1 {eng} {f1}')
        pg.evaluate("() => { state.requestWindow.fest = { ny: ['12-29', '01-04'], sk: ['04-10', '04-17'] }; }")
        f2 = [T(2569, 12, 28), T(2569, 12, 29), T(2570, 1, 4), T(2570, 1, 5), T(2570, 4, 10), T(2570, 4, 17), T(2570, 4, 18)]
        n2 = pg.evaluate("() => [festDaysOf(2570, 'ny').length, festDaysOf(2570, 'sk').length]")
        print(f'[{eng}] F2 {f2} count={n2}')
        if f2 != [False, True, True, False, True, True, False] or n2 != [7, 8]: F(f'F2 {eng} {f2} {n2}')
        pg.evaluate("() => { state.requestWindow.festDays = { '2570': { ny: ['2027-01-02'] } }; }")
        f3 = [T(2569, 12, 31), T(2570, 1, 2), T(2570, 4, 12)]
        print(f'[{eng}] F3 {f3}')
        if f3 != [False, True, True]: F(f'F3 {eng} {f3}')
        pg.evaluate("() => { state.requestWindow.festDays = {}; }")
        # F4 settings draft follows the range
        f4 = pg.evaluate("""() => { window.renderRequestDay = () => {}; drFestView = { yBE: 2570, cfg: { fest: { ny: ['12-29', '01-04'], sk: ['04-10', '04-17'] }, days: { ny: festDaysOf(2570, 'ny'), sk: festDaysOf(2570, 'sk') } } };
          const C = drFestView.cfg, mk = (id, v) => { const s = document.createElement('select'); s.id = id; const o = document.createElement('option'); o.value = v; o.textContent = v; s.appendChild(o); s.value = v; document.body.appendChild(s); };
          mk('fcR_ny1d', '2'); mk('fcR_ny1m', '1'); drFestCfgMd('ny', 1); const a = C.days.ny.slice();
          C.days.sk = C.days.sk.filter(x => x !== '2027-04-12'); mk('fcR_sk1d', '20'); mk('fcR_sk1m', '4'); drFestCfgMd('sk', 1);
          return { ny: a, sk: C.days.sk.length, skHas20: C.days.sk.includes('2027-04-20') }; }""")
        print(f'[{eng}] F4 {f4}')
        if f4['ny'] != ['2026-12-29', '2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02'] or f4['skHas20'] or f4['sk'] != 7: F(f'F4 {eng} {f4}')
        # F5 festival duty count with a บ inside the new range
        f5 = pg.evaluate("""() => { state.requestWindow.fest = { ny: ['12-29', '01-04'], sk: ['04-10', '04-17'] };
          state.year = 2570; state.month = 1; const n = state.nurses.find(x => !isHeadRole(x) && !isExt(x));
          for (let d = 1; d <= 31; d++) state.schedule[k(n.id, d)] = 'X'; state.schedule[k(n.id, 4)] = 'บ'; state.schedule[k(n.id, 10)] = 'บ';
          return festDutyCount(n); }""")
        print(f'[{eng}] F5 festDutyCount={f5}')
        if f5 != 1: F(f'F5 {eng} {f5}')
        br.close()
if fails: print(f'FEST-911 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL FEST-911 CASES PASSED')
