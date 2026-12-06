#!/usr/bin/env bash
# Seeds a household with weights and 30 days of sleeps and breastfeeds through the API, for
# comparing the iOS Charts screen with the PWA's (docs/ios-roadmap.md, I7).
#
#   docker compose up -d                     # from the repo root
#   ios/scripts/seed-charts.sh <email> [--empty]
#
# The caregiver ("Ann") creates the household and a baby ("Elsa") born 60 Stockholm days ago, with
# nine weights: a loss, an unchanged reading and two on one date. Every day of the last 29 gets
# three sleeps and two breastfeeds; today stays empty. Use a fresh address on every run. Prints the
# baby id and the cookie jar, which signs the PWA in (`babytabs_auth`).
#
#   --empty  only the household and the baby: no weights, sleeps or feeds (the empty states)
#
# Environment: BABYTABS_E2E_API_URL (default http://localhost:${BABYTABS_PORT:-8080}),
# COMPOSE_PROJECT_NAME as for docker compose. Login codes come from the backend log; the backend
# never returns one. Request-code allows 5 per minute per IP: this script spends one.
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
api=${BABYTABS_E2E_API_URL:-http://localhost:${BABYTABS_PORT:-8080}}/api/v1
email=${1:?usage: seed-charts.sh <email> [--empty]}
shift
empty=false
for flag in "$@"; do
  case $flag in
    --empty) empty=true ;;
    *) echo "unknown flag $flag" >&2; exit 2 ;;
  esac
done

jar=$(mktemp -d)/cookies

# call <method> <path> [json] — prints the body; fails on a non-2xx.
call() {
  local method=$1 path=$2 args=()
  if [[ $method != GET ]]; then
    args+=(-H "X-CSRF-TOKEN: $(curl -fsS -b "$jar" -c "$jar" "$api/auth/antiforgery" | jq -r .token)")
  fi
  if [[ -n ${3:-} ]]; then args+=(-H 'Content-Type: application/json' -d "$3"); fi
  curl -fsS -b "$jar" -c "$jar" -X "$method" ${args[@]+"${args[@]}"} "$api$path"
}

code_for() {
  local before=$1
  for _ in $(seq 60); do
    local codes
    codes=$(docker compose -f "$repo/docker-compose.yml" logs --no-log-prefix backend 2>/dev/null \
      | grep -oE "To: $email; Subject: [^0-9]*[0-9]{6}" | grep -oE '[0-9]{6}$' || true)
    if (( $(grep -c . <<<"$codes") > before )); then tail -1 <<<"$codes"; return; fi
    sleep 0.5
  done
  echo "no login code for $email in the backend log" >&2
  exit 1
}

# day <n> — the Stockholm date n days ago.
day() { TZ=Europe/Stockholm date -v-"$1"d +%F; }

# iso <seconds from now> — an instant as ISO-8601 UTC.
iso() { date -u -r $(( now + $1 )) +%Y-%m-%dT%H:%M:%SZ; }

sleep_between() { # from to (seconds from now)
  local id
  id=$(call POST "/babies/$baby/sleep/start" | jq -r .id)
  call POST "/events/$id/sleep/stop" >/dev/null
  call PATCH "/events/$id" "{\"startTime\":\"$(iso "$1")\",\"endTime\":\"$(iso "$2")\"}" >/dev/null
}

breastfeed_between() { # left-from left-to right-from right-to
  local id
  id=$(call POST "/babies/$baby/feeds/breast/start" '{"side":"left"}' | jq -r .eventId)
  call POST "/events/$id/feeds/breast/finish" >/dev/null
  call PATCH "/events/$id" "{\"segments\":[{\"side\":\"left\",\"startedAt\":\"$(iso "$1")\",\"endedAt\":\"$(iso "$2")\"},{\"side\":\"right\",\"startedAt\":\"$(iso "$3")\",\"endedAt\":\"$(iso "$4")\"}]}" >/dev/null
}

weight() { # days-ago grams
  call POST "/babies/$baby/weights" "{\"measuredOn\":\"$(day "$1")\",\"grams\":$2,\"notes\":null}" >/dev/null
}

before=$(docker compose -f "$repo/docker-compose.yml" logs --no-log-prefix backend 2>/dev/null | grep -c "To: $email; Subject:" || true)
call POST /auth/request-code "{\"email\":\"$email\"}" >/dev/null
call POST /auth/verify "{\"email\":\"$email\",\"code\":\"$(code_for "$before")\"}" >/dev/null
call PATCH /auth/me '{"name":"Ann","language":"en"}' >/dev/null
call POST /households '{}' >/dev/null
call POST /babies "{\"name\":\"Elsa\",\"birthDate\":\"$(day 60)\",\"dueDate\":null,\"avatarColor\":\"peach\"}" >/dev/null
baby=$(call GET /households/current | jq -r '.babies[-1].id')

if ! $empty; then
  # Oldest first, as the list's deltas read them: a newborn loss, gains, an unchanged reading and
  # a same-date pair.
  weight 60 3500
  weight 53 3420
  weight 46 3700
  weight 39 4010
  weight 32 4300
  weight 25 4300
  weight 18 4720
  weight 18 4760
  weight 4 5230

  now=$(date +%s)
  since_midnight=$(( 10#$(TZ=Europe/Stockholm date +%H) * 3600 + 10#$(TZ=Europe/Stockholm date +%M) * 60 + 10#$(TZ=Europe/Stockholm date +%S) ))
  h=3600 m=60
  # Lengths vary by day so the bars differ; every session ends before 23:00 of its own day.
  for d in $(seq 29 -1 1); do
    start=$(( -since_midnight - d * 24 * h ))
    sleep_between $(( start + 9 * h )) $(( start + 9 * h + (35 + d * 7 % 50) * m ))
    sleep_between $(( start + 13 * h )) $(( start + 13 * h + (50 + d * 13 % 70) * m ))
    sleep_between $(( start + 19 * h )) $(( start + 19 * h + (90 + d * 17 % 150) * m ))
    breastfeed_between $(( start + 7 * h )) $(( start + 7 * h + (6 + d % 7) * m )) $(( start + 7 * h + 13 * m )) $(( start + 7 * h + (16 + d * 3 % 9) * m ))
    breastfeed_between $(( start + 16 * h )) $(( start + 16 * h + (8 + d * 5 % 6) * m )) $(( start + 16 * h + 15 * m )) $(( start + 16 * h + (20 + d % 4) * m ))
  done
fi

jq -n --arg baby "$baby" --arg jar "$jar" --arg email "$email" '{babyId: $baby, cookieJar: $jar, email: $email}'
