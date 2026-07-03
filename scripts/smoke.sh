#!/usr/bin/env bash

set -u

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
  echo "Usage: scripts/smoke.sh <base-url>" >&2
  exit 1
fi

base_url="${1%/}"
health_url="${base_url}/api/v1/health/ready"

max_attempts=10
attempt=1

while [ "$attempt" -le "$max_attempts" ]; do
  http_code="$(curl --silent --show-error --output /dev/null --write-out '%{http_code}' "$health_url" 2>/dev/null || true)"
  if [ "$http_code" = "200" ]; then
    exit 0
  fi

  if [ "$attempt" -lt "$max_attempts" ]; then
    sleep 5
  fi
  attempt=$((attempt + 1))
done

echo "Smoke check failed: ${health_url} did not return HTTP 200 after ${max_attempts} attempts." >&2
exit 1
