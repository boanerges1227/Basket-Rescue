#!/bin/sh
# Prepare the isolated browser order or simulate one competing reservation on its stock.
set -eu
cd "$(dirname "$0")/.."
case "${1:-init}" in init|hold|release|inspect) ;; *) exit 2 ;; esac
output=$(docker compose exec -T -e "BR_FIXTURE=${1:-init}" sco iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.Load("/basket/tests/WebOrder.cls","ck") if $system.Status.IsError(sc) {throw ##class(%Exception.StatusException).CreateFromStatus(sc)} do ##class(BasketRescue.WebOrder).Run($system.Util.GetEnviron("BR_FIXTURE")) write !,"BR_FIXTURE_OK",! } catch error {write !,error.DisplayString(),! zhalt 1}
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_FIXTURE_OK
