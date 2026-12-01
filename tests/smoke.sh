#!/bin/sh
# Run the integration tests in the SC namespace and return a failure status if a check fails.
set -eu
cd "$(dirname "$0")/.."
output=$(docker compose exec -T sco iris session IRIS -U SC <<'COS'
 set sc=$system.OBJ.LoadDir("/basket/tests","ck",,1) if $system.Status.IsError(sc) { do $system.Status.DisplayError(sc) zhalt 1 }
 try { do ##class(BasketRescue.Smoke).Run(),##class(BasketRescue.DispatchTest).Run(),##class(BasketRescue.TransferTest).Run(),##class(BasketRescue.AllocationTest).Run(),##class(BasketRescue.CrunchCoLotsTest).Run(),##class(BasketRescue.ShelfOrderTest).Run() write !,"BR_TEST_OK",! } catch error { write !,error.DisplayString(),! zhalt 1 }
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_TEST_OK
