#!/bin/sh
# Run rollback-based order and inventory checks in the selected SCO namespace.
set -eu
cd "$(dirname "$0")/.."
service=$(docker compose ps -q sco)
docker cp tests/LifecycleTest.cls "$service:/tmp/BasketRescueLifecycleTest.cls"
output=$(docker exec -i "$service" iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.Load("/tmp/BasketRescueLifecycleTest.cls","ck") if $system.Status.IsError(sc) { throw ##class(%Exception.StatusException).CreateFromStatus(sc) } do ##class(BasketRescue.LifecycleTest).Run() } catch err { write !,err.DisplayString(),! zhalt 1 }
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_LIFECYCLE_OK
python3 tests/lifecycle-race.py
