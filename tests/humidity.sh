#!/bin/sh
# Run after source or IPM sample initialization / 在同一 Compose 项目的样例初始化后验证湿度原生 Issue 与业务服务。
set -eu
cd "$(dirname "$0")/.."
service=$(docker compose ps -q sco)
[ -n "$service" ] || { echo "Start the SCO project first." >&2; exit 1; }
docker cp tests/HumidityTest.cls "$service:/tmp/BasketRescueHumidityTest.cls"
output=$(docker exec -i "$service" iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.Load("/tmp/BasketRescueHumidityTest.cls","ck") if $system.Status.IsError(sc) { throw ##class(%Exception.StatusException).CreateFromStatus(sc) } do ##class(BasketRescue.HumidityTest).Run() } catch err { write !,err.DisplayString(),! zhalt 1 }
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_HUMIDITY_OK
