#!/usr/bin/env bash
# tests/test_kpi_p11_install.sh <base_url> [--omit-p11] · .950: clone test_kp10 (README 1-24) → part1_kpi_p11 ×2 (same functions, no rows changed) → test_kpi_p11.sql → p9 and p10 suites still pass (their fixtures write cases as ward admin, so the same person becomes the head) → rollback restores p10 → p11 again · Pass = "ALL KPI-P11 INSTALL CASES PASSED"
set -euo pipefail
BASE="$1"; OMIT="${2:-}"; DIR="$(cd "$(dirname "$0")" && pwd)"; SQL_DIR="${SQL_DIR:-$DIR/..}"; ROOT="${BASE%/*}"; REF_DIR="${REF_DIR:-$DIR/../Reference}"
F="${SQL_DIR}/part1_kpi_p11_2569-12.sql"; RB="${REF_DIR}/rollback_part1_kpi_p11.sql"; for f in "$F" "$RB"; do [ -f "$f" ] || { echo "FAIL: required file not found: $f" >&2; exit 1; }; done
psql "${ROOT}/postgres" -q -v ON_ERROR_STOP=1 -c 'drop database if exists test_kp11 with (force)' -c 'create database test_kp11 template test_kp10' > /dev/null 2>&1 || { echo "FAIL: cannot clone test_kp10"; exit 1; }
q() { psql "${ROOT}/test_kp11" -v ON_ERROR_STOP=1 -Atc "$1"; }
run() { psql "${ROOT}/test_kp11" -q -v ON_ERROR_STOP=1 -f "$1" > /tmp/kp11_i.log 2>&1 || { tail -5 /tmp/kp11_i.log; echo "FAIL: $2"; exit 1; }; }
FN="select md5((select string_agg(p.proname || pg_get_functiondef(p.oid) || coalesce(p.proacl::text, ''), '|' order by p.proname, p.oid::regprocedure::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f') || (select string_agg(tablename || policyname || cmd || coalesce(qual, '') || coalesce(with_check, ''), '|' order by tablename, policyname) from pg_policies) || (select string_agg(pg_get_triggerdef(oid), '|' order by tgrelid::regclass::text, tgname) from pg_trigger where not tgisinternal))"
A=$(q "$FN")
if [ "$OMIT" != "--omit-p11" ]; then
  run "$F" "install part1_kpi_p11 round 1"; B1=$(q "$FN"); run "$F" "install part1_kpi_p11 round 2"; [ "$(q "$FN")" = "$B1" ] || { echo "FAIL: second run changes functions"; exit 1; }
fi
OUT=$(psql "${ROOT}/test_kp11" -v ON_ERROR_STOP=1 -f "${DIR}/test_kpi_p11.sql" 2>&1) || { echo "$OUT" | grep -E "ERROR|NOTICE" | tail -6; echo "FAIL: test_kpi_p11.sql"; exit 1; }
echo "$OUT" | grep -E "NOTICE" | sed 's/^psql:[^ ]* //'
echo "$OUT" | grep -q "ALL KPI-P11 SQL CASES PASSED" || { echo "FAIL: test_kpi_p11.sql (missing PASS line)"; exit 1; }
for n in 9 10; do
  sed "s/'admin', null/'head', null/g" "${DIR}/test_kpi_p$n.sql" > /tmp/kp11_p$n.sql; cmp -s /tmp/kp11_p$n.sql "${DIR}/test_kpi_p$n.sql" && { echo "FAIL: fixture of p$n not changed"; exit 1; }
  OUT=$(psql "${ROOT}/test_kp11" -v ON_ERROR_STOP=1 -f /tmp/kp11_p$n.sql 2>&1) && echo "$OUT" | grep -q "ALL KPI-P$n SQL CASES PASSED" || { echo "$OUT" | grep ERROR | tail -5; echo "FAIL: test_kpi_p$n.sql on p11"; exit 1; }
done
B=$(q "$FN"); for i in 1 2; do run "$RB" "rollback round $i"; done
[ "$(q "$FN")" = "$A" ] || { echo "FAIL: rollback does not restore p10"; exit 1; }
run "$F" "install after rollback"; [ "$(q "$FN")" = "$B" ] || { echo "FAIL: reinstall differs"; exit 1; }
echo "ROLLBACK OK"; echo "ALL KPI-P11 INSTALL CASES PASSED"
