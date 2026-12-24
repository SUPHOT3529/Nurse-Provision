#!/usr/bin/env bash
# tests/test_role_p8_install.sh <base_url> [--omit-p8] · .938: clone test_kp7 (README 1-21) → stops when a deputy account exists → part1_role_p8 ×2 → test_role_p8.sql → rollback restores p7 → p8 again · Pass = "ALL ROLE-P8 INSTALL CASES PASSED"
set -euo pipefail
BASE="$1"; OMIT="${2:-}"; DIR="$(cd "$(dirname "$0")" && pwd)"; SQL_DIR="${SQL_DIR:-$DIR/..}"; ROOT="${BASE%/*}"; REF_DIR="${REF_DIR:-$DIR/../Reference}"
F="${SQL_DIR}/part1_role_p8_2569-12.sql"; RB="${REF_DIR}/rollback_part1_role_p8.sql"; for f in "$F" "$RB"; do [ -f "$f" ] || { echo "FAIL: required file not found: $f" >&2; exit 1; }; done
psql "${ROOT}/postgres" -q -v ON_ERROR_STOP=1 -c 'drop database if exists test_kp8 with (force)' -c 'create database test_kp8 template test_kp7' > /dev/null 2>&1 || { echo "FAIL: cannot clone test_kp7"; exit 1; }
q() { psql "${ROOT}/test_kp8" -v ON_ERROR_STOP=1 -Atc "$1"; }
run() { psql "${ROOT}/test_kp8" -q -v ON_ERROR_STOP=1 -f "$1" > /tmp/kp8_i.log 2>&1 || { tail -5 /tmp/kp8_i.log; echo "FAIL: $2"; exit 1; }; }
FN="select md5(string_agg(conname || pg_get_constraintdef(oid), '|' order by conname)) from pg_constraint where conrelid = 'public.app_users'::regclass"
q "alter table public.app_users disable trigger user; delete from public.app_users where role = 'deputy'; alter table public.app_users enable trigger user" > /dev/null
A=$(q "$FN")
if [ "$OMIT" != "--omit-p8" ]; then
  q "insert into auth.users (id, email) values ('92222222-2222-2222-2222-222222222222', 'p8@example.local'); insert into public.app_users (id, org_owner_id, username, role, display_name, active) values ('92222222-2222-2222-2222-222222222222', '92222222-2222-2222-2222-222222222222', 'p8_old', 'deputy', 'D', true)" > /dev/null
  if psql "${ROOT}/test_kp8" -q -v ON_ERROR_STOP=1 -f "$F" > /tmp/kp8_i.log 2>&1; then echo "FAIL: p8 ran over an existing deputy account"; exit 1; fi
  grep -q "P8_DEPUTY_ACCOUNTS_EXIST" /tmp/kp8_i.log && [ "$(q "$FN")" = "$A" ] && [ "$(q "select role from public.app_users where username = 'p8_old'")" = deputy ] || { cat /tmp/kp8_i.log; echo "FAIL: p8 did not stop cleanly"; exit 1; }
  echo "STOP OK"; q "delete from public.app_users where username = 'p8_old'; delete from auth.users where email = 'p8@example.local'" > /dev/null
  for i in 1 2; do run "$F" "install part1_role_p8 round $i"; done
fi
OUT=$(psql "${ROOT}/test_kp8" -v ON_ERROR_STOP=1 -f "${DIR}/test_role_p8.sql" 2>&1) || { echo "$OUT" | grep -E "ERROR|NOTICE" | tail -6; echo "FAIL: test_role_p8.sql"; exit 1; }
echo "$OUT" | grep -E "NOTICE" | sed 's/^psql:[^ ]* //'
echo "$OUT" | grep -q "ALL ROLE-P8 SQL CASES PASSED" || { echo "FAIL: test_role_p8.sql (missing PASS line)"; exit 1; }
B=$(q "$FN"); for i in 1 2; do run "$RB" "rollback round $i"; done
[ "$(q "$FN")" = "$A" ] || { echo "FAIL: rollback does not restore p7"; exit 1; }
run "$F" "install after rollback"; [ "$(q "$FN")" = "$B" ] || { echo "FAIL: reinstall differs"; exit 1; }
echo "ROLLBACK OK"; echo "ALL ROLE-P8 INSTALL CASES PASSED"
