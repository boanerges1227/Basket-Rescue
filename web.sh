#!/bin/sh
# Install the local read-only dispatch console on the existing SCO gateway.
set -eu
cd "$(dirname "$0")"
python3 sales.py
docker compose exec -T sco mkdir -p /external/dur/basket-rescue-web
docker compose cp web/. sco:/external/dur/basket-rescue-web/
output=$(docker compose exec -T sco iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.LoadDir("/basket/src","ck",,1) if $system.Status.IsError(sc) {throw ##class(%Exception.StatusException).CreateFromStatus(sc)} write !,"BR_CLASS_OK",! } catch err {write !,err.DisplayString(),!}
 halt
COS
)
echo "$output"
echo "$output" | grep -qx BR_CLASS_OK
output=$(docker compose exec -T sco iris session IRIS -U SC <<'COS'
 set sc=##class(BasketRescue.Install).ConfigureWeb()
 if $system.Status.IsError(sc) { do $system.Status.DisplayError(sc) halt }
 write !,"BR_WEB_OK",!
 halt
COS
)
echo "$output"
echo "$output" | grep -qx BR_WEB_OK
echo "http://127.0.0.1:${BASKET_RESCUE_WEB_PORT:-52873}/basket-rescue/"
