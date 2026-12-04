#!/usr/bin/env bash
# Seeds a household with two caregivers and a busy yesterday and today through the API, for
# comparing the iOS Today screen with the PWA's (docs/ios-roadmap.md, I3).
#
#   docker compose up -d                     # from the repo root
#   ios/scripts/seed-today.sh <email-a> <email-b> [--empty] [--running-sleep]
#
# Caregiver A ("Ann") creates the household and the baby ("Elsa"); B ("Bo") joins with the invite
# code. Use fresh addresses on every run. Every time is relative to now and in the past (Stockholm
# days), so the run works at any hour from 04:00 on. Prints the baby id and A's cookie jar, which
# signs the PWA in (`babytabs_auth`).
#
#   --empty          only the household and the baby: no events (the empty state)
#   --running-sleep  also start a sleep now and leave it running
#
# Environment: BABYTABS_E2E_API_URL (default http://localhost:${BABYTABS_PORT:-8080}),
# COMPOSE_PROJECT_NAME as for docker compose. Login codes come from the backend log; the backend
# never returns one. Request-code allows 5 per minute per IP: this script spends two.
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
api=${BABYTABS_E2E_API_URL:-http://localhost:${BABYTABS_PORT:-8080}}/api/v1
email_a=${1:?usage: seed-today.sh <email-a> <email-b> [--empty] [--running-sleep]}
email_b=${2:?usage: seed-today.sh <email-a> <email-b> [--empty] [--running-sleep]}
shift 2
empty=false running_sleep=false
for flag in "$@"; do
  case $flag in
    --empty) empty=true ;;
    --running-sleep) running_sleep=true ;;
    *) echo "unknown flag $flag" >&2; exit 2 ;;
  esac
done

work=$(mktemp -d)
jar_a="$work/a.cookies" jar_b="$work/b.cookies"

# call <jar> <method> <path> [json] — prints the body; fails on a non-2xx.
call() {
  local jar=$1 method=$2 path=$3 args=()
  if [[ $method != GET ]]; then
    args+=(-H "X-CSRF-TOKEN: $(curl -fsS -b "$jar" -c "$jar" "$api/auth/antiforgery" | jq -r .token)")
  fi
  if [[ -n ${4:-} ]]; then args+=(-H 'Content-Type: application/json' -d "$4"); fi
  curl -fsS -b "$jar" -c "$jar" -X "$method" ${args[@]+"${args[@]}"} "$api$path"
}

