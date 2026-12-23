#!/usr/bin/env bash
# tests/test_kpi_p6_install.sh <base_url> [--omit-p6] · .931: clone test_kp5 (README 1-19) → part1_kpi_p6 ×2 → test_kpi_p6.sql → rollback restores p5 → p6 again · Pass = "ALL KPI-P6 INSTALL CASES PASSED"
set -euo pipefail
BASE="$1"; OMIT="${2:-}"; DIR="$(cd "$(dirname "$0")" && pwd)"; SQL_DIR="${SQL_DIR:-$DIR/..}"; ROOT="${BASE%/*}"; REF_DIR="${REF_DIR:-$DIR/../Reference}"
F="${SQL_DIR}/part1_kpi_p6_2569-12.sql"; RB="${REF_DIR}/rollback_part1_kpi_p6.sql"; for f in "$F" "$RB"; do [ -f "$f" ] || { echo "FAIL: required file not found: $f" >&2; exit 1; }; done
psql "${ROOT}/postgres" -q -v ON_ERROR_STOP=1 -c 'drop database if exists test_kp6 with (force)' -c 'create database test_kp6 template test_kp5' > /dev/null 2>&1 || { echo "FAIL: cannot clone test_kp5"; exit 1; }
run() { psql "${ROOT}/test_kp6" -q -v ON_ERROR_STOP=1 -f "$1" > /tmp/kp6_i.log 2>&1 || { tail -5 /tmp/kp6_i.log; echo "FAIL: $2"; exit 1; }; }
FN="select md5((select string_agg(policyname || cmd || coalesce(qual, '') || coalesce(with_check, ''), '|' order by tablename, policyname) from pg_policies where schemaname = 'public') || (select string_agg(jobname, ',' order by jobname) from cron.job) || has_function_privilege('anon', 'public.pi_stamp_discharge_logged_at()', 'execute')::text)"
A=$(psql "${ROOT}/test_kp6" -Atc "$FN")
if [ "$OMIT" != "--omit-p6" ]; then for i in 1 2; do run "$F" "install part1_kpi_p6 round $i"; done; fi
OUT=$(psql "${ROOT}/test_kp6" -v ON_ERROR_STOP=1 -f "${DIR}/test_kpi_p6.sql" 2>&1) || { echo "$OUT" | grep -E "ERROR|NOTICE" | tail -14; echo "FAIL: test_kpi_p6.sql"; exit 1; }
echo "$OUT" | grep -E "NOTICE" | sed 's/^psql:[^ ]* //'
echo "$OUT" | grep -q "ALL KPI-P6 SQL CASES PASSED" || { echo "FAIL: test_kpi_p6.sql (missing PASS line)"; exit 1; }
B=$(psql "${ROOT}/test_kp6" -Atc "$FN"); for i in 1 2; do run "$RB" "rollback round $i"; done
[ "$(psql "${ROOT}/test_kp6" -Atc "$FN")" = "$A" ] || { echo "FAIL: rollback does not restore p5"; exit 1; }
run "$F" "install after rollback"; [ "$(psql "${ROOT}/test_kp6" -Atc "$FN")" = "$B" ] || { echo "FAIL: reinstall differs"; exit 1; }
echo "ROLLBACK OK"; echo "ALL KPI-P6 INSTALL CASES PASSED"
