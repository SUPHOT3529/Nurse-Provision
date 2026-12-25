#!/usr/bin/env python3
# .938 manager roles are ward admin and head only, the 3D ward is gone · Reviewer fixture (fake accounts)
# R1 no account form offers the deputy role, an old deputy session gets nurse rights, the job position stays   R2 the second red confirmation names the head only
# D1 no 3D switch, host, style or library   D2 a device that had 3D chosen opens the normal overview, sub-pages and other menus still open   D3 saving ward information keeps the stored location and signers
# N1 phone bottom bar has KPI with its own badge for every role, labels fit from 320 to 430
# Pass = "ALL UI-938 CASES PASSED"
import argparse, os
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'T938_FAIL {n} expected {exp}')
AS = "r => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none'; currentLocalUser = { id: r, role: r, username: r, active: true, nurseId: state.nurses[0].id }; }"
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        for w, h in ((1366, 768), (390, 844)):
            br = getattr(p, eng).launch(); E = f'[{eng} {w}] '; cx = br.new_context(viewport={'width': w, 'height': h}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); errs, net = [], []
            pg.on('pageerror', lambda e: errs.append(str(e)[:160])); pg.on('request', lambda r: net.append(r.url) if 'three' in r.url or 'open-meteo' in r.url else None)
            def route(r):
                if r.request.url == 'https://w.test/index.html': return r.fulfill(status=200, content_type='text/html; charset=utf-8', path=path)
                r.continue_() if r.request.url.startswith(('data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.add_init_script("try { localStorage.setItem('nsd.dashView', '3d'); } catch (e) {}")
            pg.goto('https://w.test/index.html'); pg.wait_for_timeout(1500); pg.evaluate("() => { window.hasEditAccess = () => true; }")
            pg.evaluate(AS, 'admin')
            C(E + 'R1 roles', pg.evaluate("() => [FULL_ACCESS_ROLES.join(), ACC_CREATABLE_ROLES.join(), Object.keys(ROLE_LABELS).join(), accCanManageRole('deputy'), !!POSITIONS['รองหัวหน้าหอผู้ป่วย']]"), ['admin,head', 'head,nurse', 'admin,head,nurse', False, True])
            pg.evaluate(AS, 'deputy'); C(E + 'R1 old session', pg.evaluate("() => [isRestrictedUser(), retCanManage(), kpiCanSee()]"), [True, False, False])
            C(E + 'R2', pg.evaluate("() => [isLeaderAcc({ role: 'head' }), isLeaderAcc({ role: 'deputy' }), /รองหัวหน้า/.test(String(leaderDangerConfirm2))]"), [True, False, False])
            pg.evaluate(AS, 'admin')
            C(E + 'D1', pg.evaluate("() => [['w3dHost', 'dvSw', 'tbDv', 'mDv'].filter(i => document.getElementById(i)).length, typeof window.w3dOpen, [...document.styleSheets].some(s => { try { return [...s.cssRules].some(r => /\\.w3d|dv-3d/.test(r.cssText)); } catch (e) { return false; } }), /three@|open-meteo/.test(document.querySelector('meta[http-equiv]').content)]"), [0, 'undefined', False, False])
            pg.evaluate("() => { switchTab('schedule'); switchTab('dashboard'); }"); pg.wait_for_timeout(400)
            C(E + 'D2 overview', pg.evaluate("() => [curTabName, getComputedStyle(document.getElementById('dashStats')).display !== 'none' && document.getElementById('dashStats').getBoundingClientRect().height > 40, document.documentElement.className.includes('w3d'), document.documentElement.scrollWidth <= innerWidth + 1]"), ['dashboard', True, False, True])
            C(E + 'D2 menus', pg.evaluate("() => { const bad = []; for (const t of ['schedule', 'leaves', 'ot', 'dashboard', 'kpi', 'org', 'manual', 'dashboard']) { try { switchTab(t); } catch (e) { bad.push(t + ':' + e.message); } } return bad; }"), [])
            C(E + 'D3', pg.evaluate("""async () => { state.orgInfo = { hospital: 'ก', ward: 'ข', wxProv: 'lcb', wxAmp: 'ศรีราชา', wxTam: 'ทุ่งสุขลา', signers: { a: 1 } }; window.Swal = { fire: async () => ({}) }; switchTab('org'); renderOrgPage(); const f = !!document.getElementById('orgWx');
              document.getElementById('orgWard').value = 'ค'; await orgSave(); const o = state.orgInfo; return [f, o.ward, o.wxProv, o.wxAmp, o.wxTam, o.signers.a]; }"""), [False, 'ค', 'lcb', 'ศรีราชา', 'ทุ่งสุขลา', 1])
            if w < 900:
                nav = "r => { document.body.classList.toggle('role-restricted', r === 'nurse'); document.querySelector('.m-nav-btn[data-mtab=\"kpi\"]').click(); kpiTodoBadge([{ id: 'a', g: 'due', t: 'ก', x: '1' }, { id: 'b', g: 'due', t: 'ข', x: '2' }]); return [curTabName, ...[...document.querySelectorAll('.m-nav-btn')].filter(b => b.getClientRects().length).map(b => b.dataset.mtab + (b.classList.contains('active') ? '*' : '') + (b.querySelector('#mBadgeKpi') ? document.getElementById('mBadgeKpi').textContent : ''))]; }"
                cut = "() => [...document.querySelectorAll('.m-nav-btn')].filter(b => b.getClientRects().length).filter(b => { const t = b.querySelector('span:not(.ico)'); return t.scrollWidth > t.clientWidth + 1 || !b.innerText.trim(); }).length"
                pg.evaluate(AS, 'admin'); C(E + 'N1 admin bar', pg.evaluate(nav, 'admin'), ['kpi', 'dashboard', 'schedule', 'ot', 'requests', 'swaps', 'kpi*2', '__menu'])
                C(E + 'N1 no cut text', [(pg.set_viewport_size({'width': x, 'height': 844}), pg.wait_for_timeout(200), pg.evaluate(cut))[2] for x in (320, 360, 375, 381, 390, 402, 411, 430)], [0] * 8)
                pg.evaluate(AS, 'nurse'); C(E + 'N1 nurse bar', pg.evaluate(nav, 'nurse'), ['kpi', 'dashboard', 'requests', 'swaps', 'kpi*2', 'help', '__menu'])
            C(E + 'D1 requests', net, []); C(E + 'page errors', errs, []); br.close()
print('ALL UI-938 CASES PASSED' if not fails else 'FAILED ' + ', '.join(fails)); raise SystemExit(1 if fails else 0)
