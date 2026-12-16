#!/usr/bin/env python3
"""
A-05 Automated Audit Test Suite for Hospital-Admin/index.html
Covers:
  1. Static CSP & inline JS syntax audit (SHA-256 missing=0/stale=0, exact script-src paths,
     no bare cdn.jsdelivr.net, no bare https: in img-src, node --check on all inline scripts).
  2. Independent SRI verification from npm registry tarballs (never CDN).
  3. Real-browser verification on Chromium + WebKit (390x844):
     securitypolicyviolation == 0, pageerror == 0, window.supabase loaded, loadExcelJS() -> window.ExcelJS loaded.
  4. Negative bug-catching test on Chromium + WebKit (390x844):
     inject unapproved cdn.jsdelivr.net/npm/lodash@4.17.21/lodash.min.js -> assert CSP blocks it
     and inspect violatedDirective / effectiveDirective / blockedURI.
  5. Fingerprint logging: sha256 of Hospital-Admin/index.html + git rev-parse HEAD.
"""

import argparse
import base64
import hashlib
import io
import os
import re
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request
from html.parser import HTMLParser
from pathlib import Path

from playwright.sync_api import sync_playwright

USER_AGENT = "Mozilla/5.0 (compatible; Google-Agent; +https://developers.google.com/crawling/docs/crawlers-fetchers/google-agent)"

NPM_PACKAGES = {
    "supabase": {
        "cdn_url": "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.120.0/dist/umd/supabase.js",
        "npm_url": "https://registry.npmjs.org/@supabase/supabase-js/-/supabase-js-2.120.0.tgz",
        "tar_member": "package/dist/umd/supabase.js",
        "cache_name": "supabase-js-2.120.0.tgz",
    },
    "exceljs": {
        "cdn_url": "https://cdn.jsdelivr.net/npm/exceljs@4.4.0/dist/exceljs.min.js",
        "npm_url": "https://registry.npmjs.org/exceljs/-/exceljs-4.4.0.tgz",
        "tar_member": "package/dist/exceljs.min.js",
        "cache_name": "exceljs-4.4.0.tgz",
    },
}

# 1x1 transparent PNG for static local icon/image placeholders when sibling assets are absent
TRANSPARENT_PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
)

LODASH_URL = "https://cdn.jsdelivr.net/npm/lodash@4.17.21/lodash.min.js"


class ScriptAndCspParser(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=False)
        self.csp_metas = []
        self.scripts = []
        self._in_script = False
        self._cur_attrs = {}
        self._cur_chunks = []
        self._cur_line = 0

    def handle_starttag(self, tag, attrs):
        tag_l = tag.lower()
        attr_dict = {k.lower(): (v or "") for k, v in attrs}
        if tag_l == "meta" and attr_dict.get("http-equiv", "").lower() == "content-security-policy":
            self.csp_metas.append((self.getpos()[0], attr_dict.get("content", "")))
        elif tag_l == "script":
            self._in_script = True
            self._cur_attrs = attr_dict
            self._cur_chunks = []
            self._cur_line = self.getpos()[0]

    def handle_data(self, data):
        if self._in_script:
            self._cur_chunks.append(data)

    def handle_endtag(self, tag):
        if tag.lower() == "script" and self._in_script:
            self.scripts.append(
                {
                    "line": self._cur_line,
                    "attrs": self._cur_attrs,
                    "content": "".join(self._cur_chunks),
                }
            )
            self._in_script = False
            self._cur_attrs = {}
            self._cur_chunks = []


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    h.update(path.read_bytes())
    return h.hexdigest()


def sha256_csp_hash(text: str) -> str:
    digest = hashlib.sha256(text.encode("utf-8")).digest()
    return "'sha256-" + base64.b64encode(digest).decode("ascii") + "'"


def sha384_sri(data: bytes) -> str:
    digest = hashlib.sha384(data).digest()
    return "sha384-" + base64.b64encode(digest).decode("ascii")


def parse_csp(csp_str: str) -> dict:
    directives = {}
    for part in csp_str.split(";"):
        part = part.strip()
        if not part:
            continue
        tokens = part.split()
        directives[tokens[0].lower()] = tokens[1:]
    return directives


