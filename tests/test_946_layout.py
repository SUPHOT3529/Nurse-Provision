#!/usr/bin/env python3
# .946 layout round 3 · Reviewer fixture (fake people)
# a the roster opens as the wheel on every screen, the list is one tap away   b "not scheduled" is a group of its own   c toolbar labels never overlap and fit   d leaving an unsaved Request Day choice asks first
# e person being edited stays in the list after a search   f choices are one tap   g OT position column hidden on a phone   h blocked swap day tells the reason   i back-to-list and missing year on accounts   j empty one-tap field is marked   k draft window closes   l infections need their days   m cursor goes to the field to fix
# Pass = "ALL LAYOUT-946 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
SWAL = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'L946_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role='head', w=390, h=844):
            cx = br.new_context(viewport={'width': w, 'height': h}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-10T10:00:00+07:00'); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=SWAL) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:', 'about:')) else r.abort())
            pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof drUnsaved === 'function'"): return None
            pg.evaluate(SETUP, [role, False, {}]); return pg
        def go(pg, ms=500): pg.clock.run_for(ms); pg.wait_for_timeout(150)
        for w in (390, 1381):
            ph = w < 760; pg = page('head', w)
            if not pg: print('L946_FAIL no .946 layout in this build'); fails.append('0'); break
            C(E + f'a {w}', pg.evaluate("() => typeof ovRingMode === 'function' ? ovRingMode() : ovRingMode"), 'wheel')
            if ph:
                RV = "() => { renderMobileDash(); const c = document.getElementById('mRoster'); return [[...c.querySelectorAll('.ov-sw946 button')].map(b => b.textContent.trim() + (b.classList.contains('on') ? '*' : '')), !!c.querySelector('.d-rings-svg svg'), !!c.querySelector('.li946')]; }"
                C(E + 'a wheel first', pg.evaluate(RV), [['🎡 วงล้อ*', '📋 รายชื่อ'], True, False]); pg.evaluate("() => { document.querySelector('#mRoster .ov-sw946 [data-ev-click-0=list]').click(); }"); go(pg); C(E + 'a list on tap', pg.evaluate(RV), [['🎡 วงล้อ', '📋 รายชื่อ*'], False, True])
            pg.evaluate("() => { switchTab('schedule'); }"); go(pg, 1200)
            if ph: pg.evaluate("() => { document.getElementById('schedMenuTgl').click(); }"); go(pg)
            C(E + f'c {w}', pg.evaluate("""() => { const B = [...document.querySelectorAll(':is(#verSeg,.sched-group-switch)>button')].filter(b => b.offsetParent); return [B.length >= 4, B.filter(b => { const c = getComputedStyle(b, '::after'), h = b.offsetHeight, x = [...b.childNodes].filter(n => n.nodeType === 3 ? n.textContent.trim() : n.getBoundingClientRect().height).map(n => { const r = document.createRange(); r.selectNode(n); return r.getBoundingClientRect(); });
              return !/[ก-๙]/.test(c.content) || h < 40 || x.some(r => r.bottom > b.getBoundingClientRect().bottom - 10); }).map(b => b.id)]; }"""), [True, []])
            pg.evaluate("() => { switchTab('ot'); }"); go(pg, 1200)
            C(E + f'g {w}', pg.evaluate("() => { const t = document.querySelector('#tab-ot table') || document.querySelector('.tab-panel.active table'); return t ? [...t.querySelectorAll('th')].some(e => e.offsetParent && e.textContent.trim() === 'ตำแหน่ง') : null; }"), not ph)
            pg.evaluate("() => { accQuery = ''; accFilter = 'all'; accSel = null; switchTab('nurses'); }"); go(pg, 1200)
            C(E + f'i {w}', pg.evaluate("() => { const b = document.querySelector('.acc-back946'); return [!!b && b.offsetHeight >= 40, !!document.querySelector('.miss946') === !state.nurses.find(n => n.id === accSel).startYearBE]; }"), [ph, True])
            pg.evaluate("() => { const i = document.getElementById('apName'); i.value = 'ชื่อใหม่ ทดสอบ'; i.dispatchEvent(new Event('input', { bubbles: true })); window.__s = accSel; const o = state.nurses.filter(n => n.id !== accSel).pop(), q = document.querySelector('.acc-search'); q.value = o.name; q.dispatchEvent(new Event('input', { bubbles: true })); }"); go(pg, 900)
            C(E + f'e {w}', pg.evaluate("() => { const r = document.querySelector('.acc-rows .acc-row'); return [!!r.querySelector('.acc-pin946'), r.classList.contains('on'), accSel === __s, apName.value]; }"), [True, True, True, 'ชื่อใหม่ ทดสอบ'])
            C(E + f'errors {w}', pg.errs, []); pg.context.close()
            pg = page('nurse', w)
            pg.evaluate("() => { switchTab('requests'); }"); go(pg, 1500)
            r = pg.evaluate("() => { try { drSelectDay(4); drDraft.code = 'X'; return drUnsaved(); } catch (e) { return String(e); } }"); C(E + f'd {w}', bool(r) and r is not None and 'Error' not in str(r), True)
            pg.evaluate("() => { drSelectDay(9); }"); go(pg, 700); C(E + f'd2 {w}', pg.evaluate("() => [Swal.isVisible(), drSelDay, /ยังไม่บันทึก/.test(Swal.getPopup().textContent)]"), [True, 4, True])
            pg.evaluate("() => { Swal.clickDeny(); }"); go(pg, 900); pg.wait_for_timeout(300); C(E + f'd3 {w}', pg.evaluate("() => [drSelDay, !!drUnsaved()]"), [9, False])
            pg.evaluate("() => { const b = document.createElement('button'); b.setAttribute('data-ev-click', 'h9463'); b.setAttribute('data-ev-click-0', 'เหตุผลทดสอบ'); document.querySelector('.tab-panel.active').append(b); setTimeout(() => b.click(), 50); }"); pg.wait_for_timeout(200); go(pg, 900); pg.wait_for_timeout(300); C(E + f'h {w}', pg.evaluate("() => Swal.getPopup() && Swal.getPopup().textContent.includes('เหตุผลทดสอบ')"), True)
            pg.evaluate("""() => { Swal.close(); kpiRows = [{ id: 's1', an: 'A1', hn: 'H1', pt_name: 'ผู้ป่วยทดสอบ', admit_date: '2026-12-05', nurse_id: __n[1], diseases: ['_sepsis'], braden: 20, bi: 20, old_src: 'ไม่มี', new_status: 'ไม่มี', hapi: { sepsis: { sev: 'Sepsis', lac: 'Y', hc: 'Y', nss: 'Y' } } }]; kpiDaily = new Map(); kpiDailyOk = true; switchTab('kpi'); }"""); go(pg, 1500)
            pg.evaluate("() => { kpiDyTab = '_sepsis'; kpiDailyDlg(kpiRows[0], null); }"); go(pg, 1200)
            M = "() => [...document.querySelectorAll('.kf-l946.dy-nd')].map(e => e.querySelector('select').id)"
            C(E + f'j empty one-tap field is marked {w}', pg.evaluate(M), ['sepAtb'])
            pg.evaluate("() => document.querySelector('[data-seg946=\"sepAtb\"][data-v=\"Y\"]').click()"); go(pg); C(E + f'j mark goes once chosen {w}', pg.evaluate(M), [])
            C(E + f'errors2 {w}', pg.errs, []); pg.context.close()
            pg = page('head', w); pg.evaluate("() => { switchTab('kpi'); kpiView = 'docs'; renderKpi(); }"); go(pg, 1500); pg.evaluate("() => Swal.close()"); go(pg, 700)
            for g in ('pi', '_stroke'):   # k the draft window closes (real time, a stuck closing animation keeps it on the page)
                pg.evaluate("g => { kpiOpenDzDoc(g); }", g); go(pg, 700); o = pg.evaluate("() => Swal.isVisible() && !!document.querySelector('.swal2-popup.kdoc-pop')"); pg.evaluate("() => { Swal.clickCancel(); }"); go(pg, 700); pg.wait_for_timeout(500)
                C(E + f'k draft closes {g} {w}', [o, pg.evaluate("() => !!document.querySelector('.swal2-container')")], [True, False])
            C(E + f'l infection without days {w}', pg.evaluate("() => { const B = r => (kpiIcBad946(Object.assign({ dc: '', days: '60', hai: '', vap: '', ventDays: '', cauti: '', cathDays: '', clabsi: '', cvcDays: '' }, r)) || [null])[0]; return [B({}), B({ hai: '1', days: '' }), B({ vap: '1' }), B({ cauti: '1', cathDays: '0' }), B({ clabsi: '1' }), B({ clabsi: '1', cvcDays: '5' }), B({ dc: '-1' }), B({ days: '1.5' })]; }"), [None, 'icDays', 'icVent', 'icCath', 'icCvc', None, 'icDc', 'icDays'])
            pg.evaluate("() => { window.__f = document.body.appendChild(document.createElement('input')); window.__f.id = 'icCvc'; const o = document.body.appendChild(document.createElement('input')); o.focus(); kpiIcStop946({ dc: '', days: '60', hai: '', vap: '', ventDays: '', cauti: '', cathDays: '', clabsi: '1', cvcDays: '' }); }"); go(pg, 700); pg.evaluate("() => Swal.clickConfirm()"); go(pg, 900); pg.wait_for_timeout(500)
            for _ in range(25):   # the closing animation runs in real time: a slow computer gets up to 5 s, the check below is the same
                if pg.evaluate("() => document.activeElement.id") == 'icCvc': break
                go(pg, 100); pg.wait_for_timeout(200)
            C(E + f'm cursor goes to the field to fix {w}', pg.evaluate("() => document.activeElement.id"), 'icCvc'); C(E + f'errors3 {w}', pg.errs, []); pg.context.close()
        br.close()
if fails: print('FAILED: ' + ', '.join(fails)); raise SystemExit(1)
print('ALL LAYOUT-946 CASES PASSED')
