#!/usr/bin/env python3
# R-10 (.886): คลังไฟล์กลาง (Drive ⇄ Supabase) บนมือถือ — ปุ่ม ดึง/แก้ไข/ลบ ต้องอยู่ในจอและกดได้จริง
# เรียกโค้ดจริงของระบบ: renderOrgPage() + gdVaultCardHTML() จาก Hospital/index.html (ไม่จำลอง DOM เอง)
# ใช้: python3 tests/test_886_vault_mobile.py --html Hospital/index.html [--engines chromium,webkit] [--widths 390,375,768,1280]
# ผ่าน = พิมพ์ "ALL R-10 CASES PASSED" · ล้ม = พิมพ์ "R10_FAIL ..." ทุกปุ่มที่หลุดจอ/ถูกบัง แล้ว exit 1
# Fixture เป็นข้อมูลปลอมทั้งหมด (ไม่มี ID/อีเมล/token จริง)
import argparse, os, sys
from playwright.sync_api import sync_playwright

ap = argparse.ArgumentParser()
ap.add_argument('--html', required=True)
ap.add_argument('--engines', default='chromium')
ap.add_argument('--widths', default='390,375,768,1280')
a = ap.parse_args()
path = os.path.abspath(a.html)
if not os.path.isfile(path):
    print('R10_FAIL html_not_found', path); sys.exit(1)

JS = r"""() => {
  const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  document.querySelectorAll('body > *').forEach(e => {
    const cs = getComputedStyle(e);
    if (cs.position === 'fixed' && +cs.zIndex >= 1000 && !e.contains(document.getElementById('tab-org'))) e.style.display = 'none';
  });
  window.gdVaultLoad = async () => {}; window.gdCanEdit = () => true; window.gdReady = () => true;
  window.hasEditAccess = () => true; window.isRestrictedUser = () => false;
  document.querySelectorAll('.tab-panel').forEach(p => p.classList.remove('active'));
  const tp = document.getElementById('tab-org'); tp.classList.add('active');
  let el = tp; while (el) { if (getComputedStyle(el).display === 'none') el.style.display = 'block'; el = el.parentElement; }
  const now = new Date().toISOString();
  gdVaultRows = [
    { drive_file_id: 'fake-file-1', filename: 'ตรวจสอบเวชระเบียน_Q1_2570_หอผู้ป่วย_ทดสอบยาวมากเพื่อดันความกว้าง.xlsx', category: 'เวชระเบียน_IC', period_ym: '2569-12', size_bytes: 25600, updated_at: now, uploaded_by: 'ผู้ทดสอบ หนึ่ง' },
    { drive_file_id: 'fake-file-2', filename: 'test_image.png', category: 'ตารางเวร', period_ym: '2569-12', size_bytes: 2638855, updated_at: now, note: 'ทดสอบ', uploaded_by: 'ผู้ทดสอบ สอง' }
  ];
  renderOrgPage();
  const card = document.getElementById('gdVaultCard');
  if (!card) return { err: 'gdVaultCard_not_rendered' };
  const r = card.getBoundingClientRect();
  const out = { vw: innerWidth, card: [Math.round(r.left), Math.round(r.right)], btns: [] };
  document.querySelectorAll('#gdVaultList .vf-btn').forEach(b => {
    b.scrollIntoView({ block: 'center', inline: 'nearest' });
    const q = b.getBoundingClientRect(), cx = q.left + q.width / 2, cy = q.top + q.height / 2;
    const hit = document.elementFromPoint(cx, cy);
    out.btns.push({ vf: b.dataset.vf, id: b.dataset.id, l: Math.round(q.left), r: Math.round(q.right),
      inView: q.left >= 0 && q.right <= innerWidth, hit: !!hit && (hit === b || b.contains(hit)),
      hitTag: hit ? (hit.tagName + (hit.id ? '#' + hit.id : '') + (hit.className && typeof hit.className === 'string' ? '.' + hit.className.split(' ')[0] : '')) : 'null' });
  });
  return out;
}"""

fails = 0
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch()
        for w in [int(x) for x in a.widths.split(',')]:
            pg = br.new_page(viewport={'width': w, 'height': 844})
            pg.route('**/*', lambda r: r.continue_() if r.request.url.startswith('file:') else r.abort())
            pg.goto('file://' + path); pg.wait_for_timeout(800)
            o = pg.evaluate(JS)
            if o.get('err'):
                print(f"R10_FAIL engine={eng} w={w} {o['err']}"); fails += 1; pg.close(); continue
            if len(o['btns']) != 6:
                print(f"R10_FAIL engine={eng} w={w} expected 6 buttons got {len(o['btns'])}"); fails += 1
            if o['card'][1] > w:
                print(f"R10_FAIL engine={eng} w={w} card_overflow right={o['card'][1]} > viewport={w}"); fails += 1
            for b in o['btns']:
                if not (b['inView'] and b['hit']):
                    print(f"R10_FAIL engine={eng} w={w} OFFSCREEN_OR_BLOCKED vf={b['vf']} id={b['id']} x=[{b['l']},{b['r']}] hit={b['hitTag']}"); fails += 1
            print(f"engine={eng} w={w} card={o['card']} buttons={len(o['btns'])}")
            pg.close()
        br.close()
if fails:
    print(f"R-10 FAILED: {fails} problem(s)"); sys.exit(1)
print('ALL R-10 CASES PASSED')
