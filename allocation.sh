#!/bin/sh
# Compare or replay the shared-stock fixture. Preview only reads the scenario.
set -eu
cd "$(dirname "$0")"
action=${1:-preview}
filename=${2:-allocation.json}
case "$action" in
    benchmark) filename=${2:-allocation-network.json}; [ "$#" -le 2 ] || exit 2 ;;
    preview|replay) [ "$#" -le 2 ] || exit 2 ;;
    test) [ "$#" -eq 1 ] || exit 2 ;;
    *) echo "Usage: ./allocation.sh [preview|replay|benchmark [FILENAME.json]|test]" >&2; exit 2 ;;
esac
case "$filename" in *[!A-Za-z0-9_.-]*|.*|*..*) echo "Expected a JSON filename under data/" >&2; exit 2 ;; esac
[ -f "data/$filename" ] || { echo "Missing data/$filename" >&2; exit 2; }
output=$(docker compose exec -T -e "BR_ALLOCATION_ACTION=$action" -e "BR_ALLOCATION_FILE=$filename" sco iris session IRIS -U SC <<'COS'
 set action=$system.Util.GetEnviron("BR_ALLOCATION_ACTION"),filename=$system.Util.GetEnviron("BR_ALLOCATION_FILE")
 try { if action="test" { set sc=$system.OBJ.Load("/basket/tests/AllocationTest.cls","ck") if $system.Status.IsError(sc) {throw ##class(%Exception.StatusException).CreateFromStatus(sc)} do ##class(BasketRescue.AllocationTest).Run() } elseif action="benchmark" { set r=##class(BasketRescue.Allocation).Benchmark(##class(BasketRescue.Allocation).Fixture(filename)) write !,r.%ToJSON(),! } elseif action="replay" { set r=##class(BasketRescue.Allocation).Replay(##class(BasketRescue.Allocation).Fixture(filename)) write !,r.%ToJSON(),! } else {set r=##class(BasketRescue.Allocation).Preview(##class(BasketRescue.Allocation).Fixture(filename)) write !,r.%ToJSON(),!} write !,"BR_ALLOCATION_OK",! } catch err { write !,err.DisplayString(),! }
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_ALLOCATION_OK
