#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════
# Master test runner for Round .881 (Section 6 build order + all SQL & Node tests)
# Usage:
#   DATABASE_URL="postgres://postgres@localhost/test_881" bash tests/_run_all.sh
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

echo "=== [1/2] Node.js Tests (Edge F1/A-02a/A-03 · Bridge P1-02 · Strict Export P1-08) ==="
node "${SCRIPT_DIR}/test_reset_pw_881.js"
node "${SCRIPT_DIR}/test_bridge_p1.js"
node "${SCRIPT_DIR}/test_kpi_export_strict.js"

echo ""
echo "=== [2/2] PostgreSQL 16 Fresh DB Build (Section 6 order) & SQL Test Suites ==="
if ! command -v psql >/dev/null 2>&1; then
  echo "SKIP: psql not found in PATH — run with DATABASE_URL on PostgreSQL 16 to execute SQL suites."
  exit 0
fi

if [ -z "${DATABASE_URL:-}" ]; then
  echo "ERROR: DATABASE_URL is not set (e.g. export DATABASE_URL=postgres://postgres@localhost/test_881)" >&2
  exit 1
fi

run_sql() {
  echo "--- psql: $1 ---"
  psql "${DATABASE_URL}" -v ON_ERROR_STOP=1 -f "$1"
}

# Exact Section 6 sequence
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

# All SQL test suites
run_sql "${SCRIPT_DIR}/test_881_account_guard.sql"
run_sql "${SCRIPT_DIR}/test_smnc_op.sql"
[ -f "${REF_TEST_DIR}/test_880.sql" ] && run_sql "${REF_TEST_DIR}/test_880.sql"
[ -f "${REF_TEST_DIR}/test_task4_and_3.1.sql" ] && run_sql "${REF_TEST_DIR}/test_task4_and_3.1.sql"
[ -f "${REF_TEST_DIR}/test_task5.sql" ] && run_sql "${REF_TEST_DIR}/test_task5.sql"
[ -f "${REF_TEST_DIR}/independent_reviewer_test_880.sql" ] && run_sql "${REF_TEST_DIR}/independent_reviewer_test_880.sql"

echo ""
echo "ALL ROUND .881 SUITES COMPLETED SUCCESSFULLY"