code_for() {
  local email=$1 before=$2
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

sign_in() {
  local jar=$1 email=$2 name=$3 before
  before=$(docker compose -f "$repo/docker-compose.yml" logs --no-log-prefix backend 2>/dev/null | grep -c "To: $email; Subject:" || true)
  call "$jar" POST /auth/request-code "{\"email\":\"$email\"}" >/dev/null
  call "$jar" POST /auth/verify "{\"email\":\"$email\",\"code\":\"$(code_for "$email" "$before")\"}" >/dev/null
  call "$jar" PATCH /auth/me "{\"name\":\"$name\",\"language\":\"en\"}" >/dev/null
}

# iso <seconds from now> — an instant as ISO-8601 UTC.
iso() { date -u -r $(( now + $1 )) +%Y-%m-%dT%H:%M:%SZ; }

sleep_between() { # jar from to (seconds from now)
  local id
  id=$(call "$1" POST "/babies/$baby/sleep/start" | jq -r .id)
  call "$1" POST "/events/$id/sleep/stop" >/dev/null
  call "$1" PATCH "/events/$id" "{\"startTime\":\"$(iso "$2")\",\"endTime\":\"$(iso "$3")\"}" >/dev/null
}

breastfeed_between() { # jar left-from left-to right-from right-to
  local id
  id=$(call "$1" POST "/babies/$baby/feeds/breast/start" '{"side":"left"}' | jq -r .eventId)
  call "$1" POST "/events/$id/feeds/breast/finish" >/dev/null
  call "$1" PATCH "/events/$id" "{\"segments\":[{\"side\":\"left\",\"startedAt\":\"$(iso "$2")\",\"endedAt\":\"$(iso "$3")\"},{\"side\":\"right\",\"startedAt\":\"$(iso "$4")\",\"endedAt\":\"$(iso "$5")\"}]}" >/dev/null
}

bottle() { call "$1" POST "/babies/$baby/feeds/bottle" "{\"amountMl\":$2,\"fedAt\":\"$(iso "$3")\"}" >/dev/null; }

diaper() { # jar pee poop size at
  call "$1" POST "/babies/$baby/diapers" "{\"pee\":$2,\"poop\":$3,\"size\":$4,\"changedAt\":\"$(iso "$5")\"}" >/dev/null
}

sign_in "$jar_a" "$email_a" Ann
call "$jar_a" POST /households '{}' >/dev/null
call "$jar_a" POST /babies '{"name":"Elsa","birthDate":"2026-10-01","dueDate":null,"avatarColor":"peach"}' >/dev/null
household=$(call "$jar_a" GET /households/current)
baby=$(jq -r '.babies[-1].id' <<<"$household")
sign_in "$jar_b" "$email_b" Bo
call "$jar_b" POST /households/join "{\"code\":\"$(jq -r .inviteCode <<<"$household")\"}" >/dev/null

now=$(date +%s)
# Seconds since Stockholm midnight.
since_midnight=$(( 10#$(TZ=Europe/Stockholm date +%H) * 3600 + 10#$(TZ=Europe/Stockholm date +%M) * 60 + 10#$(TZ=Europe/Stockholm date +%S) ))
midnight=$(( -since_midnight ))
h=3600 m=60

if ! $empty; then
  (( since_midnight >= 4 * h )) || { echo "run from 04:00 Stockholm: today needs room before now" >&2; exit 1; }
  # Overnight 22:00 → about a third of the way to now (06:00 at the latest), split at midnight.
  night_end=$(( midnight + (since_midnight / 3 < 6 * h ? since_midnight / 3 : 6 * h) ))
  sleep_between "$jar_a" $(( midnight - 2 * h )) "$night_end"

  # Yesterday: a nap, a breastfeed, a bottle, diapers.
  bottle "$jar_b" 150 $(( midnight - 16 * h ))
  diaper "$jar_a" true false '"large"' $(( midnight - 15 * h ))
  sleep_between "$jar_b" $(( midnight - 14 * h )) $(( midnight - 12 * h - 30 * m ))
  breastfeed_between "$jar_a" $(( midnight - 10 * h )) $(( midnight - 10 * h + 12 * m )) $(( midnight - 10 * h + 12 * m )) $(( midnight - 10 * h + 20 * m ))
  diaper "$jar_b" false false null $(( midnight - 5 * h ))

  # Today: two naps 10 minutes apart (one group), a breastfeed, bottles, diapers.
  bottle "$jar_a" 90 $(( night_end + 15 * m ))
  diaper "$jar_a" true true '"large"' $(( night_end + 20 * m ))
  sleep_between "$jar_b" $(( -3 * h )) $(( -2 * h - 30 * m ))
  sleep_between "$jar_b" $(( -2 * h - 20 * m )) $(( -1 * h - 50 * m ))
  breastfeed_between "$jar_a" $(( -1 * h - 40 * m )) $(( -1 * h - 30 * m )) $(( -1 * h - 30 * m )) $(( -1 * h - 22 * m ))
  bottle "$jar_b" 120 $(( -1 * h ))
  diaper "$jar_b" true false '"small"' $(( -45 * m ))
  call "$jar_a" POST "/babies/$baby/vitamin-d" >/dev/null
fi

if $running_sleep; then
  call "$jar_a" POST "/babies/$baby/sleep/start" >/dev/null
fi

jq -n --arg baby "$baby" --arg jar "$jar_a" --arg a "$email_a" --arg b "$email_b" \
  '{babyId: $baby, cookieJarA: $jar, emailA: $a, emailB: $b}'
