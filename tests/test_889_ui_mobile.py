#!/usr/bin/env python3
# WO-UI (.889) acceptance · Reviewer fixture · calls REAL functions of Hospital/index.html (fake data only)
# U1 ภาระงานรายบุคคล: ชื่ออยู่ในแท่ง (.lb-track) ทุกคน · ไม่มีชื่อนอกแท่ง · ขนาดแท่งเท่าเดิม (กว้าง ≤34px · สูงเท่าค่า --lbh)
# U2 แถบหัวเพจย่อย (#shLeft) มือถือ: ไม่เกิน 2 แถว (สูง ≤ 112px) · ไม่มีปุ่มหลุดจอ (ยกเว้นในแถวที่เลื่อนได้) · แถวบนปุ่มคำสั่ง ≤ 4 (ไม่นับปุ่มในสวิตช์แบ่งช่อง) · ปุ่มเดิมยังเข้าถึงได้ครบ
# U3 การ์ดข้อมูลหน่วยงาน: มีชื่อ รพ. + ชื่อแผนก · ไม่มี "เตียง" / "พักฟื้น"
# U4 ประวัติ Request Day: ตารางแบบเดียวกับแบบบันทึกแลกเวร (.schedule-wrapper > table.sw-rec · หัวตาราง 2 แถว) · ชื่อเต็ม · ไม่มีเซลล์ถูกตัด
# ใช้: python3 tests/test_889_ui_mobile.py --html Hospital/index.html [--engines chromium,webkit]
# ผ่าน = "ALL UI-889 CASES PASSED" · ล้ม = "UI889_FAIL U<n> ..." แล้ว exit 1
import argparse, os, sys
from playwright.sync_api import sync_playwright

ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
ap.add_argument('--swal', default='/tmp/sweetalert2.all.min.js')
a = ap.parse_args(); path = os.path.abspath(a.html)
swal = open(a.swal, 'rb').read() if os.path.isfile(a.swal) else b''

BOOT = r"""(a) => { const [role] = a;
  const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  const n = state.nurses.find(x => role === 'nurse' ? x.position !== 'หัวหน้าหอผู้ป่วย' : x.position === 'หัวหน้าหอผู้ป่วย') || state.nurses[0];
  currentLocalUser = { id: 'u-ui889', role, nurseId: n.id, username: 'ui889', name: n.name, active: true };
  window.shouldForcePwChange = () => false; return n.id; }"""

U1 = r"""() => {
  const longNm = 'นางสาวอาณัฐศกานต์ ทดสอบชื่อยาวมาก';
  const ns = state.nurses.slice(0, 12).map((n, i) => Object.assign({}, n, i === 5 ? { name: longNm } : {}));
  const list = ns.map((n, i) => ({ n, reg: i < 2 ? i + 3 : 20, ot: i < 2 ? i + 3 : 12 + (i % 4), total: i < 2 ? i + 3 : 32 + (i % 5) }));
  let host = document.querySelector('#tab-dashboard .dash-charts');
  const box = document.createElement('div'); box.className = 'card'; box.id = 'ui889Bars'; box.style.width = Math.min(innerWidth - 24, 900) + 'px';
  (host || document.body).appendChild(box);
  document.getElementById('tab-dashboard').classList.add('active');
  box.innerHTML = loadBarsHTML(list.sort((x, y) => x.total - y.total));
  const cols = [...box.querySelectorAll('.lb-col')], bad = [];
  cols.forEach((c, i) => {
    const tr = c.querySelector('.lb-track'); if (!tr) { bad.push(i + ':no-track'); return; }
    const t = tr.getBoundingClientRect(); if (t.width > 34.5) bad.push(i + ':track-wider-' + Math.round(t.width));
    const nmEl = [...c.querySelectorAll('*')].find(e => e.children.length === 0 && /[฀-๿]{2,}/.test(e.textContent || ''));
    if (!nmEl) { bad.push(i + ':no-name'); return; }
    if (!tr.contains(nmEl)) bad.push(i + ':name-outside-bar');
    const r = nmEl.getBoundingClientRect();
    if (r.top < t.top - 0.5 || r.bottom > t.bottom + 0.5 || r.left < t.left - 0.5 || r.right > t.right + 0.5) bad.push(i + ':name-overflows-bar');
  });
  const lh = getComputedStyle(cols[0].querySelector('.lb-track') || cols[0]).height;
  return { n: cols.length, bad, trackH: lh };
}"""

