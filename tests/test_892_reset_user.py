#!/usr/bin/env python3
# .892 acceptance · Reviewer fixture · การ์ด "🔑 รีเซ็ตรหัสผ่าน" (แอดมิน) · เรียกฟังก์ชันจริงของ Hospital/index.html (ข้อมูลปลอม · ไม่ต่อเน็ต)
# U1 การ์ดมีช่องชื่อผู้ใช้ใหม่ + รหัสผ่านใหม่ · ไม่มีปุ่มสุ่ม 🎲 · กรอกช่องเดียวก็นับว่ามีการแก้ไข (pw)
# R1 เว้นชื่อ / R3 พิมพ์ชื่อเดิม → รีเซ็ตเฉพาะรหัส ใช้ชื่อเดิม (.946) · R2 ไม่กรอกรหัส · R4 ชื่อผิดรูปแบบ · R5 รหัสไม่ตรงกฎ · R6 ชื่อซ้ำคนอื่น → เตือน และไม่เรียกเซิร์ฟเวอร์
# R7 ถูกต้อง → acc_update_login(ชื่อใหม่) ก่อน แล้ว reset(รหัสใหม่) · กล่องผลแสดงชื่อใหม่ · pwMustChange = true
# R8 เปลี่ยนชื่อไม่สำเร็จ → ไม่ reset รหัส และแจ้งว่าชื่อ/รหัสเดิมยังใช้ได้
# ผ่าน = "ALL RESET-892 CASES PASSED" · ล้ม = "R892_FAIL <case> ..." แล้ว exit 1
import argparse, os, sys
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html)
SETUP = r"""() => {
  const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  const n = state.nurses.find(x => x.position !== 'หัวหน้าหอผู้ป่วย') || state.nurses[1];
  currentLocalUser = { id: 'u-adm', username: 'adm', role: 'admin', nurseId: null, active: true }; window.shouldForcePwChange = () => false;
  currentUser = { id: 'u-adm' }; currentOrgOwnerId = 'org-892';
  state.authUsers = [{ id: 'u-adm', username: 'adm', role: 'admin', nurseId: null, active: true, pwMustChange: false },
    { id: 'u-n1', username: 'old.user', role: 'nurse', nurseId: n.id, displayName: n.name, active: true, pwMustChange: false },
    { id: 'u-n2', username: 'taken.name', role: 'nurse', nurseId: 'zz', displayName: 'x', active: true, pwMustChange: false }];
  window.__log = []; window.__rpcErr = null; window.__msg = [];
  supabaseClient = { rpc: async (fn, args) => { window.__log.push(['rpc', fn, JSON.stringify(args)]); return { data: null, error: window.__rpcErr }; },
    from: t => ({ select: () => ({ eq: async () => ({ data: t === 'app_users' ? state.authUsers.filter(u => u.role !== 'admin').map(u => ({ id: u.id, username: u.username, role: u.role, nurse_id: u.nurseId, display_name: u.displayName, active: true, pw_must_change: !!u.pwMustChange })) : [], error: null }) }) }) };   // สถานะบัญชีจาก "เซิร์ฟเวอร์" = ค่าปัจจุบันในหน่วยความจำ
  window.invokeAdminFn = async b => { window.__log.push(['fn', b.action, b.newPassword || '']); return { ok: true, body: {} }; };
  window.verifyAccountLogin = async (u, p) => ({ ok: true, userId: 'u-n1' });
  const K = { warning: 'showWarn', error: 'showError', success: 'showSuccess', info: 'showInfo' };   // showX / confirmAct เป็น const ที่เรียก Swal.fire → จับผ่าน Swal
  window.Swal = { fire: async o => { if (o && K[o.icon]) window.__msg.push([K[o.icon], o.title, String(o.html || '')]); return { isConfirmed: true }; }, close() {}, showLoading() {} };
  state.dirty = false; window.__nid = n.id;
  switchTab('accounts'); accPickGo(n.id);
  return true; }"""
TRY = r"""async (a) => { const [nu, pw] = a;
  window.__log = []; window.__msg = [];
  document.getElementById('acNU').value = nu; document.getElementById('acNP').value = pw;
  await accResetPw(window.__nid);
  const acc = accOf(window.__nid);
  return { log: window.__log, msg: window.__msg, user: acc.username, must: !!acc.pwMustChange, last: accLastPw ? accLastPw.u : null,
    done: (document.querySelector('#accDetail .acc-done') || {}).textContent || '' }; }"""
