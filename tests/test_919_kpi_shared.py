#!/usr/bin/env python3
# .919 one shared KPI file · Reviewer fixture (fake patients · Drive bridge simulated in the page, nothing leaves it)
# E1 head sees every document's files, owner only his own, other nurses none   E2 work files of the month on screen only (.941: other months through the month list, old-style PDFs hidden)   E3 non-Google link never shown
# E4 owner export opens the head's file, never uploads or creates another   E5 a save by the head / a patient change from another device syncs at once, only changed files
# E6 owner and nurse devices never call the Drive bridge   E7 fits phone/tablet/desktop   E8 list follows the sync
# Pass = "ALL KPI-919 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
src = lambda f: open(os.path.join(here, f), encoding='utf-8').read()
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', src('test_915_kpi_link.py'), re.S).group(1)
PREP = re.search(r'PREP = r"""(.*?)"""', src('test_918_kpi_files.py'), re.S).group(1).replace('https://drive.example.local/', 'https://drive.google.com/file/d/').replace('note: b.note,', 'note: b.note, perm_key: b.permKey || null,')
SEED = {'dm': {'v': '1', 'data': {'dm': {'2570': {'12': {'admitTotal': 7}}}}}, 'no': {'v': '1', 'data': {'no': {'2570': {'12': {'med': 3}}}}}}
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K919_FAIL {n} expected {exp}')
FILES = r"""() => { const f = (fn, pk, u) => ({ filename: fn, perm_key: pk, category: 'FILE KPI 2570', drive_url: u || 'https://drive.google.com/file/d/' + encodeURIComponent(fn), updated_at: '2027-01-20T03:00:00Z' });
  __W = [f('KPI_แผลกดทับ_มกราคม_2570.xlsx', 'pi'), f('KPI_แผลกดทับ_ธันวาคม_2569.xlsx', 'pi'), f('DM_ปีงบ2570.xlsx', 'dm'), f('DM_ปีงบ2570.pdf', 'dm', 'https://evil.example.com/x'), f('MED error.xlsx', 'no'), Object.assign(f('MED error_ธค69.pdf', 'no'), { note: 'ซิงก์ abc123' }), Object.assign(f('MED error_มค70.pdf', 'no'), { note: 'ซิงก์ abc123' }), f('Sepsis_Form_มกราคม_2570.docx', 'sepsis'), f('ServiceProfile.pdf', null)];
  kpiYm = { yBE: 2570, m: 1 }; kpiFsM.at = 0; switchTab('kpi'); kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = 'hub'; renderKpi(); }"""
