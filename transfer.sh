#!/bin/sh
# Initialize source stock, request a quote, or confirm a plan at the given scenario minute.
set -eu
cd "$(dirname "$0")"
case "${1:-}" in
    init|quote) [ "$#" -eq 1 ] || exit 2 ;;
    confirm)
        [ "$#" -eq 3 ] || { echo "Expected confirm PLAN_ID MINUTES_SINCE_14_00" >&2; exit 2; }
        case "$2" in ''|*[!0-9]*) exit 2 ;; esac
        case "$3" in ''|*[!0-9]*) exit 2 ;; esac ;;
    *) echo "Usage: ./transfer.sh init | quote | confirm PLAN_ID MINUTES_SINCE_14_00" >&2; exit 2 ;;
esac
output=$(docker compose exec -T -e "BR_ACTION=$1" -e "BR_PLAN=${2:-}" -e "BR_MINUTE=${3:-}" sco iris session IRIS -U SC <<'COS'
 set action=$system.Util.GetEnviron("BR_ACTION")
 if action="init" { for cls="TransferPlan","Reservation","Transfer" { set sc=$system.OBJ.Load("/basket/src/"_cls_".cls","ck") if $system.Status.IsError(sc) { do $system.Status.DisplayError(sc) zhalt 1 } } }
 try { set spec=##class(BasketRescue.Transfer).Config(), inv=##class(BasketRescue.Transfer).#DemoInventory if action="init" { do ##class(BasketRescue.Transfer).Seed(spec,inv) } elseif action="quote" { set result=##class(BasketRescue.Transfer).Quote(spec,inv) write !,result.%ToJSON(),! } else { set result=##class(BasketRescue.Transfer).Confirm($system.Util.GetEnviron("BR_PLAN"),$system.Util.GetEnviron("BR_MINUTE"),spec) write !,result.%ToJSON(),! } write !,"BR_TRANSFER_OK",! } catch error { write !,error.DisplayString(),! zhalt 1 }
 halt
COS
) || { echo "$output"; exit 1; }
echo "$output"
echo "$output" | grep -qx BR_TRANSFER_OK
