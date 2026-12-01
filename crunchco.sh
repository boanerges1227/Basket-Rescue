#!/bin/sh
# Load the official snapshot and look up one physical lot. Reinstallation preserves warehouse reservations.
set -eu
cd "$(dirname "$0")"
output=$(docker compose exec -T sco iris session IRIS -U SC <<'COS'
 try {set sc=$system.OBJ.Load("/basket/src/CrunchCoLots.cls","ck") if $system.Status.IsError(sc) {throw ##class(%Exception.StatusException).CreateFromStatus(sc)} set n=##class(BasketRescue.CrunchCoLots).ImportFile("/basket/data/crunchco/productInventory.csv") do ##class(BasketRescue.Install).LoadShelfOrder() write !,"Processed ",n," official lots",!,##class(BasketRescue.CrunchCoLots).Lookup("PART002").%ToJSON(),!,"BR_CRUNCHCO_OK",!} catch err {write !,err.DisplayString(),!}
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_CRUNCHCO_OK
