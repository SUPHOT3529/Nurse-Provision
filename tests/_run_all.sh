#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════
# Master test runner for Round .885 / F-7 CI / A-12 Bridge (zero-SKIP strict mode)
# Usage:
#   DATABASE_URL="postgres://postgres@localhost/test_885" bash tests/_run_all.sh
# Optional env overrides:
#   SQL_DIR (default: ../Nurse-Provision)
#   REF_TEST_DIR (default: directory of this script)
#   HOSPITAL_HTML (default: ../Hospital/index.html)
#   GDRIVE_BRIDGE_GS (default: ../AppsScript/gdrive_bridge.gs)
#   SCREENSHOT_DIR (default: ../Evidence/screenshots)
# ═══════════════════════════════════════════════════════════════════════════
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SQL_DIR="${SQL_DIR:-${ROOT_DIR}/Nurse-Provision}"
REF_TEST_DIR="${REF_TEST_DIR:-${SCRIPT_DIR}}"
export HOSPITAL_HTML="${HOSPITAL_HTML:-${ROOT_DIR}/Hospital/index.html}"
export GDRIVE_BRIDGE_GS="${GDRIVE_BRIDGE_GS:-${ROOT_DIR}/AppsScript/gdrive_bridge.gs}"

require_file() {
  if [ ! -f "$1" ]; then
    echo "FAIL: required file not found: $1" >&2
    exit 1
  fi
}

require_file "${HOSPITAL_HTML}"
require_file "${GDRIVE_BRIDGE_GS}"

echo "=== [1/4] CSP Check & Inline JS Syntax (node --check) ==="
python3 - "${HOSPITAL_HTML}" << 'PYEOF'
import sys, re, hashlib, base64, subprocess, tempfile, os
html = open(sys.argv[1], encoding="utf-8").read()
csp = re.search(r'<meta\s+http-equiv="Content-Security-Policy"\s+content="([^"]+)"', html).group(1)
csp_hashes = re.findall(r"'sha256-([^']+)'", csp)
scripts = list(re.finditer(r'<script(?![^>]*\bsrc=)[^>]*>(.*?)</script>', html, re.S | re.I))
actual = []
for idx, m in enumerate(scripts, 1):
    body = m.group(1)
    h = base64.b64encode(hashlib.sha256(body.encode("utf-8")).digest()).decode("ascii")
    actual.append(h)
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as tf:
        tf.write(body)
        tpath = tf.name
    res = subprocess.run(["node", "--check", tpath], capture_output=True, text=True)
    os.unlink(tpath)
    if res.returncode != 0:
        sys.exit(f"FAIL node --check script #{idx}: {res.stderr}")
missing = [h for h in actual if h not in csp_hashes]
stale = [h for h in csp_hashes if h not in actual]
has_attr_none = "script-src-attr 'none'" in csp
print(f"CSP check: inline_scripts={len(actual)} missing={len(missing)} stale={len(stale)} script-src-attr-none={has_attr_none}")
print(f"node --check: ALL {len(actual)} inline scripts PASS (error 0)")
if missing:
    sys.exit(f"FAIL missing CSP hashes: {missing}")
PYEOF

# Check syntax of gdrive_bridge.gs (copy to temp .js for node --check compatibility)
TMP_GS_JS="$(mktemp --suffix=.js)"
cp "${GDRIVE_BRIDGE_GS}" "${TMP_GS_JS}"
node --check "${TMP_GS_JS}"
rm -f "${TMP_GS_JS}"
echo "node --check: gdrive_bridge.gs PASS"

REQUIRED_JS_TESTS=(
  "${SCRIPT_DIR}/test_885_f6.js"
  "${SCRIPT_DIR}/test_884_force_pw.js"
  "${SCRIPT_DIR}/test_reset_pw_884.js"
  "${SCRIPT_DIR}/test_883_danger.js"
  "${REF_TEST_DIR}/test_882_pwgen.js"
  "${REF_TEST_DIR}/test_bridge_p1.js"
  "${REF_TEST_DIR}/test_bridge_a12.js"
  "${REF_TEST_DIR}/test_kpi_export_strict.js"
)

for jsf in "${REQUIRED_JS_TESTS[@]}"; do
  require_file "$jsf"
  node --check "$jsf"
done
echo "node --check: ALL ${#REQUIRED_JS_TESTS[@]} required test .js files PASS"

echo ""
echo "=== [2/4] Node.js Tests (885 F-6 · 884 Force-PW · 884/885 Edge v4.5 · 883 Danger · 882 PWGen · Bridge P1-02 · Bridge A-12 · Strict Export P1-08) ==="
for jsf in "${REQUIRED_JS_TESTS[@]}"; do
  node "$jsf"
done

echo ""
echo "=== [3/4] Playwright Real-Browser z-index & XSS Check (Chromium + WebKit 390x844) ==="
require_file "${SCRIPT_DIR}/test_885_zindex_playwright.py"
python3 "${SCRIPT_DIR}/test_885_zindex_playwright.py"

echo ""
echo "=== [4/4] PostgreSQL 16 Fresh DB Build & SQL Test Suites ==="
if ! command -v psql >/dev/null 2>&1; then
  echo "FAIL: psql not found in PATH — PostgreSQL 16 client is required (zero-SKIP policy)" >&2
  exit 1
fi

if [ -z "${DATABASE_URL:-}" ]; then
  echo "FAIL: DATABASE_URL is not set (e.g. export DATABASE_URL=postgres://postgres@localhost/test_885)" >&2
  exit 1
fi

run_sql() {
  require_file "$1"
  echo "--- psql: $1 ---"
  psql "${DATABASE_URL}" -v ON_ERROR_STOP=1 -f "$1"
}

# Exact baseline + .882 + .884 sequence (no new SQL in .885 / F-7 / A-12)
run_sql "${REF_TEST_DIR}/supabase_stub_for_pg16.sql"
run_sql "${SQL_DIR}/setup.sql"
run_sql "${SQL_DIR}/part1_hardening_2569-12.sql"
run_sql "${SQL_DIR}/part1_case_access_2569-12.sql"
run_sql "${SQL_DIR}/part1_pi_xfer_reset_2569-12.sql"
run_sql "${SQL_DIR}/part1_kpi_editor_emails_2569-12.sql"
run_sql "${SQL_DIR}/smnc_op_2569-12.sql"
run_sql "${SQL_DIR}/part1_case_guard_2569-12.sql"
run_sql "${SQL_DIR}/part1_live_sync_2569-12.sql"
run_sql "${SQL_DIR}/part1_live_sync_2569-12.sql"
run_sql "${SQL_DIR}/part1_acc_login_2569-12.sql"
run_sql "${SQL_DIR}/part1_acc_login_2569-12.sql"
run_sql "${SQL_DIR}/part1_pw_policy_2569-12.sql"
run_sql "${SQL_DIR}/part1_pw_policy_2569-12.sql"

