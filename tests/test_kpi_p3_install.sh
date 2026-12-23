#!/usr/bin/env bash
# tests/test_kpi_p3_install.sh <base_url> [--omit-p3] · .923: clone test_kp2 (full install) → part1_kpi_p3 ×2 (idempotent) → test_kpi_p3.sql · Pass = "ALL KPI-P3 INSTALL CASES PASSED"
set -euo pipefail
BASE="$1"; OMIT="${2:-}"; DIR="$(cd "$(dirname "$0")" && pwd)"; SQL_DIR="${SQL_DIR:-$DIR/..}"; ROOT="${BASE%/*}"
F="${SQL_DIR}/part1_kpi_p3_2569-12.sql"; [ -f "$F" ] || { echo "FAIL: required file not found: $F" >&2; exit 1; }
psql "${ROOT}/postgres" -q -v ON_ERROR_STOP=1 -c 'drop database if exists test_kp3 with (force)' -c 'create database test_kp3 template test_kp2' > /dev/null 2>&1 || { echo "FAIL: cannot clone test_kp2"; exit 1; }
if [ "$OMIT" != "--omit-p3" ]; then for i in 1 2; do psql "${ROOT}/test_kp3" -q -v ON_ERROR_STOP=1 -f "$F" > /tmp/kp3_i.log 2>&1 || { tail -5 /tmp/kp3_i.log; echo "FAIL: install part1_kpi_p3 round $i"; exit 1; }; done; fi
OUT=$(psql "${ROOT}/test_kp3" -v ON_ERROR_STOP=1 -f "${DIR}/test_kpi_p3.sql" 2>&1) || { echo "$OUT" | grep -E "ERROR|NOTICE" | tail -14; echo "FAIL: test_kpi_p3.sql"; exit 1; }
echo "$OUT" | grep -E "NOTICE" | sed 's/^psql:[^ ]* //'
echo "$OUT" | grep -q "ALL KPI-P3 SQL CASES PASSED" || { echo "FAIL: test_kpi_p3.sql (missing PASS line)"; exit 1; }
echo "ALL KPI-P3 INSTALL CASES PASSED"
