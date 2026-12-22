#!/usr/bin/env bash
# .915 · Reviewer fixture · ติดตั้งฐานใหม่ครบ README ข้อ 1–16 ครั้งละไฟล์ · ไฟล์ KPI รัน 2 รอบ (idempotent)
# แล้วเทียบ inventory 9 หมวดกับ Reference/live_inventory_915.json และรัน tests/test_kpi_p2.sql
# ใช้: bash tests/test_kpi_p2_install.sh <postgres_url_ของ_db_ใดก็ได้ในคลัสเตอร์> [--omit-p2]
# ผ่าน = "ALL KPI-P2 INSTALL CASES PASSED" · --omit-p2 (negative) ต้องล้ม
set -euo pipefail
BASE_URL="$1"; OMIT_P2="${2:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SQL_DIR="${SQL_DIR:-$(cd "${SCRIPT_DIR}/.." && pwd)}"
REF_DIR="${REF_DIR:-$(cd "${SCRIPT_DIR}/../Reference" && pwd)}"
URL="${BASE_URL%/*}/test_kp2"
psql "${BASE_URL}" -q -v ON_ERROR_STOP=1 -c "drop database if exists test_kp2" -c "create database test_kp2"
ORDER=(
  "${SCRIPT_DIR}/supabase_stub_db_for_pg16.sql"
  "${SCRIPT_DIR}/vault_stub_for_pg16.sql"
  "${SQL_DIR}/setup.sql"
  "${SQL_DIR}/part1_hardening_2569-12.sql"
  "${SQL_DIR}/part1_case_access_2569-12.sql"
  "${SQL_DIR}/part1_pi_xfer_reset_2569-12.sql"
  "${SQL_DIR}/part1_kpi_editor_emails_2569-12.sql"
  "${SQL_DIR}/smnc_op_2569-12.sql"
  "${SQL_DIR}/part1_case_guard_2569-12.sql"
  "${SQL_DIR}/part1_live_sync_2569-12.sql"
  "${SQL_DIR}/part1_acc_login_2569-12.sql"
  "${SQL_DIR}/part1_pw_policy_2569-12.sql"
  "${SQL_DIR}/part1_bk_vault_2569-12.sql"
  "${SQL_DIR}/part1_rl_ip_2569-12.sql"
  "${SQL_DIR}/part1_a11_active_role_2569-12.sql"
  "${SQL_DIR}/part1_kpi_p1_908_2569-12.sql"
  "${SQL_DIR}/part1_kpi_p1_908_2569-12.sql"
  "${SQL_DIR}/part1_kpi_p1_fix_2569-12.sql"
  "${SQL_DIR}/part1_kpi_p1_fix_2569-12.sql"
  "${SQL_DIR}/part1_kpi_p2_2569-12.sql"
  "${SQL_DIR}/part1_kpi_p2_2569-12.sql"
)
for f in "${ORDER[@]}"; do
  [ -f "$f" ] || { echo "FAIL: required file not found: $f" >&2; exit 1; }
  if [ "${OMIT_P2}" = "--omit-p2" ] && [ "$(basename "$f")" = "part1_kpi_p2_2569-12.sql" ]; then echo "--- omit (negative test): $(basename "$f")"; continue; fi
  echo "--- install: $(basename "$f")"
  psql "${URL}" -q -v ON_ERROR_STOP=1 -f "$f" > /dev/null 2>&1 || { echo "FAIL: install $(basename "$f")"; psql "${URL}" -q -v ON_ERROR_STOP=1 -f "$f" 2>&1 | tail -5; exit 1; }
done
OUT=$(psql -v ON_ERROR_STOP=1 "${URL}" -f "${SCRIPT_DIR}/test_kpi_p2.sql" 2>&1) || { echo "$OUT" | grep -E "ERROR|NOTICE" | tail -14; echo "FAIL: test_kpi_p2.sql"; exit 1; }
echo "$OUT" | grep -E "NOTICE" | sed 's/^psql:[^ ]* //'
echo "$OUT" | grep -q "ALL KPI-P2 CASES PASSED" || { echo "FAIL: test_kpi_p2.sql (missing PASS line)"; exit 1; }
INV="$(mktemp)"
psql "${URL}" -At -v ON_ERROR_STOP=1 -f "${SCRIPT_DIR}/inventory_public.sql" > "${INV}"
python3 "${SCRIPT_DIR}/compare_inventory.py" "${INV}" "${REF_DIR}/live_inventory_915.json"
rm -f "${INV}"
echo "ALL KPI-P2 INSTALL CASES PASSED"