BASE_TOTAL = {'head:schedule': 25, 'head:ot': 9, 'head:swaps': 9, 'head:kpi': 11, 'head:nurses': 1, 'head:requests': 8, 'admin:accounts': 3, 'nurse:swaps': 4}   # จำนวนปุ่ม/ตัวเลือกใน .888 (ต้องไม่ลด)
TABS = [('head', 'schedule'), ('head', 'ot'), ('head', 'swaps'), ('head', 'kpi'), ('head', 'nurses'), ('head', 'requests'), ('admin', 'accounts'), ('nurse', 'swaps')]
U2 = r"""(a) => { const [tab] = a; switchTab(tab); return new Promise(res => setTimeout(() => {
  const h = document.getElementById('shLeft'); if (!h || !h.offsetParent) return res({ skip: 'no-shLeft' });
  const hr = h.getBoundingClientRect(), vw = innerWidth;
  const ctl = [...h.querySelectorAll('button, select')].filter(e => e.offsetWidth && e.offsetHeight);
  const inScroller = e => { let p = e.parentElement; while (p && p !== h.parentElement) { const s = getComputedStyle(p); if (/(auto|scroll)/.test(s.overflowX) && p.scrollWidth > p.clientWidth) return true; p = p.parentElement; } return false; };
  const off = ctl.filter(e => { const b = e.getBoundingClientRect(); return (b.right > vw + 1 || b.left < -1) && !inScroller(e); }).map(e => (e.id || e.className || '').toString().slice(0, 24) + '|' + (e.title || e.textContent || '').trim().slice(0, 24));
  const tops = ctl.map(e => Math.round(e.getBoundingClientRect().top)), top0 = Math.min(...tops);
  const seg = e => { const q = e.parentElement; return !!q && /(switch|vsw|seg)/i.test(String(q.className || '')) && q.querySelectorAll(':scope > button').length >= 2; };
  const row1 = ctl.filter(e => Math.round(e.getBoundingClientRect().top) <= top0 + 8 && e.tagName === 'BUTTON' && !seg(e));
  const hidden = [...h.querySelectorAll('button, select')].length + [...document.querySelectorAll('.ovf-slot button, [id$="Ovf"] button')].filter(e => !h.contains(e)).length;
  res({ h: Math.round(hr.height), off, row1: row1.length, total: hidden });
}, 1500)); }"""

U3 = r"""() => { state.orgInfo = Object.assign({}, state.orgInfo, { hospital: 'โรงพยาบาลทดสอบยูไอ', ward: 'หอผู้ป่วยทดสอบยูไอ', beds: 30, maxBeds: 45 });
  try { switchTab('org'); } catch (e) {} try { renderOrgPage(); } catch (e) { return { err: e.message }; }
  const t = document.querySelector('.org-hero'); if (!t) return { err: 'no .org-hero' };
  const s = t.textContent.replace(/\s+/g, ' '); return { s }; }"""

U4 = r"""() => { const V = { y: 2027, m: 2 }, key = V.y + '-' + V.m, ns = state.nurses.slice(0, 3);
  ns[1] = Object.assign({}, ns[1], { name: 'นางสาวณัฐกาญจน์ ทดสอบนามสกุลยาวมากเป็นพิเศษ' });
  state.nurses = state.nurses.map(n => n.id === ns[1].id ? ns[1] : n);
  drLogDb[key] = { t: Date.now(), rows: [
    { nurse_id: ns[0].id, req_date: '2027-02-28', act: 'add', code: 'ด', from_code: null, at: '2026-12-16T10:00:00Z' },
    { nurse_id: ns[1].id, req_date: '2027-02-10', act: 'add', code: 'X', from_code: null, at: '2026-12-16T09:00:00Z' },
    { nurse_id: ns[1].id, req_date: '2027-02-08', act: 'chg', code: 'VA', from_code: 'X', at: '2026-12-16T08:00:00Z' },
    { nurse_id: ns[2].id, req_date: '2027-02-09', act: 'del', code: 'X', from_code: null, at: '2026-12-16T07:00:00Z' } ] };
  const box = document.createElement('div'); box.style.width = (innerWidth - 24) + 'px'; box.innerHTML = drLogHTML(V);
  document.getElementById('tab-dashboard').classList.add('active'); document.querySelector('#tab-dashboard').appendChild(box);
  const card = box.querySelector('#drLogCard'); if (!card) return { err: 'no #drLogCard' };
  const wrap = card.querySelector('.schedule-wrapper'), tb = card.querySelector('table.sw-rec');
  const hr = tb ? tb.querySelectorAll('thead tr').length : 0, grp = tb ? !!tb.querySelector('thead th[colspan]') : false;
  const cut = tb ? [...tb.querySelectorAll('tbody td')].filter(td => td.scrollWidth > td.clientWidth + 1).length : -1;
  const full = tb ? tb.textContent.includes('นางสาวณัฐกาญจน์ ทดสอบนามสกุลยาวมากเป็นพิเศษ') : false;
  const ox = wrap ? getComputedStyle(wrap).overflowX : '';
  return { wrap: !!wrap, inWrap: !!(wrap && tb && wrap.contains(tb)), hr, grp, cut, full, ox };
}"""

