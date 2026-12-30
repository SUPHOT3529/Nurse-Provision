#!/usr/bin/env python3
# .912 cut บ / ด of a festival day from festival OT · Reviewer fixture (fake data · no network)
# C1 no cut = same as .911   C2 cut บ → no festival pay, back to normal บ/ด pay, may be red again   C3 cut ด   C4 cut both: nobody is paid (.961: the head follows the nurses' rule, only บ/ด)
# C5 settings screen: tap → save → stored → reopen keeps → tap back clears   C6 removing the day drops its cut   C7 Request Day settings save keeps it
# C9 table fits its card on 360–1366 px (widest font)   C8 every other day untouched
# Pass = "ALL FEST-912 CASES PASSED"
import argparse, os, sys
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'F912_FAIL {n} expected {exp}')
SET = """(cut) => { state.requestWindow.festDays = { '2570': cut ? { cut } : {} };
  const o = {}; for (const [nm, n] of [['rn', window.__rn], ['hd', window.__hd]]) { state.otRed = {}; const c = computeOTForNurse(n.id);
    o[nm] = [festDutyCount(n), [1, 2, 3].map(d => festParts(n, d).join('')).join('|'), festBlackBD(n, 0), c.split.bdShifts, festNoRed(n, 2, 'บ'), festNoRed(n, 3, 'ด'), festNoRed(n, 1, 'ช')]; } return o; }"""
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); pg = br.new_page(viewport={'width': 390, 'height': 844}); pg.clock.install(time='2026-12-22T10:00:00+07:00')
        errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.route('**/*', lambda r: r.continue_() if r.request.url.startswith('file:') else r.abort())
        pg.goto('file://' + path); pg.clock.run_for(2000)
        pg.evaluate("""() => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
          currentLocalUser = { id: 'u', role: 'head', username: 'h', active: true }; window.hasEditAccess = () => true; window.drCanManage = () => true; window.saveAll = async () => {}; window.Swal = { fire: async () => ({}), close() {}, isVisible: () => false, mixin: () => window.Swal };
          state.requestWindow = { fest: { ny: ['12-29', '01-04'], sk: ['04-13', '04-15'] }, festDays: {} }; state.year = 2570; state.month = 1;
          __rn = state.nurses.find(x => !isHeadRole(x) && !isExt(x) && bdRateFor(x) > 0); __hd = state.nurses.find(x => isHeadRole(x));
          for (const n of [__rn, __hd]) for (let d = 1; d <= 31; d++) { state.schedule[k(n.id, d)] = 'X'; delete state.otShift?.[k(n.id, d)]; }
          state.schedule[k(__rn.id, 1)] = 'ช'; state.schedule[k(__rn.id, 2)] = 'บ'; state.schedule[k(__rn.id, 3)] = 'ด'; state.schedule[k(__rn.id, 10)] = 'บ';
          state.schedule[k(__hd.id, 1)] = 'ช'; state.schedule[k(__hd.id, 2)] = 'ชบ'; }""")
        E = f'[{eng}] '
        C(E + 'C1', pg.evaluate(SET, None), {'rn': [2, '|บ|ด', 2, 1, True, True, False], 'hd': [1, '|บ|', 1, 0, True, True, False]})
        C(E + 'C2', pg.evaluate(SET, {'2027-01-02': 'บ'}), {'rn': [1, '||ด', 1, 2, False, True, False], 'hd': [0, '||', 0, 0, False, True, False]})
        C(E + 'C3', pg.evaluate(SET, {'2027-01-03': 'ด'}), {'rn': [1, '|บ|', 1, 2, True, False, False], 'hd': [1, '|บ|', 1, 0, True, False, False]})
        C(E + 'C4', pg.evaluate(SET, {'2027-01-02': 'บด', '2027-01-03': 'บด'}), {'rn': [0, '||', 0, 3, False, False, False], 'hd': [0, '||', 0, 0, False, False, False]})
        pg.evaluate("() => { state.requestWindow.festDays = {}; switchTab('requests'); drFestStats(2570, 'ny'); drFestCfgToggle(); }"); pg.clock.run_for(1000)
        B = lambda iso, s: pg.locator(f'.fc-c[data-ev-click-0="{iso}"][data-ev-click-1="{s}"]')
        def tap(l): l.scroll_into_view_if_needed(); l.click(); pg.clock.run_for(400)
        for w in (360, 390, 820, 1024, 1101, 1130, 1180, 1279, 1280, 1366):
            pg.set_viewport_size({'width': w, 'height': 844}); pg.clock.run_for(200)
            pg.evaluate("() => document.head.appendChild(Object.assign(document.createElement('style'), { textContent: '*{font-family:\"DejaVu Sans\",Loma,sans-serif!important}' }))")   # widest font on CI
            C(E + f'C9 fit {w}', pg.evaluate("() => [...document.querySelectorAll('.fc-fest')].every(f => f.querySelector('.fc-t').getBoundingClientRect().right <= f.getBoundingClientRect().right)"), True)
        pg.set_viewport_size({'width': 390, 'height': 844}); pg.clock.run_for(200)
        tap(B('2026-12-30', 'บ')); tap(B('2027-01-01', 'ด')); tap(B('2027-01-01', 'บ'))
        tap(pg.locator('[data-ev-click="h409"]')); C(E + 'C5a', pg.evaluate("() => state.requestWindow.festDays"), {'2570': {'cut': {'2026-12-30': 'บ', '2027-01-01': 'บด'}}})
        C(E + 'C8', pg.evaluate("() => [[2569,12,30,'บ'],[2569,12,30,'ด'],[2569,12,31,'บ'],[2570,1,1,'บ'],[2570,1,1,'ด'],[2570,1,2,'ด'],[2570,4,13,'บ'],[2570,1,5,'บ']].map(x => isFestPay(...x))"), [False, True, True, False, False, True, True, False])
        pg.evaluate("() => drFestCfgToggle()"); pg.clock.run_for(500)
        C(E + 'C5b', pg.evaluate("() => [...document.querySelectorAll('.fc-c.off')].map(b => b.dataset.evClick0 || b.getAttribute('data-ev-click-0') + b.textContent)"), ['2026-12-30บ', '2027-01-01บ', '2027-01-01ด'])
        tap(B('2027-01-01', 'บ')); tap(B('2027-01-01', 'ด')); tap(pg.locator('.fc-x[data-ev-click-1="2026-12-30"]')); tap(pg.locator('[data-ev-click="h409"]'))
        fd = pg.evaluate("() => state.requestWindow.festDays['2570']"); C(E + 'C6', ['cut' in fd, len(fd['ny'])], [False, 6])
        pg.evaluate("async () => { state.requestWindow.festDays = { '2570': { cut: { '2027-01-02': 'บ' } } }; drwDraft = JSON.parse(JSON.stringify(Object.assign({ rounds: {} }, drCfg()))); drwEditKey = null; await drwSave(); }")
        C(E + 'C7', pg.evaluate("() => state.requestWindow.festDays"), {'2570': {'cut': {'2027-01-02': 'บ'}}})
        C(E + 'overflow', pg.evaluate("() => document.documentElement.scrollWidth <= innerWidth"), True); C(E + 'errors', errs, [])
        br.close()
if fails: print(f'FEST-912 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL FEST-912 CASES PASSED')
