#!/usr/bin/env python3
# N-4 (.890) acceptance · Reviewer fixture · เรียกฟังก์ชันจริงของ Hospital/index.html (ข้อมูลปลอม · ไม่ต่อเน็ต)
# L1 เปิดหน้า 👥 พยาบาล (หัวหน้า) → ป้าย "รอเปลี่ยนรหัส" ของคนที่เปลี่ยนรหัสแล้ว (app_users.pw_must_change=false) หายเองทันที
# L2 เปิดค้างหน้า 🔑 บัญชีผู้ใช้งาน (แอดมิน) → ผู้ใช้เปลี่ยนรหัสภายหลัง → ภายใน 30 วินาที ป้ายหายเอง (ไม่ต้องกด 🔄)
# L3 ข้อมูลไม่เปลี่ยน → ไม่วาดหน้าใหม่ (ไม่รบกวนการใช้งาน) · L4 อยู่หน้าอื่น → ไม่ดึง app_users
# ผ่าน = "ALL N4-890 CASES PASSED" · ล้ม = "N4_FAIL L<n> ..." แล้ว exit 1
import argparse, os, sys
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
ap.add_argument('--swal', default='/tmp/sweetalert2.all.min.js')
a = ap.parse_args(); path = os.path.abspath(a.html)
swal = open(a.swal, 'rb').read() if os.path.isfile(a.swal) else b''
SETUP = r"""(a) => { const [role] = a;
  const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  const hd = state.nurses.find(x => x.position === 'หัวหน้าหอผู้ป่วย') || state.nurses[0];
  const ns = state.nurses.filter(x => x.id !== hd.id).slice(0, 2);
  const me = role === 'admin' ? { id: 'u-adm', role: 'admin', nurseId: null, username: 'adm', name: 'admin', active: true } : { id: 'u-hd', role: 'head', nurseId: hd.id, username: 'hd', name: hd.name, active: true };
  currentLocalUser = me; window.shouldForcePwChange = () => false;
  currentUser = { id: me.id }; currentOrgOwnerId = 'org-n4';
  const adm = { id: 'u-adm', username: 'adm', role: 'admin', nurseId: null, displayName: 'admin', active: true, pwMustChange: false };
  state.authUsers = [adm, { id: 'u-hd', username: 'hd', role: 'head', nurseId: hd.id, displayName: hd.name, active: true, pwMustChange: true },
    { id: 'u-n1', username: 'n1', role: 'nurse', nurseId: ns[0].id, displayName: ns[0].name, active: true, pwMustChange: true },
    { id: 'u-n2', username: 'n2', role: 'nurse', nurseId: ns[1].id, displayName: ns[1].name, active: true, pwMustChange: true }];
  window.__cloud = state.authUsers.filter(u => u.role !== 'admin').map(u => ({ id: u.id, username: u.username, role: u.role, nurse_id: u.nurseId, display_name: u.displayName, active: true, pw_must_change: true }));
  window.__calls = 0;
  supabaseClient = { from: t => ({ select: () => ({ eq: async () => { if (t === 'app_users') { window.__calls++; return { data: JSON.parse(JSON.stringify(window.__cloud)), error: null }; } return { data: [], error: null }; } }) }) };
  return true; }"""
PILLS = r"""(box) => { const b = document.getElementById(box); return b ? b.querySelectorAll('.acc-pill.pw').length : -1; }"""
fails = []
def F(m): fails.append(m); print('N4_FAIL ' + m)
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch()
        def page(role):
            pg = br.new_page(viewport={'width': 390, 'height': 844})
            pg.clock.install()
            def rt(r):
                u = r.request.url
                if 'sweetalert2' in u and swal: r.fulfill(status=200, content_type='application/javascript', body=swal)
                elif u.startswith('file:'): r.continue_()
                else: r.abort()
            pg.route('**/*', rt); pg.goto('file://' + path); pg.clock.run_for(1500); pg.evaluate(SETUP, [role]); return pg
        # L1 หัวหน้าเปิดหน้า 👥 พยาบาล หลังผู้ใช้ u-hd และ u-n1 เปลี่ยนรหัสแล้ว
        pg = page('head')
        pg.evaluate("() => { window.__cloud.forEach(r => { if (r.id !== 'u-n2') r.pw_must_change = false; }); switchTab('nurses'); }")
        pg.clock.run_for(2000)
        n = pg.evaluate(PILLS, 'nurPage'); print(f'[{eng}] L1 pills={n} calls={pg.evaluate("window.__calls")}')
        if n != 1: F(f'L1 {eng} nurses tab pills={n} (ต้องเหลือ 1 · เฉพาะ n2)')
        pg.close()
        # L2 แอดมินเปิดค้างหน้า 🔑 บัญชีผู้ใช้งาน → ผู้ใช้เปลี่ยนรหัสทีหลัง → ภายใน 30 วินาที
        pg = page('admin')
        pg.evaluate("() => switchTab('accounts')"); pg.clock.run_for(2000)
        n0 = pg.evaluate(PILLS, 'accPage')
        pg.evaluate("() => { window.__cloud.forEach(r => r.pw_must_change = false); }")
        pg.clock.run_for(31000)
        n1 = pg.evaluate(PILLS, 'accPage'); print(f'[{eng}] L2 before={n0} after30s={n1}')
        if n0 < 3 or n1 != 0: F(f'L2 {eng} accounts tab before={n0} after30s={n1} (ต้อง ≥3 → 0)')
        # L3 ข้อมูลไม่เปลี่ยน → ไม่วาดใหม่
        pg.evaluate("() => { window.__rr = 0; const o = renderNursesList; window.renderNursesList = function () { window.__rr++; return o.apply(this, arguments); }; }")
        pg.clock.run_for(31000)
        rr = pg.evaluate("window.__rr"); print(f'[{eng}] L3 rerender={rr}')
        if rr != 0: F(f'L3 {eng} re-rendered {rr} time(s) without change')
        pg.close()
        # L4 อยู่หน้าอื่น → ไม่ดึง
        pg = page('head')
        pg.evaluate("() => switchTab('dashboard')"); c0 = pg.evaluate("window.__calls"); pg.clock.run_for(65000); c1 = pg.evaluate("window.__calls")
        print(f'[{eng}] L4 calls {c0}->{c1}')
        if c1 != c0: F(f'L4 {eng} fetched app_users {c1 - c0} time(s) on another tab')
        pg.close(); br.close()
if fails: print(f'N4-890 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL N4-890 CASES PASSED')
