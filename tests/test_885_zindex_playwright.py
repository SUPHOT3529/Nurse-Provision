#!/usr/bin/env python3
"""
Playwright real-browser z-index & XSS verification for build 2026.12.16.885 (F-7 CI)
Implements F7-2, F7-3, F7-4, F7-5:
  - F7-2: Downloads SweetAlert2 without fake Google-Agent UA and verifies sha384
          against the exact <script integrity="sha384-..."> in Hospital/index.html.
  - F7-3: Exercises the REAL app flow: calls openForcePwModal() -> submits Step 1
          (invalid creds -> checks inline #fpwErr1 visibility & hit-test, then valid
          creds -> advances to Step 2) -> submits Step 2 (weak pw -> checks inline
          #fpwErr2 visibility & hit-test, then strong pw -> clicks real "ยืนยัน" button)
          -> asserts document.elementFromPoint hits BOTH ".swal2-confirm" ("ตกลง") and
          ".swal2-cancel" ("ย้อนกลับไปแก้") above #forcePwOverlay -> verifies cancel &
          confirm flows end-to-end.
  - F7-4: Exercises the REAL openAddNurse() duplicate staffCode validation path (~L27166)
          with XSS payloads in staffCode & dupCode.name -> verifies Swal.showValidationMessage
          renders literal text with 0 injected elements and window.__xssFired === False.
  - F7-5: Logs exact Playwright version and browser.version for every engine tested.
"""
import argparse
import base64
import hashlib
import importlib.metadata
import os
import re
import sys
import urllib.request
from playwright.sync_api import sync_playwright

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))


def parse_args():
    ap = argparse.ArgumentParser(description="Real-browser Playwright z-index & XSS suite (F-7)")
    ap.add_argument(
        "--engines",
        default=os.environ.get("PW_ENGINES", "chromium,webkit"),
        help="Comma-separated engines: chromium,webkit (default: chromium,webkit)",
    )
    ap.add_argument(
        "--device",
        default=os.environ.get("PW_DEVICE", ""),
        help='Optional Playwright device name (e.g. "iPhone 13"). Default: 390x844 @2x',
    )
    ap.add_argument(
        "--html",
        default=os.environ.get("HOSPITAL_HTML") or os.path.abspath(os.path.join(SCRIPT_DIR, "../Hospital/index.html")),
        help="Path to Hospital/index.html",
    )
    ap.add_argument(
        "--screenshot-dir",
        default=os.environ.get("SCREENSHOT_DIR") or os.path.abspath(os.path.join(SCRIPT_DIR, "../Evidence/screenshots")),
        help="Directory to save WebKit screenshots",
    )
    ap.add_argument(
        "--no-screenshots",
        action="store_true",
        help="Do not save screenshots (useful for negative bug-catching runs)",
    )
    return ap.parse_args()


def load_verified_swal(html_path):
    """F7-2: Extract SweetAlert2 src & integrity from index.html, download/cache, verify sha384."""
    html = open(html_path, encoding="utf-8").read()
    m = re.search(
        r'<script\s+[^>]*src="(https://[^"]*sweetalert2[^"]*)"[^>]*integrity="(sha384-[A-Za-z0-9+/=]+)"[^>]*>',
        html,
    )
    if not m:
        sys.exit("FAIL [F7-2]: Could not find SweetAlert2 <script src=... integrity=sha384-...> in index.html")
    swal_url, expected_integrity = m.group(1), m.group(2)

    cache_path = "/tmp/sweetalert2.all.min.js"
    swal_bytes = None
    if os.path.isfile(cache_path):
        cand = open(cache_path, "rb").read()
        cand_sri = "sha384-" + base64.b64encode(hashlib.sha384(cand).digest()).decode("ascii")
        if cand_sri == expected_integrity:
            swal_bytes = cand

    if swal_bytes is None:
        with urllib.request.urlopen(swal_url, timeout=20) as resp:
            swal_bytes = resp.read()
        actual_sri = "sha384-" + base64.b64encode(hashlib.sha384(swal_bytes).digest()).decode("ascii")
        if actual_sri != expected_integrity:
            sys.exit(f"FAIL [F7-2]: SweetAlert2 sha384 mismatch! expected={expected_integrity} actual={actual_sri}")
        with open(cache_path, "wb") as wf:
            wf.write(swal_bytes)

    verified_sri = "sha384-" + base64.b64encode(hashlib.sha384(swal_bytes).digest()).decode("ascii")
    assert verified_sri == expected_integrity, f"FAIL [F7-2]: sha384 mismatch ({verified_sri} != {expected_integrity})"
    print(f"PASS [F7-2] SweetAlert2 SRI verified: {verified_sri} ({len(swal_bytes)} bytes)")
    return swal_bytes


