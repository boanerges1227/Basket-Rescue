#!/bin/sh
# Run rollback-based allocation and fulfillment checks against the selected SCO sample.
set -eu
cd "$(dirname "$0")/.."
container=$(docker compose ps -q sco)
test -n "$container"
docker cp tests/. "$container:/tmp/basket-rescue-native-tests/"
output=$(docker exec -i "$container" iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.LoadDir("/tmp/basket-rescue-native-tests","ck",,1) if $system.Status.IsError(sc) {throw ##class(%Exception.StatusException).CreateFromStatus(sc)} do ##class(BasketRescue.AllocationTest).Run(),##class(BasketRescue.RescuePlannerTest).Run(),##class(BasketRescue.RescueImpactTest).Run(),##class(BasketRescue.RescueDecisionTest).Run() write !,"BR_RESCUE_OK",! } catch e {write !,e.DisplayString(),! zhalt 1}
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_RESCUE_OK