# All required SQL test suites (F7-1: missing file -> FAIL, never skipped)
run_sql "${REF_TEST_DIR}/test_884_pw_policy.sql"
run_sql "${REF_TEST_DIR}/test_882_acc_login.sql"
run_sql "${REF_TEST_DIR}/test_881_account_guard.sql"
run_sql "${REF_TEST_DIR}/test_smnc_op.sql"
run_sql "${REF_TEST_DIR}/test_880.sql"
run_sql "${REF_TEST_DIR}/test_task4_and_3.1.sql"
run_sql "${REF_TEST_DIR}/test_task5.sql"

require_file "${REF_TEST_DIR}/independent_reviewer_test_880.sql"
echo "--- psql: ${REF_TEST_DIR}/independent_reviewer_test_880.sql ---"
OUT=$(psql -v ON_ERROR_STOP=1 "${DATABASE_URL}" -f "${REF_TEST_DIR}/independent_reviewer_test_880.sql" 2>&1 || true)
echo "$OUT"
echo "$OUT" | grep -q "ALL CLAUDE 880 CASES PASSED" || { echo "FAIL: independent_reviewer_test_880.sql" >&2; exit 1; }

echo ""
echo "=== [5/5] R-09 Bridge Reconcile + R-10 Vault Mobile ==="
require_file "${REF_TEST_DIR}/test_bridge_r09.js"
node --check "${REF_TEST_DIR}/test_bridge_r09.js"
node "${REF_TEST_DIR}/test_bridge_r09.js"
require_file "${REF_TEST_DIR}/test_886_vault_mobile.py"
python3 "${REF_TEST_DIR}/test_886_vault_mobile.py" --html "${HOSPITAL_HTML}" --engines chromium,webkit

