#!/bin/sh
# Compare three routes against the saved order in the running SCO instance.
set -eu
cd "$(dirname "$0")"
output=$(docker compose exec -T sco iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.Load("/basket/src/Dispatch.cls","ck") if $system.Status.IsError(sc) { throw ##class(%Exception.StatusException).CreateFromStatus(sc) } do ##class(BasketRescue.Dispatch).Run() write !,"BR_COMPARE_OK",! } catch error { write !,error.DisplayString(),! zhalt 1 }
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_COMPARE_OK
