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
# The operator cookie is scoped to /basket-rescue/. Native pages redirect to SCO for authentication.
gateway="http://127.0.0.1:${BASKET_RESCUE_WEB_PORT:-52873}"
for path in '/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Basket%20Rescue/Warehouse.dashboard' '/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Basket%20Rescue/Warehouse-zh-CN.dashboard' '/api/SC/scdata/v1/issues/BR-HUM-replay-1797130800'; do
    redirect=$(curl -fsS -b "$tempdir/cookie" -o /dev/null -w '%{http_code} %{redirect_url}' "$origin$path")
    [ "$redirect" = "303 $gateway$path" ] || { echo "Unexpected native gateway redirect: $redirect" >&2; exit 1; }
done
echo "PASS: native dashboard and issue links reach the SCO gateway"

# The session may act only on its assigned order. Lifecycle writes require JSON and the server-provided identity.
endpoint="$origin/basket-rescue/actions/BR-UNKNOWN/lifecycle"
check 404 -b "$tempdir/cookie" -H "Origin: $origin" -H 'X-Basket-Rescue: dispatch'
endpoint="$origin/basket-rescue/actions/BR-WEB-001/lifecycle"
check 403 -H "Origin: $origin" -H 'X-Basket-Rescue: dispatch'
check 415 -b "$tempdir/cookie" -H "Origin: $origin" -H 'X-Basket-Rescue: dispatch'
check 400 -b "$tempdir/cookie" -H "Origin: $origin" -H 'X-Basket-Rescue: dispatch' -H 'Content-Type: application/json' -d '[]'
echo "PASS: lifecycle actions restricted to the authorized order and validated JSON"
