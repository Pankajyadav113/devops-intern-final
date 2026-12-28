#!/usr/bin/env bash
set -euo pipefail
printf 'User: %s\nUID: %s\n' "$(id -un)" "$(id -u)"
printf 'Hostname: %s\nKernel: %s\n' "$(hostname)" "$(uname -r)"
printf 'Date: %s\n' "$(date -Iseconds)"
echo 'Disk usage:'
df -h
echo 'Memory usage:'
free -h
if docker info >/dev/null 2>&1; then
  echo 'Docker daemon: running'
else
  echo 'Docker daemon: unavailable'
fi