echo ""
echo "=== [6/6] A-06 Backup Password -> Supabase Vault ==="
run_sql "${REF_TEST_DIR}/vault_stub_for_pg16.sql"
run_sql "${REF_TEST_DIR}/test_a06_seed_legacy.sql"
run_sql "${SQL_DIR}/part1_bk_vault_2569-12.sql"
run_sql "${SQL_DIR}/part1_bk_vault_2569-12.sql"
require_file "${REF_TEST_DIR}/test_a06_bk_vault.sql"
echo "--- psql: ${REF_TEST_DIR}/test_a06_bk_vault.sql ---"
OUT=$(psql -v ON_ERROR_STOP=1 "${DATABASE_URL}" -f "${REF_TEST_DIR}/test_a06_bk_vault.sql" 2>&1) || { echo "$OUT"; echo "FAIL: test_a06_bk_vault.sql" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL A-06 CASES PASSED" || { echo "FAIL: test_a06_bk_vault.sql (missing PASS line)" >&2; exit 1; }
require_file "${REF_TEST_DIR}/test_protected_blocks.sh"
bash -n "${REF_TEST_DIR}/test_protected_blocks.sh"

echo ""
echo "=== [7/7] A-08 Rate-limit real client IP (cf-connecting-ip) + anon global cap ==="
run_sql "${SQL_DIR}/part1_rl_ip_2569-12.sql"
run_sql "${SQL_DIR}/part1_rl_ip_2569-12.sql"
require_file "${REF_TEST_DIR}/test_a08_rl_ip.sql"
echo "--- psql: ${REF_TEST_DIR}/test_a08_rl_ip.sql ---"
OUT=$(psql -v ON_ERROR_STOP=1 "${DATABASE_URL}" -f "${REF_TEST_DIR}/test_a08_rl_ip.sql" 2>&1) || { echo "$OUT"; echo "FAIL: test_a08_rl_ip.sql" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL A-08 CASES PASSED" || { echo "FAIL: test_a08_rl_ip.sql (missing PASS line)" >&2; exit 1; }

echo ""
echo "=== [8/8] A-11 active/role rule + R-06 FORCE username_directory + R-05 RPC matrix (fresh DB test_a11) ==="
A11_DB_URL="${DATABASE_URL%/*}/test_a11"
psql "${DATABASE_URL}" -v ON_ERROR_STOP=1 -c "drop database if exists test_a11" -c "create database test_a11"
run_a11() {
  require_file "$1"
  echo "--- psql[test_a11]: $1 ---"
  psql "${A11_DB_URL}" -v ON_ERROR_STOP=1 -f "$1"
}
run_a11_pass() {
  require_file "$1"
  echo "--- psql[test_a11]: $1 ---"
  OUT=$(psql -v ON_ERROR_STOP=1 "${A11_DB_URL}" -f "$1" 2>&1) || { echo "$OUT"; echo "FAIL: $1" >&2; exit 1; }
  echo "$OUT"
  echo "$OUT" | grep -q "$2" || { echo "FAIL: $1 (missing $2)" >&2; exit 1; }
}
run_a11 "${REF_TEST_DIR}/supabase_stub_db_for_pg16.sql"
run_a11 "${SQL_DIR}/setup.sql"
run_a11 "${SQL_DIR}/part1_hardening_2569-12.sql"
run_a11 "${SQL_DIR}/part1_case_access_2569-12.sql"
run_a11 "${SQL_DIR}/part1_pi_xfer_reset_2569-12.sql"
run_a11 "${SQL_DIR}/part1_kpi_editor_emails_2569-12.sql"
run_a11 "${SQL_DIR}/smnc_op_2569-12.sql"
run_a11 "${SQL_DIR}/part1_case_guard_2569-12.sql"
run_a11 "${SQL_DIR}/part1_live_sync_2569-12.sql"
run_a11 "${SQL_DIR}/part1_live_sync_2569-12.sql"
run_a11 "${SQL_DIR}/part1_acc_login_2569-12.sql"
run_a11 "${SQL_DIR}/part1_acc_login_2569-12.sql"
run_a11 "${SQL_DIR}/part1_pw_policy_2569-12.sql"
run_a11 "${SQL_DIR}/part1_pw_policy_2569-12.sql"
run_a11 "${SQL_DIR}/part1_a11_active_role_2569-12.sql"
run_a11 "${SQL_DIR}/part1_a11_active_role_2569-12.sql"
# Regression: every earlier SQL suite re-run on the post-A-11 schema
run_a11 "${REF_TEST_DIR}/test_884_pw_policy.sql"
run_a11 "${REF_TEST_DIR}/test_882_acc_login.sql"
run_a11 "${REF_TEST_DIR}/test_881_account_guard.sql"
run_a11 "${REF_TEST_DIR}/test_smnc_op.sql"
run_a11 "${REF_TEST_DIR}/test_880.sql"
run_a11 "${REF_TEST_DIR}/test_task4_and_3.1.sql"
run_a11 "${REF_TEST_DIR}/test_task5.sql"
require_file "${REF_TEST_DIR}/independent_reviewer_test_880.sql"
echo "--- psql[test_a11]: ${REF_TEST_DIR}/independent_reviewer_test_880.sql (ends with rollback-by-design) ---"
OUT=$(psql -v ON_ERROR_STOP=1 "${A11_DB_URL}" -f "${REF_TEST_DIR}/independent_reviewer_test_880.sql" 2>&1 || true)
echo "$OUT"
echo "$OUT" | grep -q "ALL CLAUDE 880 CASES PASSED" || { echo "FAIL: independent_reviewer_test_880.sql [test_a11]" >&2; exit 1; }
run_a11 "${REF_TEST_DIR}/vault_stub_for_pg16.sql"
run_a11 "${REF_TEST_DIR}/test_a06_seed_legacy.sql"
run_a11 "${SQL_DIR}/part1_bk_vault_2569-12.sql"
run_a11 "${SQL_DIR}/part1_bk_vault_2569-12.sql"
run_a11_pass "${REF_TEST_DIR}/test_a06_bk_vault.sql" "ALL A-06 CASES PASSED"
run_a11 "${SQL_DIR}/part1_rl_ip_2569-12.sql"
run_a11 "${SQL_DIR}/part1_rl_ip_2569-12.sql"
run_a11_pass "${REF_TEST_DIR}/test_a08_rl_ip.sql" "ALL A-08 CASES PASSED"
# A-11 / R-06 / R-05 suites
run_a11_pass "${REF_TEST_DIR}/test_a11_r06.sql" "ALL A-11 CASES PASSED"
run_a11_pass "${REF_TEST_DIR}/test_r05_rpc_matrix.sql" "ALL R-05 CASES PASSED"
require_file "${REF_TEST_DIR}/test_a11_edge.js"
node --check "${REF_TEST_DIR}/test_a11_edge.js"
OUT=$(node "${REF_TEST_DIR}/test_a11_edge.js" 2>&1) || { echo "$OUT"; echo "FAIL: test_a11_edge.js" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL A-11 EDGE CASES PASSED" || { echo "FAIL: test_a11_edge.js (missing PASS line)" >&2; exit 1; }

echo ""
echo "=== [9/9] WO-2 XSS static gate + A-10 CSP stale 0 + no superadmin (Hospital/index.html) ==="
require_file "${REF_TEST_DIR}/xss_gate.js"
require_file "${REF_TEST_DIR}/xss_allowlist.json"
node --check "${REF_TEST_DIR}/xss_gate.js"
XSS_DEPS="${ROOT_DIR}/.xss_deps"
npm install --silent --no-save --no-package-lock --no-audit --no-fund --prefix "${XSS_DEPS}" acorn@8.19.2 acorn-walk@8.3.5
OUT=$(NODE_PATH="${XSS_DEPS}/node_modules" node "${REF_TEST_DIR}/xss_gate.js" "${HOSPITAL_HTML}" "${REF_TEST_DIR}/xss_allowlist.json" 2>&1) || { echo "$OUT"; echo "FAIL: xss_gate.js" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "^XSS_GATE OK " || { echo "FAIL: xss_gate.js (missing OK line)" >&2; exit 1; }
python3 - "${HOSPITAL_HTML}" << 'PYEOF'
import sys, re, hashlib, base64
html = open(sys.argv[1], encoding="utf-8").read()
csp = re.search(r'<meta\s+http-equiv="Content-Security-Policy"\s+content="([^"]+)"', html).group(1)
hs = re.findall(r"'sha256-([^']+)'", csp)
act = [base64.b64encode(hashlib.sha256(m.group(1).encode("utf-8")).digest()).decode("ascii") for m in re.finditer(r'<script(?![^>]*\bsrc=)[^>]*>(.*?)</script>', html, re.S | re.I)]
missing = [h for h in act if h not in hs]
stale = [h for h in hs if h not in act]
print(f"A-10 CSP: inline_scripts={len(act)} missing={len(missing)} stale={len(stale)}")
if missing or stale:
    sys.exit(f"FAIL A-10 CSP missing={missing} stale={stale}")
n = html.count("'superadmin'")
print(f"A-11 web: 'superadmin' literals={n}")
if n:
    sys.exit("FAIL A-11 web: 'superadmin' still present")
PYEOF

echo ""
echo "=== [10/10] WO-UI (.889) mobile layout: bars · sub-header · org hero · Request Day log (Chromium + WebKit) ==="
require_file "${REF_TEST_DIR}/test_889_ui_mobile.py"
python3 -m py_compile "${REF_TEST_DIR}/test_889_ui_mobile.py"
OUT=$(python3 "${REF_TEST_DIR}/test_889_ui_mobile.py" --html "${HOSPITAL_HTML}" --engines chromium,webkit 2>&1) || { echo "$OUT"; echo "FAIL: test_889_ui_mobile.py" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL UI-889 CASES PASSED" || { echo "FAIL: test_889_ui_mobile.py (missing PASS line)" >&2; exit 1; }

echo ""
echo "=== [11/11] WO-3 backend: A-09 per-IP rate limit + N-2 audit_log grant (fresh DB test_bo) + N-3 admin login lock (Chromium + WebKit) ==="
BO_SQL="${SQL_DIR}/backoffice_a09_n2_2569-12.sql"
export ADMIN_HTML="${ADMIN_HTML:-${ROOT_DIR}/Hospital-Admin/index.html}"
for f in "${BO_SQL}" "${ADMIN_HTML}" "${REF_TEST_DIR}/supabase_stub_db_for_pg16.sql" "${REF_TEST_DIR}/bo_stub_for_pg16.sql" "${REF_TEST_DIR}/test_bo_a09.sql" "${REF_TEST_DIR}/test_bo_n3_lock.py"; do require_file "$f"; done
BO_DB_URL="${DATABASE_URL%/*}/test_bo"
psql "${DATABASE_URL}" -v ON_ERROR_STOP=1 -c "drop database if exists test_bo" -c "create database test_bo"
for f in "${REF_TEST_DIR}/supabase_stub_db_for_pg16.sql" "${REF_TEST_DIR}/bo_stub_for_pg16.sql" "${BO_SQL}" "${BO_SQL}"; do
  echo "--- psql[test_bo]: $f ---"
  psql "${BO_DB_URL}" -v ON_ERROR_STOP=1 -f "$f"
done
OUT=$(psql -v ON_ERROR_STOP=1 "${BO_DB_URL}" -f "${REF_TEST_DIR}/test_bo_a09.sql" 2>&1) || { echo "$OUT"; echo "FAIL: test_bo_a09.sql" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL BO-09 CASES PASSED" || { echo "FAIL: test_bo_a09.sql (missing PASS line)" >&2; exit 1; }
BO_DEPS="${ROOT_DIR}/.bo_deps"
npm install --silent --no-save --no-package-lock --no-audit --no-fund --prefix "${BO_DEPS}" @supabase/supabase-js@2.120.0
SBJS="${BO_DEPS}/node_modules/@supabase/supabase-js/dist/umd/supabase.js"
require_file "${SBJS}"
python3 -m py_compile "${REF_TEST_DIR}/test_bo_n3_lock.py"
OUT=$(python3 "${REF_TEST_DIR}/test_bo_n3_lock.py" --html "${ADMIN_HTML}" --sbjs "${SBJS}" --engines chromium,webkit 2>&1) || { echo "$OUT"; echo "FAIL: test_bo_n3_lock.py" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL BO-N3 CASES PASSED" || { echo "FAIL: test_bo_n3_lock.py (missing PASS line)" >&2; exit 1; }

echo ""
echo "=== [12/12] N-4 (.890) live account status: nurses tab sync + 30s refresh on accounts/nurses tab (Chromium + WebKit) ==="
require_file "${REF_TEST_DIR}/test_890_n4_live.py"
python3 -m py_compile "${REF_TEST_DIR}/test_890_n4_live.py"
OUT=$(python3 "${REF_TEST_DIR}/test_890_n4_live.py" --html "${HOSPITAL_HTML}" --engines chromium,webkit 2>&1) || { echo "$OUT"; echo "FAIL: test_890_n4_live.py" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL N4-890 CASES PASSED" || { echo "FAIL: test_890_n4_live.py (missing PASS line)" >&2; exit 1; }

echo ""
echo "=== [13/14] AF-01 / AF-02 (.891): live sync must not save to cloud + Egress 60s throttle + Strict print button by role (Chromium + WebKit) ==="
require_file "${REF_TEST_DIR}/test_891_af01_af02.py"
python3 -m py_compile "${REF_TEST_DIR}/test_891_af01_af02.py"
OUT=$(python3 "${REF_TEST_DIR}/test_891_af01_af02.py" --html "${HOSPITAL_HTML}" --engines chromium,webkit 2>&1) || { echo "$OUT"; echo "FAIL: test_891_af01_af02.py" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL AF01-AF02-891 CASES PASSED" || { echo "FAIL: test_891_af01_af02.py (missing PASS line)" >&2; exit 1; }

echo ""
echo "=== [14/14] AF-04 full install in README order (fresh DB test_full) + inventory vs Reference/live_inventory_891.json ==="
require_file "${REF_TEST_DIR}/test_af04_full_install.sh"
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_af04_full_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_af04_full_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL AF-04 INVENTORY CATEGORIES MATCH" || { echo "FAIL: test_af04_full_install.sh (missing PASS line)" >&2; exit 1; }

echo ""
echo "=== [15/15] AF-05 backend: per-IP limit for app_signup_line + app_submit_payment (fresh DB test_bo) ==="
BO_AF05_SQL="${SQL_DIR}/backoffice_af05_2569-12.sql"
for f in "${BO_AF05_SQL}" "${REF_TEST_DIR}/bo_stub_af05_for_pg16.sql" "${REF_TEST_DIR}/../Reference/bo_af05_before_live.sql" "${REF_TEST_DIR}/test_bo_af05.sql"; do require_file "$f"; done
psql "${DATABASE_URL}" -v ON_ERROR_STOP=1 -c "drop database if exists test_bo" -c "create database test_bo"
for f in "${REF_TEST_DIR}/supabase_stub_db_for_pg16.sql" "${REF_TEST_DIR}/bo_stub_for_pg16.sql" "${BO_SQL}" "${REF_TEST_DIR}/bo_stub_af05_for_pg16.sql" "${REF_TEST_DIR}/../Reference/bo_af05_before_live.sql" "${BO_AF05_SQL}" "${BO_AF05_SQL}"; do
  echo "--- psql[test_bo]: $f ---"
  psql -v ON_ERROR_STOP=1 "${BO_DB_URL}" -f "$f" > /dev/null
done
OUT=$(psql -v ON_ERROR_STOP=1 "${BO_DB_URL}" -f "${REF_TEST_DIR}/test_bo_af05.sql" 2>&1) || { echo "$OUT"; echo "FAIL: test_bo_af05.sql" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL BO-AF05 CASES PASSED" || { echo "FAIL: test_bo_af05.sql (missing PASS line)" >&2; exit 1; }

echo ""
echo "=== [16/16] .892 admin reset card: new username + new password required, no random button, rename before reset (Chromium + WebKit) ==="
require_file "${REF_TEST_DIR}/test_892_reset_user.py"
python3 -m py_compile "${REF_TEST_DIR}/test_892_reset_user.py"
OUT=$(python3 "${REF_TEST_DIR}/test_892_reset_user.py" --html "${HOSPITAL_HTML}" --engines chromium,webkit 2>&1) || { echo "$OUT"; echo "FAIL: test_892_reset_user.py" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL RESET-892 CASES PASSED" || { echo "FAIL: test_892_reset_user.py (missing PASS line)" >&2; exit 1; }

echo ""
echo "=== [17/17] .910 KPI-P1 document workflow + .911 festival OT range: SQL fix (fresh DB test_kp1 · README 1-15 · inventory vs Reference/live_inventory_910.json) + client (Chromium + WebKit) + negative ==="
for f in "${REF_TEST_DIR}/test_kpi_p1_install.sh" "${REF_TEST_DIR}/test_kpi_p1_fix.sql" "${REF_TEST_DIR}/test_910_kpi_p1.py" "${REF_TEST_DIR}/../Reference/live_inventory_910.json" "${REF_TEST_DIR}/../Reference/index_908_43c1e75.html"; do require_file "$f"; done
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p1_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_kpi_p1_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P1 INSTALL CASES PASSED" || { echo "FAIL: test_kpi_p1_install.sh (missing PASS line)" >&2; exit 1; }
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p1_install.sh" "${DATABASE_URL}" --omit-fix > /tmp/kp1_neg.log 2>&1; then
  cat /tmp/kp1_neg.log; echo "FAIL: negative KPI-P1 SQL (fix omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_kpi_p1_fix.sql" /tmp/kp1_neg.log || { cat /tmp/kp1_neg.log; echo "FAIL: negative KPI-P1 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P1 SQL test fails without part1_kpi_p1_fix_2569-12.sql"
python3 -m py_compile "${REF_TEST_DIR}/test_910_kpi_p1.py"
OUT=$(python3 "${REF_TEST_DIR}/test_910_kpi_p1.py" --html "${HOSPITAL_HTML}" --engines chromium,webkit 2>&1) || { echo "$OUT"; echo "FAIL: test_910_kpi_p1.py" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P1-910 CASES PASSED" || { echo "FAIL: test_910_kpi_p1.py (missing PASS line)" >&2; exit 1; }
if python3 "${REF_TEST_DIR}/test_910_kpi_p1.py" --html "${REF_TEST_DIR}/../Reference/index_908_43c1e75.html" --engines chromium > /tmp/k910_neg.log 2>&1; then
  cat /tmp/k910_neg.log; echo "FAIL: negative KPI-P1 client (index_908) did not fail" >&2; exit 1
fi
grep -q "K910_FAIL K1" /tmp/k910_neg.log || { cat /tmp/k910_neg.log; echo "FAIL: negative KPI-P1 client failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P1 client test fails on Reference/index_908_43c1e75.html"
require_file "${REF_TEST_DIR}/test_911_fest_range.py"
python3 -m py_compile "${REF_TEST_DIR}/test_911_fest_range.py"
OUT=$(python3 "${REF_TEST_DIR}/test_911_fest_range.py" --html "${HOSPITAL_HTML}" --engines chromium,webkit 2>&1) || { echo "$OUT"; echo "FAIL: test_911_fest_range.py" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL FEST-911 CASES PASSED" || { echo "FAIL: test_911_fest_range.py (missing PASS line)" >&2; exit 1; }
if python3 "${REF_TEST_DIR}/test_911_fest_range.py" --html "${REF_TEST_DIR}/../Reference/index_908_43c1e75.html" --engines chromium > /tmp/f911_neg.log 2>&1; then
  cat /tmp/f911_neg.log; echo "FAIL: negative festival range (index_908) did not fail" >&2; exit 1
fi
grep -q "F911_FAIL F2" /tmp/f911_neg.log || { cat /tmp/f911_neg.log; echo "FAIL: negative festival range failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: festival range test fails on Reference/index_908_43c1e75.html"

echo ""
echo "=== [18/18] .912-.930: festival cut + festival rate + KPI real data + KPI documents on server: SQL (fresh DB test_kp2 · README 1-16 · inventory vs Reference/live_inventory_915.json) + client (Chromium + WebKit) + negative + retired files ==="
for f in "${REF_TEST_DIR}/test_kpi_p2_install.sh" "${REF_TEST_DIR}/test_kpi_p2.sql" "${REF_TEST_DIR}/../Reference/live_inventory_915.json"; do require_file "$f"; done
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p2_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_kpi_p2_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P2 INSTALL CASES PASSED" || { echo "FAIL: test_kpi_p2_install.sh (missing PASS line)" >&2; exit 1; }
for f in Kpi_Phase1_Workflow_2569_12.sql Kpi_Owner_Self_Email_2569_12.sql Test_Kpi_Phase1_Workflow.sql; do
  require_file "${SQL_DIR}/$f"
  if psql -v ON_ERROR_STOP=1 "${DATABASE_URL%/*}/test_kp2" -f "${SQL_DIR}/$f" > /tmp/kp2_old.log 2>&1; then echo "FAIL: retired file $f can still run" >&2; exit 1; fi
  grep -q "KPI_FILE_RETIRED: $f" /tmp/kp2_old.log || { cat /tmp/kp2_old.log; echo "FAIL: retired file $f failed for another reason" >&2; exit 1; }
  echo "RETIRED OK: $f"
done
for f in "${REF_TEST_DIR}/test_kpi_p3_install.sh" "${REF_TEST_DIR}/test_kpi_p3.sql"; do require_file "$f"; done   # .923
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p3_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_kpi_p3_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P3 INSTALL CASES PASSED" || { echo "FAIL: test_kpi_p3_install.sh (missing PASS line)" >&2; exit 1; }
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p3_install.sh" "${DATABASE_URL}" --omit-p3 > /tmp/kp3_neg.log 2>&1; then
  cat /tmp/kp3_neg.log; echo "FAIL: negative KPI-P3 SQL (p3 omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_kpi_p3.sql" /tmp/kp3_neg.log || { cat /tmp/kp3_neg.log; echo "FAIL: negative KPI-P3 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P3 SQL test fails without part1_kpi_p3_2569-12.sql"
SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p3_install.sh" "${DATABASE_URL}" > /tmp/kp3_again.log 2>&1 || { cat /tmp/kp3_again.log; echo "FAIL: test_kpi_p3_install.sh (second run)" >&2; exit 1; }   # .925: test_kp3 is the base of p4
for f in "${REF_TEST_DIR}/test_kpi_p4_install.sh" "${REF_TEST_DIR}/test_kpi_p4.sql" "${REF_TEST_DIR}/../Reference/rollback_part1_kpi_p4.sql"; do require_file "$f"; done   # .925
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p4_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_kpi_p4_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P4 INSTALL CASES PASSED" || { echo "FAIL: test_kpi_p4_install.sh (missing PASS line)" >&2; exit 1; }
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p4_install.sh" "${DATABASE_URL}" --omit-p4 > /tmp/kp4_neg.log 2>&1; then
  cat /tmp/kp4_neg.log; echo "FAIL: negative KPI-P4 SQL (p4 omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_kpi_p4.sql" /tmp/kp4_neg.log || { cat /tmp/kp4_neg.log; echo "FAIL: negative KPI-P4 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P4 SQL test fails without part1_kpi_p4_2569-12.sql"
SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p4_install.sh" "${DATABASE_URL}" > /tmp/kp4_again.log 2>&1 || { cat /tmp/kp4_again.log; echo "FAIL: test_kpi_p4_install.sh (second run)" >&2; exit 1; }   # .928: test_kp4 is the base of p5
for f in "${REF_TEST_DIR}/test_kpi_p5_install.sh" "${REF_TEST_DIR}/test_kpi_p5.sql" "${REF_TEST_DIR}/../Reference/rollback_part1_kpi_p5.sql"; do require_file "$f"; done   # .928
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p5_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_kpi_p5_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P5 INSTALL CASES PASSED" || { echo "FAIL: test_kpi_p5_install.sh (missing PASS line)" >&2; exit 1; }
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p5_install.sh" "${DATABASE_URL}" --omit-p5 > /tmp/kp5_neg.log 2>&1; then
  cat /tmp/kp5_neg.log; echo "FAIL: negative KPI-P5 SQL (p5 omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_kpi_p5.sql" /tmp/kp5_neg.log || { cat /tmp/kp5_neg.log; echo "FAIL: negative KPI-P5 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P5 SQL test fails without part1_kpi_p5_2569-12.sql"
SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p5_install.sh" "${DATABASE_URL}" > /tmp/kp5_again.log 2>&1 || { cat /tmp/kp5_again.log; echo "FAIL: test_kpi_p5_install.sh (second run)" >&2; exit 1; }   # .931: test_kp5 is the base of p6
for f in "${REF_TEST_DIR}/test_kpi_p6_install.sh" "${REF_TEST_DIR}/test_kpi_p6.sql" "${REF_TEST_DIR}/../Reference/rollback_part1_kpi_p6.sql"; do require_file "$f"; done   # .931
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p6_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_kpi_p6_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P6 INSTALL CASES PASSED" || { echo "FAIL: test_kpi_p6_install.sh (missing PASS line)" >&2; exit 1; }
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p6_install.sh" "${DATABASE_URL}" --omit-p6 > /tmp/kp6_neg.log 2>&1; then
  cat /tmp/kp6_neg.log; echo "FAIL: negative KPI-P6 SQL (p6 omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_kpi_p6.sql" /tmp/kp6_neg.log || { cat /tmp/kp6_neg.log; echo "FAIL: negative KPI-P6 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P6 SQL test fails without part1_kpi_p6_2569-12.sql"
SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p6_install.sh" "${DATABASE_URL}" > /tmp/kp6_again.log 2>&1 || { cat /tmp/kp6_again.log; echo "FAIL: test_kpi_p6_install.sh (second run)" >&2; exit 1; }   # .936: test_kp6 is the base of p7
for f in "${REF_TEST_DIR}/test_kpi_p7_install.sh" "${REF_TEST_DIR}/test_kpi_p7.sql" "${REF_TEST_DIR}/../Reference/rollback_part1_kpi_p7.sql"; do require_file "$f"; done   # .936
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p7_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_kpi_p7_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P7 INSTALL CASES PASSED" || { echo "FAIL: test_kpi_p7_install.sh (missing PASS line)" >&2; exit 1; }
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p7_install.sh" "${DATABASE_URL}" --omit-p7 > /tmp/kp7_neg.log 2>&1; then
  cat /tmp/kp7_neg.log; echo "FAIL: negative KPI-P7 SQL (p7 omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_kpi_p7.sql" /tmp/kp7_neg.log || { cat /tmp/kp7_neg.log; echo "FAIL: negative KPI-P7 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P7 SQL test fails without part1_kpi_p7_2569-12.sql"
SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p7_install.sh" "${DATABASE_URL}" > /tmp/kp7_again.log 2>&1 || { cat /tmp/kp7_again.log; echo "FAIL: test_kpi_p7_install.sh (second run)" >&2; exit 1; }   # .938: test_kp7 is the base of p8
for f in "${REF_TEST_DIR}/test_role_p8_install.sh" "${REF_TEST_DIR}/test_role_p8.sql" "${REF_TEST_DIR}/../Reference/rollback_part1_role_p8.sql"; do require_file "$f"; done   # .938
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_role_p8_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_role_p8_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL ROLE-P8 INSTALL CASES PASSED" || { echo "FAIL: test_role_p8_install.sh (missing PASS line)" >&2; exit 1; }
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_role_p8_install.sh" "${DATABASE_URL}" --omit-p8 > /tmp/kp8_neg.log 2>&1; then
  cat /tmp/kp8_neg.log; echo "FAIL: negative ROLE-P8 SQL (p8 omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_role_p8.sql" /tmp/kp8_neg.log || { cat /tmp/kp8_neg.log; echo "FAIL: negative ROLE-P8 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: ROLE-P8 SQL test fails without part1_role_p8_2569-12.sql"
SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_role_p8_install.sh" "${DATABASE_URL}" > /tmp/kp8_again.log 2>&1 || { cat /tmp/kp8_again.log; echo "FAIL: test_role_p8_install.sh (second run)" >&2; exit 1; }   # .940: test_kp8 is the base of p9
for f in "${REF_TEST_DIR}/test_kpi_p9_install.sh" "${REF_TEST_DIR}/test_kpi_p9.sql" "${REF_TEST_DIR}/../Reference/rollback_part1_kpi_p9.sql"; do require_file "$f"; done   # .940
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p9_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_kpi_p9_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P9 INSTALL CASES PASSED" || { echo "FAIL: test_kpi_p9_install.sh (missing PASS line)" >&2; exit 1; }
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p9_install.sh" "${DATABASE_URL}" --omit-p9 > /tmp/kp9_neg.log 2>&1; then
  cat /tmp/kp9_neg.log; echo "FAIL: negative KPI-P9 SQL (p9 omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_kpi_p9.sql" /tmp/kp9_neg.log || { cat /tmp/kp9_neg.log; echo "FAIL: negative KPI-P9 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P9 SQL test fails without part1_kpi_p9_2569-12.sql"
SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p9_install.sh" "${DATABASE_URL}" > /tmp/kp9_again.log 2>&1 || { cat /tmp/kp9_again.log; echo "FAIL: test_kpi_p9_install.sh (second run)" >&2; exit 1; }   # .944: test_kp9 is the base of p10
for f in "${REF_TEST_DIR}/test_kpi_p10_install.sh" "${REF_TEST_DIR}/test_kpi_p10.sql" "${REF_TEST_DIR}/../Reference/rollback_part1_kpi_p10.sql"; do require_file "$f"; done   # .944
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p10_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_kpi_p10_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P10 INSTALL CASES PASSED" || { echo "FAIL: test_kpi_p10_install.sh (missing PASS line)" >&2; exit 1; }
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p10_install.sh" "${DATABASE_URL}" --omit-p10 > /tmp/kp10_neg.log 2>&1; then
  cat /tmp/kp10_neg.log; echo "FAIL: negative KPI-P10 SQL (p10 omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_kpi_p10.sql" /tmp/kp10_neg.log || { cat /tmp/kp10_neg.log; echo "FAIL: negative KPI-P10 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P10 SQL test fails without part1_kpi_p10_2569-12.sql"
SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p10_install.sh" "${DATABASE_URL}" > /tmp/kp10_again.log 2>&1 || { cat /tmp/kp10_again.log; echo "FAIL: test_kpi_p10_install.sh (second run)" >&2; exit 1; }   # .950: test_kp10 is the base of p11
for f in "${REF_TEST_DIR}/test_kpi_p11_install.sh" "${REF_TEST_DIR}/test_kpi_p11.sql" "${REF_TEST_DIR}/../Reference/rollback_part1_kpi_p11.sql"; do require_file "$f"; done   # .950
OUT=$(SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p11_install.sh" "${DATABASE_URL}" 2>&1) || { echo "$OUT"; echo "FAIL: test_kpi_p11_install.sh" >&2; exit 1; }
echo "$OUT"
echo "$OUT" | grep -q "ALL KPI-P11 INSTALL CASES PASSED" || { echo "FAIL: test_kpi_p11_install.sh (missing PASS line)" >&2; exit 1; }
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p11_install.sh" "${DATABASE_URL}" --omit-p11 > /tmp/kp11_neg.log 2>&1; then
  cat /tmp/kp11_neg.log; echo "FAIL: negative KPI-P11 SQL (p11 omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_kpi_p11.sql" /tmp/kp11_neg.log || { cat /tmp/kp11_neg.log; echo "FAIL: negative KPI-P11 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P11 SQL test fails without part1_kpi_p11_2569-12.sql"
if SQL_DIR="${SQL_DIR}" bash "${REF_TEST_DIR}/test_kpi_p2_install.sh" "${DATABASE_URL}" --omit-p2 > /tmp/kp2_neg.log 2>&1; then
  cat /tmp/kp2_neg.log; echo "FAIL: negative KPI-P2 SQL (p2 omitted) did not fail" >&2; exit 1
fi
grep -q "FAIL: test_kpi_p2.sql" /tmp/kp2_neg.log || { cat /tmp/kp2_neg.log; echo "FAIL: negative KPI-P2 SQL failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: KPI-P2 SQL test fails without part1_kpi_p2_2569-12.sql"
run_client_915() {  # <test file> <PASS line> <expected FAIL on index_908>
  require_file "${REF_TEST_DIR}/$1"
  python3 -m py_compile "${REF_TEST_DIR}/$1"
  OUT=$(python3 "${REF_TEST_DIR}/$1" --html "${HOSPITAL_HTML}" --engines chromium,webkit 2>&1) || { echo "$OUT"; echo "FAIL: $1" >&2; exit 1; }
  echo "$OUT"
  echo "$OUT" | grep -q "$2" || { echo "FAIL: $1 (missing PASS line)" >&2; exit 1; }
  if python3 "${REF_TEST_DIR}/$1" --html "${REF_TEST_DIR}/../Reference/index_908_43c1e75.html" --engines chromium > /tmp/c915_neg.log 2>&1; then
    cat /tmp/c915_neg.log; echo "FAIL: negative $1 (index_908) did not fail" >&2; exit 1
  fi
  grep -q "$3" /tmp/c915_neg.log || { cat /tmp/c915_neg.log; echo "FAIL: negative $1 failed for another reason" >&2; exit 1; }
  echo "NEGATIVE OK: $1 fails on Reference/index_908_43c1e75.html"
}
run_client_915 test_912_fest_cut.py "ALL FEST-912 CASES PASSED" "F912_FAIL"
run_client_915 test_913_fest_rate.py "ALL FEST-913 CASES PASSED" "F913_FAIL"
run_client_915 test_914_kpi_real.py "ALL KPI-914 CASES PASSED" "K914_FAIL"
run_client_915 test_915_kpi_link.py "ALL KPI-915 CASES PASSED" "K915_FAIL"
run_client_915 test_917_kpi_central.py "ALL KPI-917 CASES PASSED" "K917_FAIL"
for f in jszip@3.10.1/dist/jszip.min.js html2canvas@1.4.1/dist/html2canvas.min.js jspdf@4.2.1/dist/jspdf.umd.min.js; do
  [ -s "/tmp/${f##*/}" ] || curl -fsSL --retry 3 "https://cdn.jsdelivr.net/npm/$f" -o "/tmp/${f##*/}" || { echo "FAIL: cannot fetch $f" >&2; exit 1; }
done
run_client_915 test_918_kpi_files.py "ALL KPI-918 CASES PASSED" "K918_FAIL"
run_client_915 test_919_kpi_shared.py "ALL KPI-919 CASES PASSED" "K919_FAIL"
run_client_915 test_920_kpi_smooth.py "ALL KPI-920 CASES PASSED" "K920_FAIL"
run_client_915 test_921_kpi_todo.py "ALL KPI-921 CASES PASSED" "K921_FAIL"
run_client_915 test_922_kpi_sim.py "ALL KPI-922 CASES PASSED" "K922_FAIL"
run_client_915 test_923_kpi_admin.py "ALL KPI-923 CASES PASSED" "K923_FAIL"
run_client_915 test_924_ward_total.py "ALL KPI-924 CASES PASSED" "K924_FAIL"
run_client_915 test_925_kpi_required.py "ALL KPI-925 CASES PASSED" "K925_FAIL"
run_client_915 test_926_kpi_relay.py "ALL KPI-926 CASES PASSED" "K926_FAIL"
run_client_915 test_927_mobile_update.py "ALL UI-927 CASES PASSED" "U927_FAIL"
run_client_915 test_928_admin_roles.py "ALL KPI-928 CASES PASSED" "K928_FAIL"
run_client_915 test_929_switches.py "ALL UI-929 CASES PASSED" "W929_FAIL"
run_client_915 test_930_sheet_dialog.py "ALL DLG-930 CASES PASSED" "D930_FAIL"
run_client_915 test_931_leak.py "ALL LEAK-931 CASES PASSED" "L931_FAIL"
run_client_915 test_932_subtabs.py "ALL UI-932 CASES PASSED" "J932_FAIL"
run_client_915 test_933_files.py "ALL KPI-933 CASES PASSED" "I933_FAIL"
run_client_915 test_934_person.py "ALL KPI-934 CASES PASSED" "S934_FAIL"
run_client_915 test_935_error_banner.py "ALL UI-935 CASES PASSED" "B935_FAIL"
run_client_915 test_936_patients.py "ALL KPI-936 CASES PASSED" "P936_FAIL"
run_client_915 test_938_two_roles_no3d.py "ALL UI-938 CASES PASSED" "T938_FAIL"
run_client_915 test_939_smooth.py "ALL UI-939 CASES PASSED" "S939_FAIL"
run_client_915 test_940_kpi_figures.py "ALL KPI-940 CASES PASSED" "K940_FAIL"
run_client_915 test_941_send_file.py "ALL KPI-941 CASES PASSED" "K941_FAIL"
run_client_915 test_942_keep_input.py "ALL KPI-942 CASES PASSED" "K942_FAIL"
run_client_915 test_944_doc_sync.py "ALL KPI-944 CASES PASSED" "K944_FAIL"
run_client_915 test_946_layout.py "ALL LAYOUT-946 CASES PASSED" "L946_FAIL"
run_client_915 test_946_roles.py "ALL KPI-946 CASES PASSED" "K946_FAIL"
run_client_915 test_948_get_file.py "ALL KPI-948 CASES PASSED" "K948_FAIL"
run_client_915 test_949_rights.py "ALL KPI-949 CASES PASSED" "K949_FAIL"
run_client_915 test_950_admin_view.py "ALL KPI-950 CASES PASSED" "K950_FAIL"
run_client_915 test_951_words.py "ALL KPI-951 CASES PASSED" "K951_FAIL"
run_client_915 test_951_two.py "ALL KPI-951B CASES PASSED" "K951B_FAIL"
run_client_915 test_952_labels.py "ALL KPI-952 CASES PASSED" "K952_FAIL"
run_client_915 test_952_round2.py "ALL KPI-952B CASES PASSED" "K952B_FAIL"
run_client_915 test_953_doc_rights.py "ALL KPI-953 CASES PASSED" "K953_FAIL"
run_client_915 test_956_head_docs.py "ALL KPI-956 CASES PASSED" "K956_FAIL"
run_client_915 test_957_my_cases.py "ALL KPI-957 CASES PASSED" "K957_FAIL"
run_client_915 test_958_doc_colors.py "ALL KPI-958 CASES PASSED" "K958_FAIL"
run_client_915 test_959_overview.py "ALL KPI-959 CASES PASSED" "K959_FAIL"
run_client_915 test_960_auto_files.py "ALL KPI-960 CASES PASSED" "K960_FAIL"
run_client_915 test_961_overview_swap.py "ALL KPI-961S CASES PASSED" "K961S_FAIL"
run_client_915 test_961_head_fest.py "ALL FEST-961 CASES PASSED" "F961_FAIL"
run_client_915 test_962_fit.py "ALL FIT-962 CASES PASSED" "F962_FAIL"
run_client_915 test_963_monthly_dz.py "ALL KPI-963 CASES PASSED" "K963_FAIL"
run_client_915 test_963_every_disease.py "ALL KPI-963 EVERY-DISEASE CASES PASSED" "K963_FAIL"
run_client_915 test_963_small.py "ALL SMALL-963 CASES PASSED" "S963_FAIL"
run_client_915 test_964_head_night.py "ALL NIGHT-964 CASES PASSED" "N964_FAIL"
run_client_915 test_964_file_bar.py "ALL BAR-964 CASES PASSED" "B964_FAIL"
run_client_915 test_965_track.py "ALL TRACK-965 CASES PASSED" "T965_FAIL"
run_client_915 test_966_fixes.py "ALL FIXES-966 CASES PASSED" "T966_FAIL"
run_client_915 test_966_trial.py "ALL TRIAL-966 CASES PASSED" "T966_FAIL"
run_client_915 test_967_head_days.py "ALL HEADDAYS-967 CASES PASSED" "T967_FAIL"
run_client_915 test_968_redraw.py "ALL REDRAW-968 CASES PASSED" "R968_FAIL"
for f in "${REF_TEST_DIR}/test_926_relay.js" "${SQL_DIR}/kpi-drive-relay.ts"; do require_file "$f"; done   # .926
OUT=$(RELAY_TS="${SQL_DIR}/kpi-drive-relay.ts" node "${REF_TEST_DIR}/test_926_relay.js" 2>&1) || { echo "$OUT"; echo "FAIL: test_926_relay.js" >&2; exit 1; }
echo "$OUT"; echo "$OUT" | grep -q "ALL RELAY-926 CASES PASSED" || { echo "FAIL: test_926_relay.js (missing PASS line)" >&2; exit 1; }
for m in 's/if (!own) return/if (false) return/' 's/if ((same/if (false \&\& (same/' 's/me.active !== true/false/'; do   # mutants: owner check · other document · inactive account
  sed "$m" "${SQL_DIR}/kpi-drive-relay.ts" > /tmp/relay_mut.ts; cmp -s /tmp/relay_mut.ts "${SQL_DIR}/kpi-drive-relay.ts" && { echo "FAIL: relay mutant not applied: $m" >&2; exit 1; }
  if RELAY_TS=/tmp/relay_mut.ts node "${REF_TEST_DIR}/test_926_relay.js" > /tmp/r926_neg.log 2>&1; then echo "FAIL: relay mutant passed: $m" >&2; exit 1; fi
  grep -q "Y926_FAIL" /tmp/r926_neg.log || { cat /tmp/r926_neg.log; echo "FAIL: relay mutant failed for another reason" >&2; exit 1; }
done
echo "NEGATIVE OK: relay-926 test catches 3 mutants"
for f in "${REF_TEST_DIR}/test_930_sheet_link.js" "${SQL_DIR}/kpi-sheet-link.ts"; do require_file "$f"; done   # .930
OUT=$(SHEET_TS="${SQL_DIR}/kpi-sheet-link.ts" node --no-warnings "${REF_TEST_DIR}/test_930_sheet_link.js" 2>&1) || { echo "$OUT"; echo "FAIL: test_930_sheet_link.js" >&2; exit 1; }
echo "$OUT"; echo "$OUT" | grep -q "ALL SHEET-930 CASES PASSED" || { echo "FAIL: test_930_sheet_link.js (missing PASS line)" >&2; exit 1; }
for m in 's/if (O.length ? .*) return/if (false) return/' 's/if (c.state === "diff" \&\& /if (false \&\& /' 's/if (c.state === "formula") return/if (false) return/' 's/if (sub.data_changed_after_approve) return/if (false) return/' 's/wardKey(c) === wardKey(ward)/wardKey(c).includes(wardKey(ward))/g'; do   # mutants: owner · overwrite tick · formula · changed after approval · exact ward
  sed "$m" "${SQL_DIR}/kpi-sheet-link.ts" > /tmp/sheet_mut.ts; cmp -s /tmp/sheet_mut.ts "${SQL_DIR}/kpi-sheet-link.ts" && { echo "FAIL: sheet mutant not applied: $m" >&2; exit 1; }
  if SHEET_TS=/tmp/sheet_mut.ts node --no-warnings "${REF_TEST_DIR}/test_930_sheet_link.js" > /tmp/s930_neg.log 2>&1; then echo "FAIL: sheet mutant passed: $m" >&2; exit 1; fi
  grep -q "S930_FAIL" /tmp/s930_neg.log || { cat /tmp/s930_neg.log; echo "FAIL: sheet mutant failed for another reason" >&2; exit 1; }
done
echo "NEGATIVE OK: sheet-930 test catches 5 mutants"
require_file "${REF_TEST_DIR}/test_918_bridge_kpi.js"
OUT=$(node "${REF_TEST_DIR}/test_918_bridge_kpi.js" 2>&1) || { echo "$OUT"; echo "FAIL: test_918_bridge_kpi.js" >&2; exit 1; }
echo "$OUT"; echo "$OUT" | grep -q "ALL BRIDGE-918 CASES PASSED" || { echo "FAIL: test_918_bridge_kpi.js (missing PASS line)" >&2; exit 1; }
if node "${REF_TEST_DIR}/test_918_bridge_kpi.js" "${REF_TEST_DIR}/../Reference/gdrive_bridge_v2.4.gs" > /tmp/b918_neg.log 2>&1; then echo "FAIL: negative bridge-918 did not fail" >&2; exit 1; fi
grep -q "B918_FAIL B3" /tmp/b918_neg.log || { cat /tmp/b918_neg.log; echo "FAIL: negative bridge-918 failed for another reason" >&2; exit 1; }
echo "NEGATIVE OK: bridge-918 test fails on v2.4"

echo ""
echo "ALL ROUND .885 / F-7 / A-12 / R-09 / R-10 / A-06 / A-08 / A-11 / R-06 / R-05 / WO-2 / WO-UI / WO-3 / N-4 / AF-01 / AF-02 / AF-04 / AF-05 / .892 / .910 / .911 / .912 / .913 / .914 / .915 / .917 / .918 / .919 / .920 / .921 / .922 / .923 / .924 / .925 / .926 / .927 / .928 / .929 / .930 / .931 / .932 / .933 / .934 / .935 / .936 SUITES COMPLETED SUCCESSFULLY"
