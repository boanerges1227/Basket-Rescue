#!/bin/sh
# Exercise command scope using an ephemeral operator session without reserving any inventory.
set -eu
cd "$(dirname "$0")/.."
tempdir=$(mktemp -d)
./dispatch-session.py BR-WEB-001 --port 0 > "$tempdir/start" &
session=$!
trap 'kill "$session" 2>/dev/null || true; wait "$session" 2>/dev/null || true; rm -f "$tempdir/start" "$tempdir/cookie"; rmdir "$tempdir"' EXIT
for attempt in 1 2 3 4 5; do [ ! -s "$tempdir/start" ] || break; sleep 1; done
read -r start < "$tempdir/start"
origin=${start%/start/*}
endpoint="$origin/basket-rescue/actions/BR-UNKNOWN/quote"
check() {
    expected=$1
    shift
    actual=$(curl -sS -o /dev/null -w '%{http_code}' -X POST "$@" "$endpoint")
    [ "$actual" = "$expected" ] || { echo "Expected $expected, received $actual" >&2; exit 1; }
}
check 403 -H "Origin: $origin" -H 'X-Basket-Rescue: dispatch'
curl -fsS -c "$tempdir/cookie" "$start"
[ "$(curl -sS -o /dev/null -w '%{http_code}' "$start")" = 403 ]
check 403 -b "$tempdir/cookie" -H "Origin: https://example.invalid" -H 'X-Basket-Rescue: dispatch'
check 404 -b "$tempdir/cookie" -H "Origin: $origin" -H 'X-Basket-Rescue: dispatch'
echo "PASS: one-use start link, authenticated commands, fixed origin and order"