fails = []
def F(m): fails.append(m); print('R892_FAIL ' + m)
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch()
        pg = br.new_page(viewport={'width': 390, 'height': 844})
        pg.route('**/*', lambda r: r.continue_() if r.request.url.startswith('file:') else r.abort())
        pg.goto('file://' + path); pg.wait_for_timeout(1500); pg.evaluate(SETUP); pg.wait_for_timeout(500); pg.evaluate('() => accPickGo(window.__nid)')
        u = pg.evaluate("""() => { const nu = document.getElementById('acNU'), np = document.getElementById('acNP');
          const card = np && np.closest('.acc-card');
          const r = { nu: !!nu, np: !!np, dice: card ? card.textContent.includes('🎲') : null, title: card ? card.querySelector('h4').textContent : '' };
          if (nu) { nu.value = 'abc'; r.dirtyNU = !!accDirtyParts().pw; nu.value = ''; } return r; }""")
        print(f'[{eng}] U1 {u}')
        if not (u['nu'] and u['np']) or u['dice'] is not False or 'รีเซ็ตรหัสผ่าน' not in u['title'] or not u['dirtyNU']:
            F(f'U1 {eng} card {u}')
        if not u['nu']: pg.close(); br.close(); continue
        cases = [('R2', 'new.user', '', 'ยังไม่ได้กรอกรหัสผ่านใหม่'), ('R4', 'a b', 'Ward#2569x', 'ชื่อผู้ใช้ไม่ถูกต้อง'),
                 ('R5', 'new.user', 'weakpass', 'รหัสผ่านไม่ตรงเงื่อนไข'), ('R6', 'Taken.Name', 'Ward#2569x', 'ชื่อผู้ใช้ซ้ำ')]
        for cid, nu, pw, want in cases:
            r = pg.evaluate(TRY, [nu, pw]); print(f'[{eng}] {cid} log={r["log"]} msg={[m[:2] for m in r["msg"]]}')
            if r['log'] or not r['msg'] or r['msg'][0][0] != 'showWarn' or r['msg'][0][1] != want or r['user'] != 'old.user':
                F(f'{cid} {eng} expected warn "{want}" and no server call, got log={r["log"]} msg={r["msg"]} user={r["user"]}')
        # .946 เจ้าของระบบเลือก: รีเซ็ตเฉพาะรหัสผ่าน ใช้ชื่อผู้ใช้เดิมได้ (R1 เว้นชื่อ · R3 พิมพ์ชื่อเดิม) → ไม่เรียกเปลี่ยนชื่อ แต่ยังบังคับตั้งรหัสเองครั้งแรก
        for cid, nu in [('R1', ''), ('R3', 'OLD.user')]:
            pg.evaluate("() => { accOf(window.__nid).pwMustChange = false; accLastPw = null; }")
            r = pg.evaluate(TRY, [nu, 'Ward#2569x']); print(f'[{eng}] {cid} log={r["log"]} user={r["user"]} must={r["must"]} last={r["last"]} done={r["done"][:60]!r}')
            if (r['log'] != [['fn', 'reset', 'Ward#2569x']] or r['user'] != 'old.user' or not r['must'] or r['last'] != 'old.user' or 'old.user' not in r['done']
                    or not r['msg'] or r['msg'][0][0] != 'showSuccess'):
                F(f'{cid} {eng} reset must keep the username and force a new password: {r}')
        pg.evaluate("() => { window.__rpcErr = { message: 'username_taken' }; }")
        r = pg.evaluate(TRY, ['other.name', 'Ward#2569x']); print(f'[{eng}] R8 log={r["log"]} msg={[m[:2] for m in r["msg"]]}')
        if len(r['log']) != 1 or r['log'][0][1] != 'acc_update_login' or r['user'] != 'old.user' or not r['msg'] or r['msg'][0][0] != 'showError' or 'ชื่อผู้ใช้และรหัสผ่านเดิมยังใช้ได้' not in r['msg'][0][2]:
            F(f'R8 {eng} rename failure must stop before password reset: {r}')
        pg.evaluate("() => { window.__rpcErr = null; }")
        r = pg.evaluate(TRY, ['new.user', 'Ward#2569x']); print(f'[{eng}] R7 log={r["log"]} user={r["user"]} must={r["must"]} last={r["last"]} done={r["done"][:60]!r}')
        ok = (len(r['log']) == 2 and r['log'][0][1] == 'acc_update_login' and '"p_new_username":"new.user"' in r['log'][0][2]
              and r['log'][1][:3] == ['fn', 'reset', 'Ward#2569x'] and r['user'] == 'new.user' and r['must'] and r['last'] == 'new.user' and 'new.user' in r['done']
              and r['msg'] and r['msg'][0][0] == 'showSuccess')
        if not ok: F(f'R7 {eng} valid reset: {r}')
        pg.close(); br.close()
if fails: print(f'RESET-892 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL RESET-892 CASES PASSED')