SEEN = r"""() => [...document.querySelectorAll('.kp1-dcard')].filter(c => c.querySelector('.ks')).map(c => [(window.gx && gx.on() ? c.querySelector('.kp1-dcard-top b, b').textContent.trim() : c.querySelector('b').textContent.trim().split(' ').slice(1).join(' ')), [...c.querySelectorAll('.kfs-f b')].filter(b => !b.closest('details')).map(b => b.textContent), [...c.querySelectorAll('details .kfs-f b')].map(b => b.textContent)])"""
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role='head', w=1366):
            cx = br.new_context(viewport={'width': w, 'height': 900}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00'); pg.out = []; pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                if u.startswith(('file:', 'data:', 'blob:')): return r.continue_()
                if not re.search(r'jsdelivr|fonts\.g|supabase', u): pg.out.append(u[:70])
                r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiFsKick === 'function'"): return None
            pg.evaluate(SETUP, [role, False, SEED]); pg.evaluate(PREP); return pg
        pg = page()
        if not pg: print('K919_FAIL no shared KPI file list in this build'); fails.append('E0'); break
        pg.evaluate(FILES); pg.wait_for_timeout(500); S = {x[0]: x[1:] for x in pg.evaluate(SEEN)}
        C(E + 'E1 head', [len(S), S.get('Sepsis 1-Hr Bundle'), S.get('Stroke HA')], [12, [[], ['Sepsis_Form_มกราคม_2570.docx']], [[], []]])
        C(E + 'E2', [S['แผลกดทับ (HAPI)'], S['Nursing Outcome']], [[[], ['KPI_แผลกดทับ_มกราคม_2570.xlsx']], [[], ['MED error.xlsx']]])
        C(E + 'E3', S['เบาหวาน (DM)'], [[], ['DM_ปีงบ2570.xlsx']])
        # E5: first full pass, then one save -> only its files, without pressing anything
        pg.evaluate("async () => { __W = []; await kpiFsRun(true); }"); C(E + 'E5 first', [pg.evaluate("() => kpiFs.err"), pg.evaluate("() => __up.length > 60")], ['', True]); pg.wait_for_timeout(300)
        C(E + 'E8', pg.evaluate("() => { const L = kpiFsM.rows.filter(x => x.perm_key === 'dm').map(x => x.filename.split('.').pop()); return L.sort(); }"), ['pdf', 'pdf', 'pdf', 'pdf', 'xlsx'])
        pg.evaluate("async () => { __up = []; await kpiDocSaveSect('dm', kpiDocCloud.P.dm.data, { dm: { '2570': { '12': { admitTotal: 9 } } } }); }"); pg.clock.run_for(9000)
        try: pg.wait_for_function("() => !kpiFs.busy && __up.length >= 2", timeout=60000)
        except Exception: pass
        C(E + 'E5 save', pg.evaluate("() => [...new Set(__up.map(f => f.replace('ร่าง_', '').split('_')[0]))]"), ['DM'])
        pg.evaluate("() => { __up = []; kpiRtQ.push({ eventType: 'UPDATE', new: Object.assign({}, kpiRows[0], { pt_name: 'แก้ชื่อใหม่' }) }); kpiRtApply(); }")
        for _ in range(60):
            pg.clock.run_for(2000); pg.wait_for_timeout(100)
            if pg.evaluate("() => !kpiFs.busy && __up.length > 0"): break
        C(E + 'E5 patient', pg.evaluate("() => [__up.some(f => /Stroke/i.test(f)), __up.some(f => /^DM/.test(f)), __up.length < 30, kpiFs.err]"), [True, False, True, ''])
        C(E + 'E head end', [pg.out, pg.errs], [[], []]); pg.context.close()
        for role, exp in (('owner', ['Sepsis 1-Hr Bundle', 'เบาหวาน (DM)', 'Palliative Care', 'Phlebitis', 'ลงยอด IC / HAI', 'Nursing Outcome', 'สถิติหอผู้ป่วย']), ('nurse', [])):
            pg = page(role); pg.evaluate(FILES); pg.wait_for_timeout(500); C(E + f'E1 {role}', [x[0] for x in pg.evaluate(SEEN)], exp)
            pg.evaluate("() => { __n5 = 0; __up = []; kpiFsKick(); kpiRtQ.push({ eventType: 'UPDATE', new: kpiRows[0] }); kpiRtApply(); }"); pg.clock.run_for(70000); pg.wait_for_timeout(300)
            C(E + f'E6 {role}', pg.evaluate("() => [__n5, __up.length, kpiFs.list.length]"), [0, 0, 0])
            if role == 'owner':
                for fn, ok in (('DM_ปีงบ2570.xlsx', True), ('DM_ไม่มี.xlsx', False)):
                    pg.evaluate("fn => { window.__r = kpiDeliverDoc(new Blob(['x']), fn, 'KPI', '', 'gdocs', 'dm_2570', 'dm'); }", fn); pg.wait_for_timeout(600)
                    C(E + f'E4 {ok}', pg.evaluate("() => [(document.querySelector('.swal2-popup a') || {}).href || '', __up.length, __n5]"), ['https://drive.google.com/file/d/' + __import__('urllib.parse').parse.quote(fn) if ok else '', 0, 0]); pg.evaluate("() => Swal.close()"); pg.wait_for_timeout(300)
            C(E + f'E {role} end', [pg.out, pg.errs], [[], []]); pg.context.close()
        for w in (390, 820, 1366):
            pg = page('head', w); pg.evaluate(FILES); pg.wait_for_timeout(500); pg.evaluate("() => document.querySelectorAll('.kfs-old').forEach(d => { d.open = true; })")
            pg.evaluate("() => { if (window.gx && gx.on()) document.querySelector('.gx-docs').classList.add('open'); }"); pg.wait_for_timeout(500)
            pg.wait_for_function("() => { const d = document.querySelector('.gx-di'); return !d || !(window.gx && gx.on()) || (!d.getAnimations().length && d.getBoundingClientRect().right <= innerWidth + 1); }", timeout=20000)   # the drawer slides in on narrow screens: measure after it stops
            print(E + f'E7 {w} sizes', pg.evaluate("() => [...document.querySelectorAll('.kfs-f')].map(e => { const r = e.getBoundingClientRect(), c = e.closest('.kp1-dcard').getBoundingClientRect(); return [r.height, r.left - c.left, c.right - r.right, innerWidth - r.right, e.scrollWidth - e.clientWidth]; })"))   # .940: exact 44 px can read 43.99999 in WebKit
            C(E + f'E7 {w}', pg.evaluate("() => { const L = [...document.querySelectorAll('.kfs-f')]; const one = e => { if (window.gx && gx.on()) { document.querySelector('.gx-docs').classList.add('open'); document.querySelectorAll('.gx-di .kp1-dcard').forEach(c => c.classList.toggle('gx-on', c.contains(e))); } return true; }; return [L.length, L.every(e => { one(e); const r = e.getBoundingClientRect(), c = e.closest('.kp1-dcard').getBoundingClientRect(); return r.height > 43.9 && r.left >= c.left && r.right <= c.right + 1 && r.right <= innerWidth && e.scrollWidth <= e.clientWidth + 1; })]; }"), [4, True])
            if a.shots:
                for th in ('', 'dk'):
                    pg.evaluate("t => { document.documentElement.classList.toggle('dk', !!t); document.querySelector('.kfs-f').closest('.kp1-dcard').scrollIntoView(); }", th); pg.wait_for_timeout(200); pg.screenshot(path=f'{a.shots}/shared_{w}{th}.png')
            pg.context.close()
        br.close()
if fails: print('FAILED', fails); raise SystemExit(1)
print('ALL KPI-919 CASES PASSED')
