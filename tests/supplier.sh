#!/bin/sh
# 在当前源码或 IPM 演示实例上复验原生采购数据、Cube、KPI 和幂等重放。
set -eu
cd "$(dirname "$0")/.."
service=$(docker compose ps -q sco)
[ -n "$service" ] || { echo "Start the SCO project first." >&2; exit 1; }
docker cp tests/SupplierTest.cls "$service:/tmp/BasketRescueSupplierTest.cls"
output=$(docker exec -i "$service" iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.Load("/tmp/BasketRescueSupplierTest.cls","ck") if $system.Status.IsError(sc) { throw ##class(%Exception.StatusException).CreateFromStatus(sc) } do ##class(BasketRescue.SupplierTest).Run() } catch err { write !,err.DisplayString(),! }
 halt
COS
)
echo "$output"
echo "$output" | grep -qx BR_SUPPLIER_OK
