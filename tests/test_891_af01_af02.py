#!/usr/bin/env python3
# AF-01 / AF-02 (.891) acceptance · Reviewer fixture · เรียกฟังก์ชันจริงของ Hospital/index.html (ข้อมูลปลอม · ไม่ต่อเน็ต)
# L5 สถานะบัญชีเปลี่ยนระหว่างเปิดหน้า 👥 พยาบาล / 🔑 บัญชี → ป้ายอัปเดต แต่ state.dirty ต้องไม่ถูกตั้ง และไม่มีการบันทึกขึ้นคลาวด์ (persistAllNow / syncToCloud = 0)
# L6 โหมดประหยัด Egress เปิด → ดึง app_users ห่างกันอย่างน้อย 60 วินาที (และยังดึงอยู่)
# L7 กด 🔄 (accSync) เอง → ยังตั้ง dirty ได้ตามเดิม (การกระทำของผู้ใช้)
# P1–P7 โหมด Strict + ปุ่ม 🖨 พิมพ์ใน pdsDialog: พยาบาลทั่วไปไม่เห็น · หัวหน้า/แอดมิน/พยาบาลผู้รับผิดชอบเอกสารนั้นเห็น · ปิด Strict ทุกคนเห็น
# ผ่าน = "ALL AF01-AF02-891 CASES PASSED" · ล้ม = "AF_FAIL <case> ..." แล้ว exit 1
import argparse, os, sys
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html)
SETUP = r"""(a) => { const [role] = a;
  const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  const hd = state.nurses.find(x => x.position === 'หัวหน้าหอผู้ป่วย') || state.nurses[0];
  const ns = state.nurses.filter(x => x.id !== hd.id).slice(0, 2);
  const roles = { admin: { id: 'u-adm', role: 'admin', nurseId: null }, head: { id: 'u-hd', role: 'head', nurseId: hd.id },
    deputy: { id: 'u-dp', role: 'deputy', nurseId: ns[1].id }, nurse: { id: 'u-n1', role: 'nurse', nurseId: ns[0].id } };
  const me = Object.assign({ username: role, name: role, active: true }, roles[role]);
  currentLocalUser = me; window.shouldForcePwChange = () => false;
  currentUser = { id: me.id }; currentOrgOwnerId = 'org-af';
  state.authUsers = [{ id: 'u-adm', username: 'adm', role: 'admin', nurseId: null, displayName: 'admin', active: true, pwMustChange: false },
    { id: 'u-hd', username: 'hd', role: 'head', nurseId: hd.id, displayName: hd.name, active: true, pwMustChange: true },
    { id: 'u-n1', username: 'n1', role: 'nurse', nurseId: ns[0].id, displayName: ns[0].name, active: true, pwMustChange: true }];
  window.__cloud = state.authUsers.filter(u => u.role !== 'admin').map(u => ({ id: u.id, username: u.username, role: u.role, nurse_id: u.nurseId, display_name: u.displayName, active: true, pw_must_change: true }));
  window.__calls = []; window.__saves = 0; window.__n1 = ns[0].id;
  supabaseClient = { from: t => ({ select: () => ({ eq: async () => { if (t === 'app_users') { window.__calls.push(Date.now()); return { data: JSON.parse(JSON.stringify(window.__cloud)), error: null }; } return { data: [], error: null }; } }) }) };
  window.persistAllNow = async () => { window.__saves++; state.dirty = false; return true; };
  window.syncToCloud = async () => { window.__saves++; return true; };
  state.dirty = false;
  return true; }"""
PDS = r"""async (a) => { const [strict, key, owner] = a;
  state.orgInfo = Object.assign({}, state.orgInfo, { gdrive: { strict: !!strict } });
  kpiDocOwnersMap = owner ? { pi: [window.__n1] } : { pi: [] };
  let cap = null; window.jspdf = window.jspdf || { jsPDF: function () {} };   // ไลบรารีจาก CDN ถูกตัดในชุดทดสอบ (ไม่ต่อเน็ต)
  window.Swal = { fire: async o => { if (!cap && o && o.title === 'T') cap = o; return { isConfirmed: false, isDenied: false, isDismissed: true }; }, close() {}, showLoading() {} };
  await pdsDialog({ title: 'T', key, def: { fs: 14, scale: 100, size: 'A4', orient: 'portrait', mt: 8, mb: 8, ml: 8, mr: 8, fit: 'page' }, name: () => 'x.pdf', build: async () => [] });
  return cap ? { print: cap.showConfirmButton !== false, dl: cap.showDenyButton !== false } : null; }"""