fails = []
def F(m): fails.append(m); print('UI889_FAIL ' + m)
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch()
        def page(w, role):
            pg = br.new_page(viewport={'width': w, 'height': 844})
            def rt(r):
                u = r.request.url
                if 'sweetalert2' in u and swal: r.fulfill(status=200, content_type='application/javascript', body=swal)
                elif u.startswith('file:'): r.continue_()
                else: r.abort()
            pg.route('**/*', rt); pg.goto('file://' + path); pg.wait_for_timeout(1200); pg.evaluate(BOOT, [role]); return pg
        for w in (390, 1280):
            pg = page(w, 'head'); o = pg.evaluate(U1); pg.close()
            print(f'[{eng} w={w}] U1 cols={o["n"]} trackH={o["trackH"]} bad={o["bad"][:6]}')
            if o['n'] < 12 or o['bad']: F(f'U1 {eng} w={w} {o["bad"][:6]}')
        for w in (390, 375):
            for role, tab in TABS:
                pg = page(w, role); o = pg.evaluate(U2, [tab]); pg.close()
                if o.get('skip'): print(f'[{eng} w={w}] U2 {role}:{tab} none'); continue
                print(f'[{eng} w={w}] U2 {role}:{tab} h={o["h"]} row1={o["row1"]} off={len(o["off"])} total={o["total"]}')
                if o['h'] > 112: F(f'U2 {eng} w={w} {role}:{tab} height {o["h"]}>112')
                if o['off']: F(f'U2 {eng} w={w} {role}:{tab} offscreen {o["off"]}')
                if o['row1'] > 4: F(f'U2 {eng} w={w} {role}:{tab} row1 buttons {o["row1"]}>4')
                if o['total'] < BASE_TOTAL[f'{role}:{tab}']: F(f'U2 {eng} w={w} {role}:{tab} controls {o["total"]} < .888 baseline {BASE_TOTAL[role + ":" + tab]} (ปุ่มหาย)')
        pg = page(390, 'admin'); o = pg.evaluate(U3); pg.close()
        print(f'[{eng}] U3 {o}')
        if o.get('err'): F('U3 ' + o['err'])
        else:
            s = o['s']
            if 'โรงพยาบาลทดสอบยูไอ' not in s or 'หอผู้ป่วยทดสอบยูไอ' not in s: F('U3 missing hospital/ward name')
            if 'เตียง' in s or 'พักฟื้น' in s: F('U3 hero still shows beds/LOS')
        pg = page(390, 'head'); o = pg.evaluate(U4); pg.close()
        print(f'[{eng}] U4 {o}')
        if o.get('err'): F('U4 ' + o['err'])
        else:
            if not (o['wrap'] and o['inWrap']): F('U4 table not inside .schedule-wrapper')
            if o['hr'] != 2 or not o['grp']: F(f'U4 header rows={o["hr"]} grouped={o["grp"]} (need 2 rows + colspan group)')
            if o['cut'] != 0: F(f'U4 truncated cells={o["cut"]}')
            if not o['full']: F('U4 full name (with prefix + surname) not shown')
            if o['ox'] not in ('auto', 'scroll'): F(f'U4 wrapper overflow-x={o["ox"]}')
        br.close()
if fails: print(f'UI-889 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL UI-889 CASES PASSED')
