#!/bin/sh
# 在独立验收库中编译测试并检查事务回滚标记。
set -eu
cd "$(dirname "$0")/.."
hash=$(shasum -a 256 data/crunchco/sales-sources.json | cut -d' ' -f1)
docker compose cp tests/CoverageReviewTest.cls sco:/tmp/BR17ReviewTest.cls
out=$(docker compose exec -T -e BR_HASH="$hash" sco iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.Load("/tmp/BR17ReviewTest.cls","ck") if $system.Status.IsError(sc) { throw ##class(%Exception.StatusException).CreateFromStatus(sc) } do ##class(BasketRescue.CoverageReviewTest).Run() } catch e { write !,e.DisplayString(),! zhalt 1 }
 halt
COS
) || { echo "$out"; exit 1; }
echo "$out"
echo "$out" | grep -qx BR17_REVIEW_OK