fails = []
def F(m): fails.append(m); print('AF_FAIL ' + m)
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch()
        def page(role, w=390, h=844):
            pg = br.new_page(viewport={'width': w, 'height': h})
            pg.clock.install()
            pg.route('**/*', lambda r: r.continue_() if r.request.url.startswith('file:') else r.abort())
            pg.goto('file://' + path); pg.clock.run_for(1500); pg.evaluate(SETUP, [role]); return pg
        # L5 สถานะเปลี่ยน → ป้ายอัปเดต แต่ไม่ตั้ง dirty และไม่บันทึกขึ้นคลาวด์ (ทั้งหน้า 👥 และ 🔑)
        for role, tab, box in [('head', 'nurses', 'nurPage'), ('admin', 'accounts', 'accPage')]:
            pg = page(role)
            pg.evaluate(f"() => switchTab('{tab}')"); pg.clock.run_for(2000)
            pg.evaluate("() => { window.__cloud.forEach(r => r.pw_must_change = false); }")
            pg.clock.run_for(31000)
            pills = pg.evaluate(f"() => {{ const b = document.getElementById('{box}'); return b ? b.querySelectorAll('.acc-pill.pw').length : -1; }}")
            d = pg.evaluate("() => state.dirty"); sv = pg.evaluate("window.__saves")
            pg.clock.run_for(10000); sv2 = pg.evaluate("window.__saves")
            print(f'[{eng}] L5 {tab} pills={pills} dirty={d} saves={sv}->{sv2}')
            if pills != 0: F(f'L5 {eng} {tab} pills={pills} (ต้องเป็น 0 · ป้ายต้องยังอัปเดต)')
            if d or sv2: F(f'L5 {eng} {tab} dirty={d} saves={sv2} (การดึงอัตโนมัติต้องไม่บันทึกขึ้นคลาวด์)')
            pg.close()
        # L6 โหมดประหยัด Egress → ห่าง ≥ 60 วินาที
        pg = page('head')
        pg.evaluate("() => { state.orgInfo = Object.assign({}, state.orgInfo, { egressSaveUntil: new Date(Date.now() + 864e5).toISOString() }); switchTab('nurses'); }")
        pg.clock.run_for(185000)
        ts = pg.evaluate("window.__calls"); gaps = [round((b - c) / 1000) for c, b in zip(ts, ts[1:])]
        print(f'[{eng}] L6 egress calls={len(ts)} gaps={gaps}')
        if len(ts) < 3 or any(g < 60 for g in gaps): F(f'L6 {eng} egress calls={len(ts)} gaps={gaps} (ต้อง ≥3 ครั้ง และห่าง ≥ 60 วินาที)')
        pg.close()
        # L6b โหมดปกติ → ยังดึงทุก 30 วินาที
        pg = page('head'); pg.evaluate("() => switchTab('nurses')"); pg.clock.run_for(95000)
        n = len(pg.evaluate("window.__calls")); print(f'[{eng}] L6b normal calls={n}')
        if n < 4: F(f'L6b {eng} normal calls={n} (ต้อง ≥4 ใน 95 วินาที)')
        pg.close()
        # L7 กด 🔄 เอง → dirty ได้
        pg = page('admin'); pg.evaluate("() => { window.__cloud[0].pw_must_change = false; window.Swal = { fire: async () => ({}), close() {}, showLoading() {} }; }")
        pg.evaluate("() => accSync()"); d = pg.evaluate("() => state.dirty"); print(f'[{eng}] L7 manual dirty={d}')
        if not d: F(f'L7 {eng} manual 🔄 did not mark dirty')
        pg.close()
        # P1–P7 ปุ่มพิมพ์ (จอคอมพิวเตอร์ เพราะมือถือไม่มีปุ่มพิมพ์อยู่แล้ว)
        cases = [('P1', 'nurse', True, 'kpi723', False, False), ('P2', 'nurse', True, 'kpi723', True, True),
                 ('P3', 'head', True, 'kpi723', False, True), ('P4', 'admin', True, 'kpi723', False, True),
                 ('P5', 'nurse', False, 'kpi723', False, True), ('P6', 'nurse', True, 'swap', False, False),
                 ('P7', 'head', False, 'swap', False, True)]
        for cid, role, strict, key, owner, want in cases:
            pg = page(role, 1280, 900)
            r = pg.evaluate(PDS, [strict, key, owner]); print(f'[{eng}] {cid} {role} strict={strict} key={key} owner={owner} -> {r}')
            if not r or r['print'] != want: F(f'{cid} {eng} {role} strict={strict} key={key} owner={owner} print={r and r["print"]} (ต้อง {want})')
            pg.close()
        br.close()
if fails: print(f'AF01-AF02-891 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL AF01-AF02-891 CASES PASSED')