def launch_browser(p, engine_name):
    if engine_name == "chromium":
        try:
            return p.chromium.launch(args=["--no-sandbox"])
        except Exception:
            if os.path.isfile("/usr/bin/chromium"):
                return p.chromium.launch(executable_path="/usr/bin/chromium", args=["--no-sandbox"])
            raise
    elif engine_name == "webkit":
        return p.webkit.launch()
    else:
        raise ValueError(f"Unsupported engine: {engine_name}")


def run_browser_suite(p, engine_name, url, swal_bytes, device_name, save_shots, screenshot_dir):
    browser = launch_browser(p, engine_name)
    print(f"INFO [{engine_name:8s}] browser.version={browser.version} device={device_name or '390x844@2x'}")

    if device_name:
        if device_name not in p.devices:
            browser.close()
            sys.exit(f"FAIL: Playwright device not found: {device_name}")
        ctx_opts = dict(p.devices[device_name])
        ctx_opts.pop("default_browser_type", None)
        context = browser.new_context(**ctx_opts)
    else:
        context = browser.new_context(viewport={"width": 390, "height": 844}, device_scale_factor=2)

    page = context.new_page()

    def handle_route(route):
        u = route.request.url
        if "sweetalert2" in u:
            route.fulfill(status=200, content_type="application/javascript", body=swal_bytes)
        elif u.startswith(("file:", "data:")):
            route.continue_()
        else:
            route.abort()

    page.route("**/*", handle_route)
    page.goto(url, wait_until="domcontentloaded", timeout=30000)
    page.wait_for_function("() => typeof Swal !== 'undefined' && typeof openForcePwModal === 'function'", timeout=20000)

    # Stub supabaseClient + auth globals so REAL openForcePwModal() & Step 1/2 handlers run end-to-end
    opened = page.evaluate("""() => {
      window.__f7Calls = { signIn: 0, rpc: [], updateUser: 0, signOut: 0 };
      supabaseClient = {
        auth: {
          signInWithPassword: async ({ email, password }) => {
            window.__f7Calls.signIn++;
            if (email === 'koryai_old@ward1.local' && password === 'OldPass!123') {
              return { data: { user: { id: 'u-f7-nurse-1', email } }, error: null };
            }
            return { data: { user: null }, error: { message: 'Invalid login credentials' } };
          },
          updateUser: async ({ password }) => {
            window.__f7Calls.updateUser++;
            return { data: { user: { id: 'u-f7-nurse-1' } }, error: null };
          },
          signOut: async () => {
            window.__f7Calls.signOut++;
            return { error: null };
          },
        },
        rpc: async (name, args) => {
          window.__f7Calls.rpc.push({ name, args });
          return { data: { username: args && args.p_username }, error: null };
        },
        from: (tbl) => ({
          select: () => ({
            eq: () => ({
              maybeSingle: async () => ({ data: { pw_must_change: false }, error: null }),
            }),
          }),
        }),
      };
      currentUser = { id: 'u-f7-nurse-1', email: 'koryai_old@ward1.local' };
      currentLocalUser = {
        id: 'u-f7-nurse-1',
        orgOwnerId: 'org-f7-1',
        role: 'nurse',
        username: 'koryai_old',
        displayName: 'พยาบาลทดสอบ F7',
        pwMustChange: true,
      };
      const gate = document.getElementById('authGate');
      if (gate) gate.classList.add('hidden');
      document.body.classList.add('auth-ready');
      return openForcePwModal();
    }""")
    assert opened is True, f"[{engine_name}] openForcePwModal() returned {opened}, expected True"

    # 1) F7-3 Step 1 inline error (#fpwErr1) via real form fill + click
    page.fill("#fpwOldUser", "wrong_user")
    page.fill("#fpwOldPw", "WrongPass!1")
    page.click("#fpwStep1Btn")
    page.wait_for_function("() => { const e = document.getElementById('fpwErr1'); return e && getComputedStyle(e).display !== 'none' && e.textContent.trim().length > 0; }", timeout=5000)

    err1_res = page.evaluate("""() => {
      const el = document.getElementById('fpwErr1');
      const r = el.getBoundingClientRect();
      const cx = r.left + r.width / 2;
      const cy = r.top + r.height / 2;
      const hit = document.elementFromPoint(cx, cy);
      return {
        text: el.textContent.trim(),
        w: Math.round(r.width),
        h: Math.round(r.height),
        hitSelf: !!(hit && (hit === el || el.contains(hit))),
        hitTag: hit ? hit.tagName + '#' + hit.id : null,
      };
    }""")
    assert err1_res["hitSelf"] and err1_res["w"] > 0 and err1_res["h"] > 0, f"[{engine_name}] #fpwErr1 obscured/invisible: {err1_res}"
    print(f"PASS [{engine_name:8s}] F7-3 Step 1 inline #fpwErr1 visible & unobstructed: '{err1_res['text']}'")
    if save_shots:
        page.screenshot(path=os.path.join(screenshot_dir, f"01_{engine_name}_step1_inline_err.png"), animations="disabled")

    # 2) F7-3 Step 1 valid credentials -> advance to Step 2
    page.fill("#fpwOldUser", "koryai_old")
    page.fill("#fpwOldPw", "OldPass!123")
    page.click("#fpwStep1Btn")
    page.wait_for_function("() => !document.getElementById('fpwStep2').classList.contains('fpw-hide')", timeout=5000)

    # 3) F7-3 Step 2 inline error (#fpwErr2) via real form fill + click
    page.fill("#fpwNewUser", "koryai_new")
    page.fill("#fpwNewPw", "weak")
    page.fill("#fpwConfirmPw", "weak")
    page.click("#fpwStep2Btn")
    page.wait_for_function("() => { const e = document.getElementById('fpwErr2'); return e && getComputedStyle(e).display !== 'none' && e.textContent.trim().length > 0; }", timeout=5000)

    err2_res = page.evaluate("""() => {
      const el = document.getElementById('fpwErr2');
      const r = el.getBoundingClientRect();
      const cx = r.left + r.width / 2;
      const cy = r.top + r.height / 2;
      const hit = document.elementFromPoint(cx, cy);
      return {
        text: el.textContent.trim(),
        w: Math.round(r.width),
        h: Math.round(r.height),
        hitSelf: !!(hit && (hit === el || el.contains(hit))),
        hitTag: hit ? hit.tagName + '#' + hit.id : null,
      };
    }""")
    assert err2_res["hitSelf"] and err2_res["w"] > 0 and err2_res["h"] > 0, f"[{engine_name}] #fpwErr2 obscured/invisible: {err2_res}"
    print(f"PASS [{engine_name:8s}] F7-3 Step 2 inline #fpwErr2 visible & unobstructed: '{err2_res['text']}'")
    if save_shots:
        page.screenshot(path=os.path.join(screenshot_dir, f"02_{engine_name}_step2_inline_err.png"), animations="disabled")

    # 4) F7-3 Step 2 valid strong password -> click REAL "ยืนยัน" -> real Swal "โปรดจดจำ..." modal
    page.fill("#fpwNewUser", "koryai_new")
    page.fill("#fpwNewPw", "NewStrong!2026")
    page.fill("#fpwConfirmPw", "NewStrong!2026")
    page.click("#fpwStep2Btn")
    page.wait_for_selector(".swal2-confirm", state="visible", timeout=5000)
    page.wait_for_selector(".swal2-cancel", state="visible", timeout=5000)
    page.wait_for_timeout(150)

    modal_res = page.evaluate("""() => {
      const cont = document.querySelector('.swal2-container');
      const ov = document.getElementById('forcePwOverlay');
      const title = (document.querySelector('.swal2-title') || {}).textContent || '';
      const okBtn = document.querySelector('.swal2-confirm');
      const cancelBtn = document.querySelector('.swal2-cancel');
      const checkBtn = (btn) => {
        const r = btn.getBoundingClientRect();
        const cx = r.left + r.width / 2;
        const cy = r.top + r.height / 2;
        const hit = document.elementFromPoint(cx, cy);
        return {
          text: btn.textContent.trim(),
          cx: Math.round(cx),
          cy: Math.round(cy),
          hitIsBtn: !!(hit && (hit === btn || btn.contains(hit))),
          hitDesc: hit ? (hit.tagName + '#' + hit.id + '.' + String(hit.className || '')) : null,
        };
      };
      return {
        title: title.trim(),
        swalZ: parseInt(getComputedStyle(cont).zIndex || '0', 10),
        overlayZ: parseInt(getComputedStyle(ov).zIndex || '0', 10),
        ok: checkBtn(okBtn),
        cancel: checkBtn(cancelBtn),
      };
    }""")

    assert "โปรดจดจำชื่อผู้ใช้และรหัสผ่านเข้าใช้งานใหม่" in modal_res["title"], f"[{engine_name}] Unexpected modal title: {modal_res['title']}"
    assert modal_res["ok"]["hitIsBtn"], (
        f"[{engine_name}] F7-3 .swal2-confirm ({modal_res['ok']['cx']},{modal_res['ok']['cy']}) "
        f"hit {modal_res['ok']['hitDesc']} instead of button! swalZ={modal_res['swalZ']} overlayZ={modal_res['overlayZ']}"
    )
    assert modal_res["cancel"]["hitIsBtn"], (
        f"[{engine_name}] F7-3 .swal2-cancel ({modal_res['cancel']['cx']},{modal_res['cancel']['cy']}) "
        f"hit {modal_res['cancel']['hitDesc']} instead of button! swalZ={modal_res['swalZ']} overlayZ={modal_res['overlayZ']}"
    )
    assert modal_res["swalZ"] > modal_res["overlayZ"], f"[{engine_name}] swalZ={modal_res['swalZ']} <= overlayZ={modal_res['overlayZ']}"
    print(
        f"PASS [{engine_name:8s}] F7-3 Real 'โปรดจดจำ...' modal: "
        f"confirm({modal_res['ok']['cx']},{modal_res['ok']['cy']})='{modal_res['ok']['text']}' & "
        f"cancel({modal_res['cancel']['cx']},{modal_res['cancel']['cy']})='{modal_res['cancel']['text']}' "
        f"above #forcePwOverlay (zIndex {modal_res['swalZ']}>{modal_res['overlayZ']})"
    )
    if save_shots:
        page.screenshot(path=os.path.join(screenshot_dir, f"03_{engine_name}_remember_creds_modal.png"), animations="disabled")

    # Click "ย้อนกลับไปแก้" -> modal closes and Step 2 remains open
    page.click(".swal2-cancel")
    page.wait_for_function("() => !document.querySelector('.swal2-popup')", timeout=5000)
    assert page.evaluate("() => !document.getElementById('fpwStep2').classList.contains('fpw-hide')"), f"[{engine_name}] Cancel did not stay on Step 2"

    # Click "ยืนยัน" again -> click "ตกลง" -> real save + signOutToLogin completes
    page.click("#fpwStep2Btn")
    page.wait_for_selector(".swal2-confirm", state="visible", timeout=5000)
    page.click(".swal2-confirm")
    page.wait_for_function("() => document.getElementById('forcePwOverlay').classList.contains('hidden')", timeout=5000)
    calls = page.evaluate("() => window.__f7Calls")
    assert calls["updateUser"] == 1 and calls["signOut"] == 1, f"[{engine_name}] Unexpected forcePw completion calls: {calls}"
    print(f"PASS [{engine_name:8s}] F7-3 Cancel & Confirm end-to-end flow completed (rpc={len(calls['rpc'])}, updateUser={calls['updateUser']}, signOut={calls['signOut']})")

    # 5) F7-4 Live DOM XSS check via REAL openAddNurse() duplicate staffCode (~L27166)
    page.evaluate("""() => {
      window.__xssFired = false;
      const gate = document.getElementById('authGate');
      if (gate) gate.classList.add('hidden');
      state.nurses = [{
        id: 'n_xss_1',
        name: '<img src=x onerror="window.__xssFired=true">สมหญิง',
        staffCode: '<svg onload="window.__xssFired=true">0905',
        position: Object.keys(POSITIONS)[0] || 'พยาบาลวิชาชีพ',
      }];
      openAddNurse();
    }""")
    page.wait_for_selector("#add-code", state="visible", timeout=5000)
    page.fill("#add-name", "พยาบาลทดสอบ")
    page.fill("#add-code", '<svg onload="window.__xssFired=true">0905')
    page.fill("#add-tenure", "5")
    page.click(".swal2-confirm")
    page.wait_for_selector(".swal2-validation-message", state="visible", timeout=5000)

    xss_res = page.evaluate("""() => {
      const vm = document.querySelector('.swal2-validation-message');
      const injected = vm ? vm.querySelectorAll('img,svg,script').length : -1;
      const text = vm ? vm.textContent : '';
      return { injected, text, fired: window.__xssFired };
    }""")
    assert xss_res["injected"] == 0, f"[{engine_name}] F7-4 XSS injected elements: {xss_res['injected']}"
    assert xss_res["fired"] is False, f"[{engine_name}] F7-4 XSS handler fired!"
    assert "<img src=x" in xss_res["text"] and "<svg onload=" in xss_res["text"], f"[{engine_name}] F7-4 literal XSS text missing: {xss_res['text']}"
    print(f"PASS [{engine_name:8s}] F7-4 Real openAddNurse() XSS check: injected=0, fired=False, literal text rendered")
    if save_shots:
        page.screenshot(path=os.path.join(screenshot_dir, f"04_{engine_name}_xss_openAddNurse.png"), animations="disabled")

    page.evaluate("() => Swal.close()")
    browser.close()


def main():
    args = parse_args()
    if not os.path.isfile(args.html):
        sys.exit(f"FAIL: Hospital/index.html not found at {args.html}")

    pw_ver = importlib.metadata.version("playwright")
    print(f"INFO Playwright version={pw_ver} html={os.path.abspath(args.html)}")

    swal_bytes = load_verified_swal(args.html)
    url = "file://" + os.path.abspath(args.html)
    engines = [e.strip() for e in args.engines.split(",") if e.strip()]
    if not args.no_screenshots:
        os.makedirs(args.screenshot_dir, exist_ok=True)

    with sync_playwright() as p:
        for eng in engines:
            save_shots = (not args.no_screenshots) and (eng == "webkit")
            run_browser_suite(p, eng, url, swal_bytes, args.device, save_shots, args.screenshot_dir)

    print(f"\nALL PLAYWRIGHT F-7 CHECKS PASSED (engines={','.join(engines)}, device={args.device or '390x844@2x'})")


if __name__ == "__main__":
    main()
