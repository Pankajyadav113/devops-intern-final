#!/usr/bin/env bash
set -euo pipefail
url=${1:-http://localhost:8080}
if ! code=$(curl -sS --max-time 10 -o /dev/null -w '%{http_code}' "$url"); then
  echo "FAIL: Cannot reach $url" >&2
  exit 1
fi
if [[ "$code" == "200" ]]; then
  echo "PASS: $url returned HTTP 200"
else
  echo "FAIL: $url returned HTTP $code" >&2
  exit 1
fi
