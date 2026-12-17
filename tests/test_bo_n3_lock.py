#!/usr/bin/env python3
# WO-3 N-3 acceptance · Reviewer fixture · ล็อกการเข้าสู่ระบบ NURSES ADMIN HOUSE (Hospital-Admin/index.html) ฝั่งเครื่อง
# สัญญา: localStorage 'bo_li_fail' = JSON array ของเวลา (ms) ที่ล้มเพราะรหัสผิด · 'bo_li_lock' = เวลา (ms) ที่ปลดล็อก
#   ล้มเพราะรหัสผิดครบ 5 ครั้งภายใน 10 นาที -> ล็อก 15 นาที · ระหว่างล็อกห้ามเรียก sb.auth.signInWithPassword
#   ข้อความล็อกต้องมี "ล็อกไว้ 15 นาที" · เข้าระบบสำเร็จ -> ลบทั้งสองคีย์ · error ที่ไม่ใช่รหัสผิด (เน็ตล่ม) ไม่นับ
# N1 ล้ม 5 ครั้ง -> ครั้งที่ 6 ไม่เรียก sign-in + ข้อความล็อก
# N2 รีโหลดหน้า -> ยังล็อก (ไม่เรียก sign-in)
# N3 ล็อกหมดเวลา -> เรียก sign-in ได้ · สำเร็จแล้วลบ bo_li_fail และ bo_li_lock
# N4 ความล้มเหลวเก่ากว่า 10 นาทีไม่นับ (มีของเก่า 4 + ใหม่ 4 -> ยังไม่ล็อก)
# N5 error เครือข่าย 6 ครั้ง -> ไม่ล็อก
# ใช้: python3 tests/test_bo_n3_lock.py --html Hospital-Admin/index.html --sbjs <supabase.js 2.120.0 UMD> [--engines chromium,webkit]
# ผ่าน = "ALL BO-N3 CASES PASSED" · ล้ม = "BON3_FAIL N<n> ..." แล้ว exit 1
import argparse, os, sys
from playwright.sync_api import sync_playwright

ap = argparse.ArgumentParser()
ap.add_argument('--html', required=True); ap.add_argument('--sbjs', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args()
HTML = open(a.html, 'rb').read(); SBJS = open(a.sbjs, 'rb').read()
BASE = 'https://bo-n3.test/index.html'
SBJS_URL = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.120.0/dist/umd/supabase.js'
LOCK_TXT = 'ล็อกไว้ 15 นาที'

STUB = r"""() => {
  window.__calls = 0; window.__mode = window.__mode || 'bad';
  sb.auth.signInWithPassword = async () => { window.__calls++;
    if (window.__mode === 'ok') return { data: { user: null, session: null }, error: null };
    if (window.__mode === 'net') return { data: {}, error: { name: 'AuthRetryableFetchError', message: 'Failed to fetch', status: 0 } };
    return { data: {}, error: { name: 'AuthApiError', message: 'Invalid login credentials', status: 400, code: 'invalid_credentials' } }; };
  return true; }"""

fails = []
def F(m): fails.append(m); print('BON3_FAIL ' + m)

def route(r):
    u = r.request.url
    if u.split('#')[0] == BASE: return r.fulfill(status=200, content_type='text/html; charset=utf-8', body=HTML)
    if u == SBJS_URL: return r.fulfill(status=200, content_type='application/javascript', body=SBJS, headers={'access-control-allow-origin': '*'})
    return r.abort()

def ready(pg, mode='bad'):
    pg.wait_for_selector('#fLogin:not(.hidden)', state='visible', timeout=15000)
    pg.evaluate("m => { window.__mode = m; }", mode); pg.evaluate(STUB)

def submit(pg):
    before = pg.evaluate("() => window.__calls")
    pg.fill('#liEmail', 'owner@bo-n3.test'); pg.fill('#liPass', 'wrong-pass-123')
    pg.click('#fLogin button[type=submit]')
    pg.wait_for_timeout(250)
    return pg.evaluate("() => window.__calls") - before, (pg.text_content('#authMsg') or '')

def ls(pg): return pg.evaluate("() => [localStorage.getItem('bo_li_fail'), localStorage.getItem('bo_li_lock')]")

with sync_playwright() as p:
    for eng in a.engines.split(','):
        br = getattr(p, eng).launch(); ctx = br.new_context(viewport={'width': 390, 'height': 844})
        ctx.route('**/*', route)
        pg = ctx.new_page(); errs = []
        pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.goto(BASE); pg.evaluate("() => localStorage.clear()"); pg.reload(); ready(pg)
        # N1
        called = [submit(pg)[0] for _ in range(5)]
        c6, m6 = submit(pg)
        print(f'[{eng}] N1 calls={called} sixth_call={c6} msg={m6!r} ls={ls(pg)}')
        if called != [1, 1, 1, 1, 1]: F(f'N1 {eng} first 5 submits must each call sign-in, got {called}')
        if c6 != 0: F(f'N1 {eng} 6th submit still called sign-in (no lock)')
        if LOCK_TXT not in m6: F(f'N1 {eng} lock message missing "{LOCK_TXT}"')
        # N2
        pg.reload(); ready(pg); c, m = submit(pg)
        print(f'[{eng}] N2 after reload call={c} msg={m!r}')
        if c != 0 or LOCK_TXT not in m: F(f'N2 {eng} lock not persisted after reload (call={c})')
        # N3
        pg.evaluate("() => localStorage.setItem('bo_li_lock', String(Date.now() - 1000))")
        pg.evaluate("() => { window.__mode = 'ok'; }"); c, m = submit(pg); st = ls(pg)
        print(f'[{eng}] N3 expired-lock call={c} ls={st}')
        if c != 1: F(f'N3 {eng} expired lock still blocks sign-in')
        if st != [None, None]: F(f'N3 {eng} success did not clear bo_li_fail/bo_li_lock: {st}')
        # N4
        pg.evaluate("() => { localStorage.removeItem('bo_li_lock'); const o = Date.now() - 11*60*1000; localStorage.setItem('bo_li_fail', JSON.stringify([o, o+1, o+2, o+3])); window.__mode = 'bad'; }")
        called = [submit(pg)[0] for _ in range(5)]
        print(f'[{eng}] N4 old4+new calls={called} ls={ls(pg)}')
        if called != [1, 1, 1, 1, 1]: F(f'N4 {eng} failures older than 10 min were counted, calls={called}')
        # N5
        pg.evaluate("() => { localStorage.removeItem('bo_li_lock'); localStorage.removeItem('bo_li_fail'); window.__mode = 'net'; }")
        called = [submit(pg)[0] for _ in range(6)]; st = ls(pg)
        print(f'[{eng}] N5 network calls={called} ls={st}')
        if called != [1] * 6 or st[1] is not None: F(f'N5 {eng} network errors caused a lock, calls={called} ls={st}')
        if errs: F(f'pageerror {eng}: {errs[:3]}')
        br.close()
if fails: print(f'BO-N3 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL BO-N3 CASES PASSED')
