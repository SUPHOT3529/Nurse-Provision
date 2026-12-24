#!/usr/bin/env bash
# tests/test_kpi_p9_install.sh <base_url> [--omit-p9] · .940: clone test_kp8 (README 1-22) → part1_kpi_p9 ×2 (same functions, no rows changed) → test_kpi_p9.sql → p8 suite still passes → rollback restores p8 → p9 again · Pass = "ALL KPI-P9 INSTALL CASES PASSED"
set -euo pipefail
BASE="$1"; OMIT="${2:-}"; DIR="$(cd "$(dirname "$0")" && pwd)"; SQL_DIR="${SQL_DIR:-$DIR/..}"; ROOT="${BASE%/*}"; REF_DIR="${REF_DIR:-$DIR/../Reference}"
F="${SQL_DIR}/part1_kpi_p9_2569-12.sql"; RB="${REF_DIR}/rollback_part1_kpi_p9.sql"; for f in "$F" "$RB"; do [ -f "$f" ] || { echo "FAIL: required file not found: $f" >&2; exit 1; }; done
psql "${ROOT}/postgres" -q -v ON_ERROR_STOP=1 -c 'drop database if exists test_kp9 with (force)' -c 'create database test_kp9 template test_kp8' > /dev/null 2>&1 || { echo "FAIL: cannot clone test_kp8"; exit 1; }
q() { psql "${ROOT}/test_kp9" -v ON_ERROR_STOP=1 -Atc "$1"; }
run() { psql "${ROOT}/test_kp9" -q -v ON_ERROR_STOP=1 -f "$1" > /tmp/kp9_i.log 2>&1 || { tail -5 /tmp/kp9_i.log; echo "FAIL: $2"; exit 1; }; }
FN="select md5(string_agg(p.proname || pg_get_functiondef(p.oid) || coalesce(p.proacl::text, ''), '|' order by p.proname, p.oid::regprocedure::text)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'"
A=$(q "$FN")
if [ "$OMIT" != "--omit-p9" ]; then
  run "$F" "install part1_kpi_p9 round 1"; B1=$(q "$FN"); run "$F" "install part1_kpi_p9 round 2"; [ "$(q "$FN")" = "$B1" ] || { echo "FAIL: second run changes functions"; exit 1; }
fi
OUT=$(psql "${ROOT}/test_kp9" -v ON_ERROR_STOP=1 -f "${DIR}/test_kpi_p9.sql" 2>&1) || { echo "$OUT" | grep -E "ERROR|NOTICE" | tail -6; echo "FAIL: test_kpi_p9.sql"; exit 1; }
echo "$OUT" | grep -E "NOTICE" | sed 's/^psql:[^ ]* //'
echo "$OUT" | grep -q "ALL KPI-P9 SQL CASES PASSED" || { echo "FAIL: test_kpi_p9.sql (missing PASS line)"; exit 1; }
OUT=$(psql "${ROOT}/test_kp9" -v ON_ERROR_STOP=1 -f "${DIR}/test_role_p8.sql" 2>&1) && echo "$OUT" | grep -q "ALL ROLE-P8 SQL CASES PASSED" || { echo "$OUT" | grep ERROR | tail -5; echo "FAIL: test_role_p8.sql on p9"; exit 1; }
B=$(q "$FN"); for i in 1 2; do run "$RB" "rollback round $i"; done
[ "$(q "$FN")" = "$A" ] || { echo "FAIL: rollback does not restore p8"; exit 1; }
run "$F" "install after rollback"; [ "$(q "$FN")" = "$B" ] || { echo "FAIL: reinstall differs"; exit 1; }
echo "ROLLBACK OK"; echo "ALL KPI-P9 INSTALL CASES PASSED"
