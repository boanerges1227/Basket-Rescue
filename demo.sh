#!/bin/sh
# Start the project instance, wait for the SC namespace, then import the order and refresh the shortage KPI.
set -eu
cd "$(dirname "$0")"
filename=${1:-order.json}
case "$filename" in
    */*|.|..) echo "Expected a JSON filename under data/" >&2; exit 2 ;;
esac
[ -f "data/$filename" ] || { echo "Missing data/$filename" >&2; exit 2; }
docker compose up -d
attempt=0
until docker compose exec -T sco iris session IRIS -U SC <<'COS' 2>/dev/null | grep -q '^BR_READY'
 write !,$select(##class(%Dictionary.CompiledClass).%ExistsId("SC.Data.SalesOrder"):"BR_READY",1:"starting"),!
 halt
COS
do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 60 ]; then
        docker compose logs --tail=30 sco >&2
        exit 1
    fi
    sleep 2
done

# Require a success marker because an interactive IRIS session can exit normally after an error.
output=$(docker compose exec -T -e "BR_ORDER_FILE=/basket/data/$filename" sco iris session IRIS -U SC <<'COS'
 try { set sc=$system.OBJ.LoadDir("/basket/src","ck",,1) if $system.Status.IsError(sc) { throw ##class(%Exception.StatusException).CreateFromStatus(sc) } do ##class(BasketRescue.Demo).Run($system.Util.GetEnviron("BR_ORDER_FILE")) write !,"BR_DEMO_OK",! } catch error { write !,error.DisplayString(),! zhalt 1 }
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_DEMO_OK
