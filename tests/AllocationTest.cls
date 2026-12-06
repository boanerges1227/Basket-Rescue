/// Exercise the shared pools and versioned event receipts using an isolated transaction.
Class BasketRescue.AllocationTest Extends %RegisteredObject
{

/// Report the behavior that changed if a scenario expectation fails.
ClassMethod Check(ok As %Boolean, label As %String)
{
    if 'ok { throw ##class(%Exception.General).%New("Failed: "_label) }
}

/// Run the shipped four-order fixture against independent branches and a temporary event history.
ClassMethod Run()
{
    do ..Check(##class(%Dictionary.CompiledClass).%ExistsId("BasketRescue.Allocation"),"shared-stock planner is installed")
    set planner="BasketRescue.Allocation", spec=$classmethod(planner,"Fixture")
    set r=$classmethod(planner,"Compare",spec)
    do ..Check((r.before.wait.wholeOrders=3)&&(r.before.recommendation="wait"),"original ETA covers three complete orders without freight")
    do ..Check((r.wait.wholeOrders=1)&&(r.wait.onTimeBaskets=6)&&(r.wait.transferUnits=0),"wait counts six dispatched baskets")
    do ..Check((r.transfer.wholeOrders=2)&&(r.transfer.onTimeBaskets=10)&&(r.transfer.transferUnits=4)&&(r.transfer.freightCNY=48),"transfer charges for four shared units once")
    do ..Check(r.recommendation="transfer","four transferred units save a second order")
    set rows=r.transfer.orders
    do ..Check((rows.%Get(0).orderId="BR-EARLY")&&(rows.%Get(0).readyBaskets=2)&&(rows.%Get(0).fulfilled=0),"earliest deadline first; ribbon prevents premium order")
    do ..Check(rows.%Get(0).components.%Get(0).allocated=0,"release chocolate from incomplete order")
    do ..Check((rows.%Get(1).orderId="BR-PRIORITY")&&(rows.%Get(1).fulfilled=1),"higher priority claims six chocolate")
    do ..Check((rows.%Get(2).orderId="BR-GIFT-A")&&(rows.%Get(2).components.%Get(0).fromTransfer=4),"ID tie-break saves gift A")
    do ..Check((rows.%Get(3).orderId="BR-GIFT-B")&&(rows.%Get(3).readyBaskets=0),"gift B cannot reuse chocolate")
    set spec.route.transitMinutes=51,late=$classmethod(planner,"Compare",spec)
    do ..Check((late.recommendation="wait")&&(late.transfer.wholeOrders=1)&&(late.transfer.freightCNY=0),"late transfer neither rescues nor incurs a fee")
    set spec.route.transitMinutes=50,limit=$classmethod(planner,"Compare",spec)
    do ..Check(limit.transfer.wholeOrders=2,"transfer at exact deadline")
    set spec.event.revisedMinute=60,limit=$classmethod(planner,"Compare",spec)
    do ..Check(limit.wait.wholeOrders=3,"supplier at exact deadline")
    // The same transfer serves two orders with a single fixed charge. A generous donor cannot replace ribbon.
    set multi=$classmethod(planner,"Fixture"),multi.route.onHand=17
    set result=$classmethod(planner,"Compare",multi)
    do ..Check((result.transfer.wholeOrders=3)&&(result.transfer.transferUnits=12)&&(result.transfer.freightCNY=64),"charge fixed freight once for multiple donor allocations")
    do ..Check(result.before.wait.orders.%Get(3).components.%Get(0).fromSupplier=8,"consume remaining inbound pool exactly once")
    set spec=$classmethod(planner,"Fixture"),copy=spec.%ToJSON(),opposite=$classmethod(planner,"Compare",spec)
    do ..Check((spec.%ToJSON()=copy)&&(opposite.transfer.%ToJSON()=r.transfer.%ToJSON()),"projection leaves input unchanged and reproduces allocations")
    do ..Network(planner)
    do ..Invalid(planner)
    tstart
    try {
        set spec=$classmethod(planner,"Fixture"),spec.scenarioId="BR-TEST-"_$job,spec.event.eventId="BR-TEST-EVENT-"_$job
        set initial=$classmethod(planner,"Replay",spec),again=$classmethod(planner,"Replay",spec)
        do ..Check((initial.status="recorded")&&(again.status="replayed")&&(initial.transfer.%ToJSON()=again.transfer.%ToJSON()),"same event returns original allocation")
        set spec.route.reserved=6
        do ..Rejected(planner,"Replay",spec,"event conflict")
        set spec.route.reserved=5,spec.event.eventId="BR-OTHER-"_$job
        do ..Rejected(planner,"Replay",spec,"version conflict")
        set spec.version=3
        do ..Rejected(planner,"Replay",spec,"version gap")
        set spec.version=2,spec.event.expectedMinute=100,spec.event.revisedMinute=110
        set spec.event.expectedMinute=99
        do ..Rejected(planner,"Replay",spec,"mismatched previous ETA")
        set spec.event.expectedMinute=100
        do spec.stock.%Set("BR-TEA",19)
        do ..Rejected(planner,"Replay",spec,"reject changed stock under ETA-only event")
        do spec.stock.%Set("BR-TEA",20)
        set next=$classmethod(planner,"Replay",spec)
        do ..Check(next.version=2,"next scenario version saved")
        set spec.version=1,spec.event.eventId="BR-TEST-EVENT-"_$job,spec.event.expectedMinute=20,spec.event.revisedMinute=100
        set old=$classmethod(planner,"Replay",spec)
        do ..Check(old.status="replayed","old event replays after a later revision")
        trollback 1
    } catch error { trollback 1 throw error }
    write !,"PASS: shared allocation, multi-route freight and stock, whole-order release, deadlines, event replay and version conflicts",!
}

/// Check batch freight, shared donor balances, whole-order release and allocation evidence.
ClassMethod Network(planner As %String)
{
    set spec=$classmethod(planner,"Fixture","allocation-network.json"),r=$classmethod(planner,"Compare",spec)
    do ..Check((r.transfer.wholeOrders=2)&&(r.transfer.freightCNY=48),"single-route baseline")
    do ..Check((r.network.wholeOrders=4)&&(r.network.freightCNY=65)&&(r.network.onTimeBaskets=22),"two additional complete orders at CNY 17 extra")
    do ..Check((r.network.routes.%Size()=2)&&(r.network.transferUnits=26),"charge each used route once")
    set routes=r.network.routes
    for i=0:1:routes.%Size()-1 { set route=routes.%Get(i),totals(route.routeId)=route.units }
    do ..Check((totals("BR-C-EARLY")=22)&&(totals("BR-B-DIRECT")=4),"same source does not create inventory on another route")
    set orders=r.network.orders
    for i=0:1:orders.%Size()-1 {
        set row=orders.%Get(i),items=row.components
        for j=0:1:items.%Size()-1 {
            set item=items.%Get(j),legs=item.transfers,q=0
            for k=0:1:legs.%Size()-1 { set leg=legs.%Get(k),q=q+leg.units do ..Check(leg.arrivalMinute<=row.latestAssemblyMinute,"every used route arrives on time") }
            do ..Check((q=item.fromTransfer)&&(item.required=(item.fromLocal+item.fromSupplier+q)),"every allocated component has a source")
        }
    }
    do spec.network.donors.%Get("BR-WH-C").%Set("BR-RIBBON",5)
    set r=$classmethod(planner,"Compare",spec)
    do ..Check((r.network.wholeOrders=3)&&(r.network.orders.%Get(0).fulfilled=0),"failed kit releases every staged component")
    do spec.network.donors.%Get("BR-WH-C").%Set("BR-CHOCOLATE",0)
    set r=$classmethod(planner,"Compare",spec),rows=r.network.orders
    do ..Check((r.network.wholeOrders=2)&&(rows.%Get(3).fulfilled=0),"two routes cannot spend original donor balance twice")
    do ..Check((r.network.freightCNY=13)&&(r.recommendedStrategy="network"),"equal complete-order count selects lower freight")
    set spec.network.routes.%Get(0).routeId="BR-C-LATE"
    do ..Rejected(planner,"Compare",spec,"duplicate network route")
    set spec=$classmethod(planner,"Fixture","allocation-network.json"),spec.network.routes.%Get(0).source="BR-MISSING"
    do ..Rejected(planner,"Compare",spec,"unknown source cannot supply a route")
    set spec=$classmethod(planner,"Fixture","allocation-network.json"),spec.scenarioId="BR-NET-TEST-"_$job,spec.event.eventId="BR-NET-EVENT-"_$job
    tstart
    try {
        set initial=$classmethod(planner,"Replay",spec),again=$classmethod(planner,"Replay",spec)
        do ..Check((again.status="replayed")&&(initial.network.%ToJSON()=again.network.%ToJSON()),"network decision and explanations replay exactly")
        do spec.network.donors.%Get("BR-WH-C").%Set("BR-RIBBON",0)
        do ..Rejected(planner,"Replay",spec,"changed network cannot overwrite saved event")
        trollback 1
    } catch error { trollback 1 throw error }
}

/// Reject malformed sizes, references, direction, and duplicate orders before planning.
ClassMethod Invalid(planner As %String)
{
    set spec=$classmethod(planner,"Fixture"),spec.route.reserved=10
    do ..Rejected(planner,"Compare",spec,"over-reserved donor")
    set spec=$classmethod(planner,"Fixture")
    do spec.orders.%Get(0).%Set("baskets","4","string")
    do ..Rejected(planner,"Compare",spec,"string quantity")
    set spec=$classmethod(planner,"Fixture"),spec.orders.%Get(0).basketType="UNKNOWN"
    do ..Rejected(planner,"Compare",spec,"unknown recipe")
    set spec=$classmethod(planner,"Fixture"),spec.orders.%Get(0).orderId=spec.orders.%Get(1).orderId
    do ..Rejected(planner,"Compare",spec,"duplicate order")
    set spec=$classmethod(planner,"Fixture"),spec.event.revisedMinute=spec.event.expectedMinute
    do ..Rejected(planner,"Compare",spec,"supplier delay must move forward")
    set spec=$classmethod(planner,"Fixture"),spec.orders.%Get(0).baskets=2.5
    do ..Rejected(planner,"Compare",spec,"fractional basket quantity")
    set spec=$classmethod(planner,"Fixture"),spec.route.extra=1
    do ..Rejected(planner,"Compare",spec,"unexpected route field")
    set spec=$classmethod(planner,"Fixture"),spec.source=spec.destination
    do ..Rejected(planner,"Compare",spec,"reject same warehouse route")
}

/// Ensure rejected operations cannot masquerade as successful projections.
ClassMethod Rejected(planner As %String, method As %String, spec As %DynamicObject, label As %String)
{
    set rejected=0
    try { set result=$classmethod(planner,method,spec) }
    catch err { set rejected=1 }
    do ..Check(rejected,label)
}
}
