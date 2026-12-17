#!/bin/sh
# 在选定的 SCO 实例中验收动态路由文档，不修改业务数据。
set -eu
cd "$(dirname "$0")/.."
container=$(docker compose ps -q sco)
test -n "$container"
docker cp tests/ApiDocsTest.cls "$container:/tmp/BasketRescueApiDocsTest.cls"
output=$(docker exec -i "$container" iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.Load("/tmp/BasketRescueApiDocsTest.cls","ck") if $system.Status.IsError(sc) { throw ##class(%Exception.StatusException).CreateFromStatus(sc) } do ##class(BasketRescue.ApiDocsTest).Run() } catch error { write !,error.DisplayString(),! zhalt 1 }
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_API_DOCS_OK
