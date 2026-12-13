/// Track warehouse balances, choose transfer routes and itemize freight for each allocation.
Class BasketRescue.AllocationNetwork Extends %RegisteredObject
{

/// Initialize routes from one snapshot. Count stock once per source warehouse and SKU.
ClassMethod Init(spec As %DynamicObject, ByRef state)
{
    set base=spec.route,state("balance",spec.source,base.sku)=base.onHand-base.reserved
    set state("lane","BR-BASE")=$listbuild(spec.source,base.departureMinute+base.transitMinutes,base.fixedFreightCNY,base.unitFreightCNY)
    if 'spec.%IsDefined("network") { quit }
    set warehouses=spec.network.donors.%GetIterator()
    while warehouses.%GetNext(.source,.stock) {
        set parts=stock.%GetIterator()
        while parts.%GetNext(.sku,.qty) { set state("balance",source,sku)=qty }
    }
    set routes=spec.network.routes.%GetIterator()
    while routes.%GetNext(.idx,.route) {
        set state("lane",route.routeId)=$listbuild(route.source,route.departureMinute+route.transitMinutes,route.fixedFreightCNY,route.unitFreightCNY)
    }
}

/// Sum donors that can reach the order by its assembly deadline, counting each warehouse once.
ClassMethod Available(sku As %String, deadline As %Integer, ByRef state) As %Integer
{
    set total=0,id=""
    for {
        set id=$order(state("lane",id)) quit:id=""
        set lane=state("lane",id),source=$list(lane,1)
        if ($list(lane,2)<=deadline)&&('$data(seen(source))) {
            set seen(source)=1,total=total+$get(state("balance",source,sku))
        }
    }
    quit total
}

/// After confirming the whole order, compare incremental costs per available unit by cross multiplication. Break ties by route ID.
ClassMethod Draw(sku As %String, qty As %Integer, deadline As %Integer, ByRef state) As %DynamicArray
{
    set transfers=[]
    while qty>0 {
        set id="",best=""
        for {
            set id=$order(state("lane",id)) quit:id=""
            set lane=state("lane",id),source=$list(lane,1),available=$get(state("balance",source,sku))
            if (available=0)!($list(lane,2)>deadline) { continue }
            set take=$select(qty<available:qty,1:available)
            set cost=($list(lane,4)*take)+$select($data(state("used",id)):0,1:$list(lane,3))
            if best="" { set best=id,bestCost=cost,bestQty=take }
            elseif (cost*bestQty)<(bestCost*take) { set best=id,bestCost=cost,bestQty=take }
        }
        if best="" { do ##class(BasketRescue.AllocationSchema).Fail("Inconsistent available donor balance") }
        set lane=state("lane",best),source=$list(lane,1),state("balance",source,sku)=state("balance",source,sku)-bestQty
        set state("used",best)=$get(state("used",best))+bestQty,qty=qty-bestQty
        set leg={},leg.routeId=best,leg.source=source,leg.arrivalMinute=$list(lane,2),leg.units=bestQty,leg.incrementalFreightCNY=bestCost
        do transfers.%Push(leg)
    }
    quit transfers
}

/// Summarize freight for routes actually used. Charge each fixed fee once.
ClassMethod Finish(result As %DynamicObject, ByRef state)
{
    set result.routes=[],id=""
    for {
        set id=$order(state("used",id)) quit:id=""
        set lane=state("lane",id),row={},row.routeId=id,row.source=$list(lane,1),row.units=state("used",id)
        set row.freightCNY=$list(lane,3)+($list(lane,4)*row.units)
        set result.freightCNY=result.freightCNY+row.freightCNY
        do result.routes.%Push(row)
    }
}
}
