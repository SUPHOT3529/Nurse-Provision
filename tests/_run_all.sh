#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════
# Master test runner for Round .884 (F-5 Password Policy + all prior suites)
# Usage:
#   DATABASE_URL="postgres://postgres@localhost/test_884" bash tests/_run_all.sh
# Optional env overrides:
#   SQL_DIR (default: ../Nurse-Provision)
#   REF_TEST_DIR (default: directory of this script)
#   HOSPITAL_HTML (default: ../Hospital/index.html)
#   GDRIVE_BRIDGE_GS (default: ../AppsScript/gdrive_bridge.gs)
# ═══════════════════════════════════════════════════════════════════════════
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SQL_DIR="${SQL_DIR:-${ROOT_DIR}/Nurse-Provision}"
REF_TEST_DIR="${REF_TEST_DIR:-${SCRIPT_DIR}}"
export HOSPITAL_HTML="${HOSPITAL_HTML:-${ROOT_DIR}/Hospital/index.html}"

echo "=== [1/3] CSP Check & Inline JS Syntax (node --check) ==="
if [ -f "${SCRIPT_DIR}/csp_check.py" ]; then
  python3 "${SCRIPT_DIR}/csp_check.py" "${HOSPITAL_HTML}"
else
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
fi

echo ""
echo "=== [2/3] Node.js Tests (884 Force-PW · 884 Edge v4.4 · 883 Danger · 882 PWGen · Bridge P1-02 · Strict Export P1-08) ==="
node "${SCRIPT_DIR}/test_884_force_pw.js"
node "${SCRIPT_DIR}/test_reset_pw_884.js"
[ -f "${REF_TEST_DIR}/test_882_pwgen.js" ] && node "${REF_TEST_DIR}/test_882_pwgen.js"
[ -f "${REF_TEST_DIR}/test_bridge_p1.js" ] && node "${REF_TEST_DIR}/test_bridge_p1.js"
[ -f "${REF_TEST_DIR}/test_kpi_export_strict.js" ] && node "${REF_TEST_DIR}/test_kpi_export_strict.js"

echo ""
echo "=== [3/3] PostgreSQL 16 Fresh DB Build & SQL Test Suites ==="
if ! command -v psql >/dev/null 2>&1; then
  echo "SKIP: psql not found in PATH — run with DATABASE_URL on PostgreSQL 16 to execute SQL suites."
  exit 0
fi

if [ -z "${DATABASE_URL:-}" ]; then
  echo "ERROR: DATABASE_URL is not set (e.g. export DATABASE_URL=postgres://postgres@localhost/test_884)" >&2
  exit 1
fi

run_sql() {
  echo "--- psql: $1 ---"
  psql "${DATABASE_URL}" -v ON_ERROR_STOP=1 -f "$1"
}

# Exact baseline + .882 + .884 sequence
run_sql "${REF_TEST_DIR}/supabase_stub_for_pg16.sql"
run_sql "${SQL_DIR}/setup.sql"
run_sql "${SQL_DIR}/part1_hardening_2569-12.sql"
run_sql "${SQL_DIR}/part1_case_access_2569-12.sql"
run_sql "${SQL_DIR}/part1_pi_xfer_reset_2569-12.sql"
run_sql "${SQL_DIR}/part1_kpi_editor_emails_2569-12.sql"
run_sql "${SQL_DIR}/smnc_op_2569-12.sql"
run_sql "${SQL_DIR}/part1_case_guard_2569-12.sql"
# Idempotency check: run part1_live_sync_2569-12.sql TWICE
run_sql "${SQL_DIR}/part1_live_sync_2569-12.sql"
run_sql "${SQL_DIR}/part1_live_sync_2569-12.sql"
# Idempotency check: run part1_acc_login_2569-12.sql TWICE
run_sql "${SQL_DIR}/part1_acc_login_2569-12.sql"
run_sql "${SQL_DIR}/part1_acc_login_2569-12.sql"
# Idempotency check: run part1_pw_policy_2569-12.sql TWICE
run_sql "${SQL_DIR}/part1_pw_policy_2569-12.sql"
run_sql "${SQL_DIR}/part1_pw_policy_2569-12.sql"

# All SQL test suites (S1-S13 + S14 regression suites)
run_sql "${SCRIPT_DIR}/test_884_pw_policy.sql"
[ -f "${REF_TEST_DIR}/test_882_acc_login.sql" ] && run_sql "${REF_TEST_DIR}/test_882_acc_login.sql"
[ -f "${REF_TEST_DIR}/test_881_account_guard.sql" ] && run_sql "${REF_TEST_DIR}/test_881_account_guard.sql"
[ -f "${REF_TEST_DIR}/test_smnc_op.sql" ] && run_sql "${REF_TEST_DIR}/test_smnc_op.sql"
[ -f "${REF_TEST_DIR}/test_880.sql" ] && run_sql "${REF_TEST_DIR}/test_880.sql"
[ -f "${REF_TEST_DIR}/test_task4_and_3.1.sql" ] && run_sql "${REF_TEST_DIR}/test_task4_and_3.1.sql"
[ -f "${REF_TEST_DIR}/test_task5.sql" ] && run_sql "${REF_TEST_DIR}/test_task5.sql"
[ -f "${REF_TEST_DIR}/independent_reviewer_test_880.sql" ] && run_sql "${REF_TEST_DIR}/independent_reviewer_test_880.sql"

echo ""
echo "ALL ROUND .884 SUITES COMPLETED SUCCESSFULLY"