def download_npm_tarball(url: str, cache_dir: Path | None, cache_name: str) -> bytes:
    if cache_dir is not None:
        cached = cache_dir / cache_name
        if cached.is_file() and cached.stat().st_size > 0:
            print(f"  [npm-cache] Using cached tarball: {cached.name} ({cached.stat().st_size} bytes)")
            return cached.read_bytes()

    last_err = None
    for attempt in range(1, 4):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = resp.read()
            if data:
                if cache_dir is not None:
                    cache_dir.mkdir(parents=True, exist_ok=True)
                    (cache_dir / cache_name).write_bytes(data)
                return data
        except Exception as exc:
            last_err = exc
            time.sleep(1.5 * attempt)

    # Fallback to curl --retry 3 if urllib encountered transient chunked transfer errors
    with tempfile.NamedTemporaryFile(suffix=".tgz", delete=False) as tf:
        tmp_path = tf.name
    try:
        res = subprocess.run(
            ["curl", "-fsSL", "--retry", "3", "-A", USER_AGENT, "-o", tmp_path, url],
            capture_output=True,
            text=True,
            check=False,
        )
        if res.returncode == 0:
            data = Path(tmp_path).read_bytes()
            if cache_dir is not None:
                cache_dir.mkdir(parents=True, exist_ok=True)
                (cache_dir / cache_name).write_bytes(data)
            return data
        raise RuntimeError(f"Failed downloading {url}: urllib={last_err}; curl={res.stderr.strip()}")
    finally:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)


def extract_tar_member(tgz_bytes: bytes, member_name: str) -> bytes:
    with tarfile.open(fileobj=io.BytesIO(tgz_bytes), mode="r:gz") as tf:
        member = tf.getmember(member_name)
        f = tf.extractfile(member)
        assert f is not None, f"Could not read {member_name} from tarball"
        return f.read()


