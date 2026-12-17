#!/usr/bin/env bash
# AF-04 (.891) · Reviewer fixture · ติดตั้งฐานใหม่ครบชุดตามลำดับใน README.md (ครั้งละไฟล์ · ไม่รันซ้ำ) แล้วเทียบ inventory กับ snapshot ระบบจริง
# ใช้: bash tests/test_af04_full_install.sh <postgres_url_ของ_db_ใดก็ได้ในคลัสเตอร์> [--omit <ไฟล์>]
# ต้องรันหลัง tests/supabase_stub_for_pg16.sql เคยรันในคลัสเตอร์นี้แล้ว (สร้าง role anon/authenticated/service_role)
# ผ่าน = "ALL AF-04 INVENTORY CATEGORIES MATCH"
set -euo pipefail
BASE_URL="$1"; OMIT="${3:-}"
[ "${2:-}" = "--omit" ] || OMIT=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SQL_DIR="${SQL_DIR:-$(cd "${SCRIPT_DIR}/.." && pwd)}"
REF_DIR="${REF_DIR:-$(cd "${SCRIPT_DIR}/../Reference" && pwd)}"
FULL_URL="${BASE_URL%/*}/test_full"
psql "${BASE_URL}" -q -v ON_ERROR_STOP=1 -c "drop database if exists test_full" -c "create database test_full"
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
)
for f in "${ORDER[@]}"; do
  [ -f "$f" ] || { echo "FAIL: required file not found: $f" >&2; exit 1; }
  if [ -n "${OMIT}" ] && [ "$(basename "$f")" = "${OMIT}" ]; then echo "--- omit (negative test): $(basename "$f")"; continue; fi
  echo "--- install: $(basename "$f")"
  psql "${FULL_URL}" -q -v ON_ERROR_STOP=1 -f "$f" > /dev/null
done
INV="$(mktemp)"
psql "${FULL_URL}" -At -v ON_ERROR_STOP=1 -f "${SCRIPT_DIR}/inventory_public.sql" > "${INV}"
python3 "${SCRIPT_DIR}/compare_inventory.py" "${INV}" "${REF_DIR}/live_inventory_891.json"
