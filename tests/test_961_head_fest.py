#!/usr/bin/env python3
# .961 festival OT of the head nurse = same rule as the nurses (only บ and ด) · Reviewer fixture (fake data · no network)
# H1 owner's case: Dec 28 ชบ, 29 ชบ, 30 ช, 31 X -> festival document shows only บ on 29, one duty   H2 no double pay: that บ is not normal OT
# H3 holiday ชบ: บ festival, ช normal OT   H4 บ kept in the old OT table: festival only   H5 cut บ -> normal OT again   H6 nurse unchanged   H7 document text and total
# Pass = "ALL FEST-961 CASES PASSED"
import argparse, os, sys
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'F961_FAIL {n} expected {exp}')
CASE = """([id, sh, ot, cut]) => { state.schedule = {}; state.otSchedule = {}; state.otRed = {}; state.requestWindow.festDays = cut ? { '2570': { cut } } : {};
  for (const n of state.nurses) for (let d = 1; d <= 31; d++) state.schedule[k(n.id, d)] = 'X';
  for (const d in sh) state.schedule[k(id, +d)] = sh[d]; for (const d in ot) state.otSchedule[k(id, +d)] = ot[d];
  const n = nurseById(id), c = computeOTForNurse(id), f = {}; for (let d = 1; d <= 31; d++) { const p = festParts(n, d).join(''); if (p) f[d] = p; }
  const r = {}; for (let d = 1; d <= 31; d++) { const p = getRedParts(id, d).join(''); if (p) r[d] = p; }
  return { fest: f, duty: festDutyCount(n), red: r, ot: c.otUnits, bd: c.split.bdShifts }; }"""
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); pg = br.new_page(viewport={'width': 1366, 'height': 768}); pg.clock.install(time='2026-12-30T10:00:00+07:00')
        errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.route('**/*', lambda r: r.continue_() if r.request.url.startswith('file:') else r.abort())
        pg.goto('file://' + path); pg.clock.run_for(2000); E = f'[{eng}] '
        pg.evaluate("""() => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
          currentLocalUser = { id: 'u', role: 'head', username: 'h', active: true }; window.hasEditAccess = () => true; window.saveAll = async () => {};
          state.requestWindow = { fest: { ny: ['12-29', '01-03'], sk: ['04-13', '04-15'] }, festDays: {} };
          const mk = (id, position, order) => ({ id, name: id, position, order, active: true });
          state.nurses = [mk('HEAD', 'หัวหน้าหอผู้ป่วย', 1), mk('RN', 'พยาบาลวิชาชีพ', 2)]; state.year = 2569; state.month = 12; switchTab('ot'); state.year = 2569; state.month = 12; }""")
        own = {'28': 'ชบ', '29': 'ชบ', '30': 'ช'}
        ev = lambda *x: pg.evaluate(CASE, list(x))
        g = ev('HEAD', own, {}, None)
        C(E + 'H1', [g['fest'], g['duty']], [{'29': 'บ'}, 1]); C(E + 'H2', [g['red'], g['ot'], g['bd']], [{'28': 'บ'}, 1, 0])
        g = ev('HEAD', {'31': 'ชบ'}, {}, None); C(E + 'H3', [g['fest'], g['red'], g['ot']], [{'31': 'บ'}, {'31': 'ช'}, 1])
        g = ev('HEAD', {'28': 'ช', '29': 'ช'}, {'28': 'บ', '29': 'บ'}, None); C(E + 'H4', [g['fest'], g['ot']], [{'29': 'บ'}, 1])
        g = ev('HEAD', own, {}, {'2026-12-29': 'บ'}); C(E + 'H5', [g['fest'], g['red'], g['ot']], [{}, {'28': 'บ', '29': 'บ'}, 2])
        g = ev('RN', own, {}, None); C(E + 'H6', [g['fest'], g['duty']], [{'29': 'บ'}, 1])
        ev('HEAD', own, {}, None)
        C(E + 'H7', pg.evaluate("""async () => { const seen = [], f = CanvasRenderingContext2D.prototype.fillText; CanvasRenderingContext2D.prototype.fillText = function (s) { seen.push(String(s)); return f.apply(this, arguments); };
          schedGroupOverride = 'jad'; try { await drawScheduleFormCanvas({ ot: true, pay: true, fest: true }); } finally { schedGroupOverride = null; CanvasRenderingContext2D.prototype.fillText = f; }
          return [seen.filter(x => x === 'ช').length, seen.filter(x => x === 'บ').length, seen.includes('1,300.00')]; }"""), [0, 1, True])
        C(E + 'errors', errs, []); br.close()
if fails: print(f'FEST-961 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL FEST-961 CASES PASSED')
