#!/bin/sh
# Verify native MDX after initializing the source or IPM sample in the same Compose project.
set -eu
cd "$(dirname "$0")/.."
service=$(docker compose ps -q sco)
[ -n "$service" ] || { echo "Start the SCO project first." >&2; exit 1; }
docker cp tests/WarehouseTest.cls "$service:/tmp/BasketRescueWarehouseTest.cls"
docker cp tests/WorkspacePageTest.cls "$service:/tmp/BasketRescuePageTest.cls"
output=$(docker exec -i "$service" iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.Load("/tmp/BasketRescueWarehouseTest.cls","ck") if $system.Status.IsError(sc) { throw ##class(%Exception.StatusException).CreateFromStatus(sc) } do ##class(BasketRescue.WarehouseTest).Run() } catch err { write !,err.DisplayString(),! zhalt 1 }
 try { set sc=$system.OBJ.Load("/tmp/BasketRescuePageTest.cls","ck") if $system.Status.IsError(sc) { throw ##class(%Exception.StatusException).CreateFromStatus(sc) } do ##class(BasketRescue.WorkspacePageTest).Run() } catch err { write !,err.DisplayString(),! zhalt 1 }
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_WAREHOUSE_OK
echo "$output" | grep -qx BR_PAGING_OK
