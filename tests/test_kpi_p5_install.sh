#!/usr/bin/env bash
# tests/test_kpi_p5_install.sh <base_url> [--omit-p5] · .928: clone test_kp4 (README 1-18) → part1_kpi_p5 ×2 → test_kpi_p5.sql → rollback restores p4 → p5 again · Pass = "ALL KPI-P5 INSTALL CASES PASSED"
set -euo pipefail
BASE="$1"; OMIT="${2:-}"; DIR="$(cd "$(dirname "$0")" && pwd)"; SQL_DIR="${SQL_DIR:-$DIR/..}"; ROOT="${BASE%/*}"; REF_DIR="${REF_DIR:-$DIR/../Reference}"
F="${SQL_DIR}/part1_kpi_p5_2569-12.sql"; RB="${REF_DIR}/rollback_part1_kpi_p5.sql"; for f in "$F" "$RB"; do [ -f "$f" ] || { echo "FAIL: required file not found: $f" >&2; exit 1; }; done
psql "${ROOT}/postgres" -q -v ON_ERROR_STOP=1 -c 'drop database if exists test_kp5 with (force)' -c 'create database test_kp5 template test_kp4' > /dev/null 2>&1 || { echo "FAIL: cannot clone test_kp4"; exit 1; }
run() { psql "${ROOT}/test_kp5" -q -v ON_ERROR_STOP=1 -f "$1" > /tmp/kp5_i.log 2>&1 || { tail -5 /tmp/kp5_i.log; echo "FAIL: $2"; exit 1; }; }
FN="select md5((select string_agg(replace(pg_get_functiondef(p.oid), chr(13), ''), '|' order by p.oid::regprocedure::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f') || (select string_agg(tablename, ',' order by tablename) from pg_tables where schemaname = 'public'))"
A=$(psql "${ROOT}/test_kp5" -Atc "$FN")
if [ "$OMIT" != "--omit-p5" ]; then for i in 1 2; do run "$F" "install part1_kpi_p5 round $i"; done; fi
OUT=$(psql "${ROOT}/test_kp5" -v ON_ERROR_STOP=1 -f "${DIR}/test_kpi_p5.sql" 2>&1) || { echo "$OUT" | grep -E "ERROR|NOTICE" | tail -14; echo "FAIL: test_kpi_p5.sql"; exit 1; }
echo "$OUT" | grep -E "NOTICE" | sed 's/^psql:[^ ]* //'
echo "$OUT" | grep -q "ALL KPI-P5 SQL CASES PASSED" || { echo "FAIL: test_kpi_p5.sql (missing PASS line)"; exit 1; }
B=$(psql "${ROOT}/test_kp5" -Atc "$FN"); for i in 1 2; do run "$RB" "rollback round $i"; done
[ "$(psql "${ROOT}/test_kp5" -Atc "$FN")" = "$A" ] || { echo "FAIL: rollback does not restore p4"; exit 1; }
run "$F" "install after rollback"; [ "$(psql "${ROOT}/test_kp5" -Atc "$FN")" = "$B" ] || { echo "FAIL: reinstall differs"; exit 1; }
echo "ROLLBACK OK"; echo "ALL KPI-P5 INSTALL CASES PASSED"
