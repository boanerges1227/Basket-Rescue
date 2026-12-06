Class BasketRescue.DispatchTest Extends %RegisteredObject
{

/// Use the stored order snapshot to check waiting, three transfer scenarios and the cutoff boundaries.
ClassMethod Run()
{
    set spec = ##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("dispatch.json"))
    set report = ##class(BasketRescue.Import).Inspect(spec.orderId)
    set before = report.%ToJSON()
    set issue=##class(BasketRescue.Demo).FindOpenIssue(spec.orderId), uid=$select($isobject(issue):issue.uid,1:"")
    set expectedBaskets = $listbuild(85,100,60)
    set expectedReasons = $listbuild("insufficient-quantity","rescues-order","late-transfer")
    for i=0:1:2 {
        set plan = ##class(BasketRescue.Dispatch).Compare(report,spec,spec.scenarios.%Get(i))
        do ..Check(plan.wait.readyBaskets=60,"wait basket count")
        do ..Check(plan.wait.onTimeOrders=0,"waiting misses deadline")
        do ..Check(plan.wait.freightCNY=0,"waiting cost")
        do ..Check(plan.transfer.readyBaskets=$list(expectedBaskets,i+1),"transfer basket count")
        do ..Check(plan.transfer.onTimeOrders=(i=1),"whole order only")
        do ..Check(plan.transfer.freightCNY=80,"transfer quotation")
        do ..Check(plan.recommendation=$select(i=1:"transfer",1:"wait"),"winner")
        do ..Check(plan.reason=$list(expectedReasons,i+1),"decision reason")
    }
    set route = spec.scenarios.%Get(1), route.transitMinutes = 90
    set plan = ##class(BasketRescue.Dispatch).Compare(report,spec,route)
    do ..Check(plan.transfer.onTimeOrders=1,"arrival exactly at latest assembly")
    set spec.deliveryDueMinutes = 239
    set plan = ##class(BasketRescue.Dispatch).Compare(report,spec,route)
    do ..Check(plan.transfer.onTimeOrders=0,"delivery promise tighter than carrier cutoff")
    set spec.supplierArrivalMinutes = 89
    set plan = ##class(BasketRescue.Dispatch).Compare(report,spec,route)
    do ..Check(plan.wait.onTimeOrders=1,"supplier can rescue order")
    do ..Check(plan.recommendation="wait","same service at lower cost")
    set spec.supplierQuantity = 10, route.transitMinutes = 60
    set plan = ##class(BasketRescue.Dispatch).Compare(report,spec,route)
    do ..Check(plan.wait.readyBaskets=70,"timely inbound included in both alternatives")
    do ..Check(plan.transfer.proposedBoxes=30,"transfer capped at residual shortage")
    do ..Check(plan.transfer.readyBaskets=100,"combined inbound and transfer achieve whole order")
    do ..Check(before=##class(BasketRescue.Import).Inspect(spec.orderId).%ToJSON(),"frozen stock")
    set issue=##class(BasketRescue.Demo).FindOpenIssue(spec.orderId)
    do ..Check(uid=$select($isobject(issue):issue.uid,1:""),"same issue after comparison")
    write "PASS: three dispatch scenarios, cutoff boundary, delivery promise, timely supplier, unchanged stock and issue",!
}

/// Include the failing scenario in the assertion error.
ClassMethod Check(ok As %Boolean, label As %String)
{
    if 'ok { throw ##class(%Exception.General).%New("Failed: "_label) }
}
}