def get_git_commit(repo_dir: Path | None) -> str:
    if repo_dir is None or not repo_dir.exists():
        return "(no git repo provided)"
    res = subprocess.run(
        ["git", "-C", str(repo_dir), "rev-parse", "HEAD"],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode == 0:
        return res.stdout.strip()
    return "(not a git repo)"


def run_static_csp_audit(html_text: str):
    print("\n=== [1] Static CSP & Inline JS Syntax Audit ===")
    parser = ScriptAndCspParser()
    parser.feed(html_text)
    parser.close()

    assert len(parser.csp_metas) == 1, f"Expected exactly 1 CSP meta tag, found {len(parser.csp_metas)}"
    csp_line, csp_content = parser.csp_metas[0]
    directives = parse_csp(csp_content)
    print(f"  CSP meta tag found at line {csp_line} ({len(directives)} directives)")

    script_src = directives.get("script-src", [])
    img_src = directives.get("img-src", [])
    assert script_src, "Missing script-src directive"
    assert img_src, "Missing img-src directive"

    # 1a. Inline script SHA-256 hashes (missing=0, stale=0) + node --check
    inline_scripts = [s for s in parser.scripts if "src" not in s["attrs"]]
    external_scripts = [s for s in parser.scripts if "src" in s["attrs"]]
    assert len(inline_scripts) >= 1, "No inline scripts found"

    computed_hashes = set()
    for idx, sc in enumerate(inline_scripts, start=1):
        h = sha256_csp_hash(sc["content"])
        computed_hashes.add(h)
        with tempfile.NamedTemporaryFile("w", suffix=".js", encoding="utf-8", delete=False) as tf:
            tf.write(sc["content"])
            js_path = tf.name
        try:
            chk = subprocess.run(["node", "--check", js_path], capture_output=True, text=True, check=False)
            assert chk.returncode == 0, f"node --check failed on inline script #{idx} (line {sc['line']}): {chk.stderr}"
        finally:
            os.unlink(js_path)
        print(f"  PASS [inline #{idx} L{sc['line']}]: node --check OK, hash={h}")

    csp_hashes = {t for t in script_src if t.startswith("'sha256-") and t.endswith("'")}
    missing = computed_hashes - csp_hashes
    stale = csp_hashes - computed_hashes
    assert len(missing) == 0, f"Missing inline script hashes in CSP: {missing}"
    assert len(stale) == 0, f"Stale inline script hashes in CSP: {stale}"
    print(f"  PASS [CSP hashes]: inline={len(computed_hashes)}, missing=0, stale=0")

    # 1b. Every <script src> and EXCELJS_SRC must appear as exact full path in script-src
    exceljs_src_m = re.search(r"const\s+EXCELJS_SRC\s*=\s*['\"]([^'\"]+)['\"]", html_text)
    assert exceljs_src_m, "EXCELJS_SRC constant not found in HTML"
    exceljs_src = exceljs_src_m.group(1)

    exceljs_sri_m = re.search(r"const\s+EXCELJS_SRI\s*=\s*['\"]([^'\"]+)['\"]", html_text)
    assert exceljs_sri_m, "EXCELJS_SRI constant not found in HTML"
    exceljs_sri = exceljs_sri_m.group(1)

    external_urls = [s["attrs"]["src"] for s in external_scripts] + [exceljs_src]
    for url in external_urls:
        assert url in script_src, f"External script URL not whitelisted as exact full path in script-src: {url}"
        print(f"  PASS [script-src exact path]: {url}")

    # 1c. No bare https://cdn.jsdelivr.net in script-src
    for tok in script_src:
        if tok.rstrip("/") == "https://cdn.jsdelivr.net" or tok == "cdn.jsdelivr.net":
            raise AssertionError(f"Bare jsDelivr origin still present in script-src: {tok}")
    print("  PASS [no bare jsDelivr]: script-src has no bare https://cdn.jsdelivr.net")

    # 1d. No bare https: in img-src
    for tok in img_src:
        if tok.lower() in ("https:", "http:", "*"):
            raise AssertionError(f"Overly broad scheme/wildcard in img-src: {tok}")
    print(f"  PASS [img-src tightened]: img-src = {' '.join(img_src)}")

    return {
        "external_scripts": external_scripts,
        "exceljs_src": exceljs_src,
        "exceljs_sri": exceljs_sri,
    }


def run_npm_sri_audit(static_info: dict, cache_dir: Path | None) -> dict:
    print("\n=== [2] Independent SRI Verification from npm Registry ===")
    # Locate Supabase <script> tag
    sb_tags = [s for s in static_info["external_scripts"] if "@supabase/supabase-js" in s["attrs"].get("src", "")]
    assert len(sb_tags) == 1, f"Expected 1 Supabase script tag, found {len(sb_tags)}"
    sb_src = sb_tags[0]["attrs"]["src"]
    sb_sri = sb_tags[0]["attrs"].get("integrity", "")
    assert sb_src == NPM_PACKAGES["supabase"]["cdn_url"], (
        f"Supabase script src mismatch: got {sb_src}, expected {NPM_PACKAGES['supabase']['cdn_url']}"
    )
    assert not sb_src.endswith(".min.js"), f"Supabase script must use supabase.js, not minified: {sb_src}"
    assert sb_sri, "Supabase script missing integrity attribute"

    assert static_info["exceljs_src"] == NPM_PACKAGES["exceljs"]["cdn_url"], (
        f"EXCELJS_SRC mismatch: got {static_info['exceljs_src']}"
    )

    npm_js_bytes = {}
    expected_sri = {
        "supabase": sb_sri,
        "exceljs": static_info["exceljs_sri"],
    }

    for key, pkg in NPM_PACKAGES.items():
        tgz = download_npm_tarball(pkg["npm_url"], cache_dir, pkg["cache_name"])
        js_bytes = extract_tar_member(tgz, pkg["tar_member"])
        computed_sri = sha384_sri(js_bytes)
        assert computed_sri == expected_sri[key], (
            f"SRI mismatch for {key}: HTML={expected_sri[key]} vs npm={computed_sri}"
        )
        npm_js_bytes[pkg["cdn_url"]] = js_bytes
        print(f"  PASS [SRI/{key}]: {len(js_bytes)} bytes, npm={computed_sri} == HTML")

    return npm_js_bytes


def run_browser_positive_test(engine_name: str, html_bytes: bytes, html_dir: Path, npm_js_bytes: dict):
    with sync_playwright() as p:
        browser = getattr(p, engine_name).launch(headless=True)
        context = browser.new_context(viewport={"width": 390, "height": 844})
        page = context.new_page()

        page_errors = []
        page.on("pageerror", lambda err: page_errors.append(str(err)))

        page.add_init_script(
            """
            window.__cspViolations = [];
            document.addEventListener('securitypolicyviolation', (e) => {
              window.__cspViolations.push({
                violatedDirective: e.violatedDirective || '',
                effectiveDirective: e.effectiveDirective || '',
                blockedURI: e.blockedURI || '',
                sourceFile: e.sourceFile || '',
                lineNumber: e.lineNumber || 0
              });
            });
            """
        )

        def handle_route(route):
            url = route.request.url
            if url == "https://admin.local/index.html":
                route.fulfill(status=200, content_type="text/html; charset=utf-8", body=html_bytes)
            elif url in npm_js_bytes:
                route.fulfill(
                    status=200,
                    content_type="application/javascript; charset=utf-8",
                    headers={"Access-Control-Allow-Origin": "*"},
                    body=npm_js_bytes[url],
                )
            elif "supabase.co" in url:
                route.abort("blockedbyclient")
            elif url.startswith("https://admin.local/"):
                rel = url[len("https://admin.local/") :].split("?")[0]
                local_asset = html_dir / rel
                if local_asset.is_file():
                    ctype = "image/webp" if rel.endswith(".webp") else "image/png"
                    route.fulfill(status=200, content_type=ctype, body=local_asset.read_bytes())
                else:
                    route.fulfill(status=200, content_type="image/png", body=TRANSPARENT_PNG)
            else:
                route.abort("blockedbyclient")

        page.route("**/*", handle_route)
        page.goto("https://admin.local/index.html", wait_until="load", timeout=30000)
        page.wait_for_timeout(400)

        has_supabase = page.evaluate(
            "() => typeof window.supabase !== 'undefined' && typeof window.supabase.createClient === 'function'"
        )
        assert has_supabase, f"[{engine_name}] window.supabase did not load"

        has_exceljs = page.evaluate(
            "async () => { await loadExcelJS(); return typeof window.ExcelJS !== 'undefined' && typeof window.ExcelJS.Workbook === 'function'; }"
        )
        assert has_exceljs, f"[{engine_name}] loadExcelJS() failed to load window.ExcelJS"

        page.wait_for_timeout(200)
        csp_violations = page.evaluate("() => window.__cspViolations")

        assert len(csp_violations) == 0, f"[{engine_name}] Unexpected CSP violations: {csp_violations}"
        assert len(page_errors) == 0, f"[{engine_name}] Unexpected pageerror(s): {page_errors}"

        print(
            f"  PASS [Browser/{engine_name} 390x844]: securitypolicyviolation=0, pageerror=0, "
            f"window.supabase=OK, loadExcelJS()->window.ExcelJS=OK"
        )
        context.close()
        browser.close()


def run_browser_negative_lodash_test(engine_name: str, html_text: str, html_dir: Path, npm_js_bytes: dict):
    inject_tag = f'<script src="{LODASH_URL}"></script>'
    target_marker = "supabase.js"
    idx = html_text.find(target_marker)
    assert idx != -1, "Could not locate supabase.js script tag for negative test injection"
    end_script = html_text.find("</script>", idx)
    assert end_script != -1, "Could not locate </script> after supabase.js"
    mutated_html = html_text[: end_script + len("</script>")] + "\n" + inject_tag + html_text[end_script + len("</script>") :]

    with tempfile.NamedTemporaryFile("w", suffix=".html", encoding="utf-8", delete=False) as tf:
        tf.write(mutated_html)
        temp_html_path = Path(tf.name)

    try:
        mutated_bytes = temp_html_path.read_bytes()
        with sync_playwright() as p:
            browser = getattr(p, engine_name).launch(headless=True)
            context = browser.new_context(viewport={"width": 390, "height": 844})
            page = context.new_page()

            page.add_init_script(
                """
                window.__cspViolations = [];
                document.addEventListener('securitypolicyviolation', (e) => {
                  window.__cspViolations.push({
                    violatedDirective: e.violatedDirective || '',
                    effectiveDirective: e.effectiveDirective || '',
                    blockedURI: e.blockedURI || '',
                    sourceFile: e.sourceFile || '',
                    lineNumber: e.lineNumber || 0
                  });
                });
                """
            )

            def handle_route(route):
                url = route.request.url
                if url == "https://admin.local/index.html":
                    route.fulfill(status=200, content_type="text/html; charset=utf-8", body=mutated_bytes)
                elif url in npm_js_bytes:
                    route.fulfill(
                        status=200,
                        content_type="application/javascript; charset=utf-8",
                        headers={"Access-Control-Allow-Origin": "*"},
                        body=npm_js_bytes[url],
                    )
                elif url == LODASH_URL:
                    route.fulfill(
                        status=200,
                        content_type="application/javascript; charset=utf-8",
                        headers={"Access-Control-Allow-Origin": "*"},
                        body=b"window.__lodash_injected = true;",
                    )
                elif "supabase.co" in url:
                    route.abort("blockedbyclient")
                elif url.startswith("https://admin.local/"):
                    route.fulfill(status=200, content_type="image/png", body=TRANSPARENT_PNG)
                else:
                    route.abort("blockedbyclient")

            page.route("**/*", handle_route)
            page.goto("https://admin.local/index.html", wait_until="load", timeout=30000)
            page.wait_for_timeout(400)

            violations = page.evaluate("() => window.__cspViolations")
            lodash_executed = page.evaluate("() => Boolean(window.__lodash_injected)")

            assert not lodash_executed, f"[{engine_name}] Negative test FAILED: injected lodash script executed!"
            assert len(violations) >= 1, f"[{engine_name}] Negative test FAILED: no securitypolicyviolation fired!"

            matched = [
                v
                for v in violations
                if ("script-src" in v["violatedDirective"] or "script-src" in v["effectiveDirective"])
                and ("lodash" in v["blockedURI"])
            ]
            assert matched, (
                f"[{engine_name}] Negative test FAILED: securitypolicyviolation did not match lodash/script-src: {violations}"
            )

            v0 = matched[0]
            print(
                f"  PASS [Negative/{engine_name} 390x844]: blocked unapproved jsDelivr script -> "
                f"violatedDirective='{v0['violatedDirective']}', effectiveDirective='{v0['effectiveDirective']}', "
                f"blockedURI='{v0['blockedURI']}'"
            )
            context.close()
            browser.close()
    finally:
        if temp_html_path.exists():
            temp_html_path.unlink()


def main():
    ap = argparse.ArgumentParser(description="A-05 Hospital-Admin CSP & SRI Verification Suite")
    ap.add_argument("--html", default="Hospital-Admin/index.html", help="Path to Hospital-Admin/index.html")
    ap.add_argument("--repo-dir", default="", help="Optional Hospital-Admin git repo directory for commit logging")
    ap.add_argument("--npm-cache", default="", help="Optional directory to cache npm tarballs")
    ap.add_argument("--engines", nargs="+", default=["chromium", "webkit"], choices=["chromium", "webkit"])
    args = ap.parse_args()

    html_path = Path(args.html).resolve()
    assert html_path.is_file(), f"HTML file not found: {html_path}"
    repo_dir = Path(args.repo_dir).resolve() if args.repo_dir else html_path.parent
    cache_dir = Path(args.npm_cache).resolve() if args.npm_cache else None

    print("=== Hospital-Admin/index.html Fingerprint ===")
    print(f"  file   : {html_path.name}")
    print(f"  sha256 : {sha256_file(html_path)}")
    print(f"  commit : {get_git_commit(repo_dir)}")

    html_bytes = html_path.read_bytes()
    html_text = html_bytes.decode("utf-8")

    # 1. Static CSP & syntax audit
    static_info = run_static_csp_audit(html_text)

    # 2. Independent SRI check from npm registry
    npm_js_bytes = run_npm_sri_audit(static_info, cache_dir)

    # 3. Real browser positive test (Chromium + WebKit 390x844)
    print("\n=== [3] Real Browser Verification (390x844) ===")
    for eng in args.engines:
        run_browser_positive_test(eng, html_bytes, html_path.parent, npm_js_bytes)

    # 4. Negative bug-catching test (Chromium + WebKit 390x844)
    print("\n=== [4] Negative Bug-Catching Test (Unapproved jsDelivr Script) ===")
    for eng in args.engines:
        run_browser_negative_lodash_test(eng, html_text, html_path.parent, npm_js_bytes)

    print("\nALL A-05 CHECKS PASSED (0 failures, 0 skipped)")


if __name__ == "__main__":
    main()
