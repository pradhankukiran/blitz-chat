#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${BASE_URL:-https://blitzchat.up.railway.app}"
API_KEY="${API_KEY:-}"
ROOM_ID="${ROOM_ID:-}"
CONCURRENCY="${CONCURRENCY:-20}"
MESSAGES="${MESSAGES:-100}"

if [[ -z "$API_KEY" || -z "$ROOM_ID" ]]; then
  echo "Set API_KEY and ROOM_ID before running this smoke check." >&2
  exit 1
fi

echo "Sending $MESSAGES messages to $BASE_URL/api/v1/rooms/$ROOM_ID/messages (concurrency $CONCURRENCY)"

seq 1 "$MESSAGES" | xargs -P "$CONCURRENCY" -I{} curl -sS -o /dev/null -w '%{http_code}\n' \
  -X POST "$BASE_URL/api/v1/rooms/$ROOM_ID/messages" \
  -H "Authorization: Bearer $API_KEY" \
  -H "Content-Type: application/json" \
  -d '{"body":"load check {}"}' | sort | uniq -c
