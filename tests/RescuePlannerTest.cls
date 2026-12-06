/// Test competing orders, budgets, dedicated supply, deadlines and expiry on one snapshot.
Class BasketRescue.RescuePlannerTest Extends %RegisteredObject
{

/// Label native assertion failures with their business condition.
ClassMethod Check(ok As %Boolean, label As %String)
{
    if 'ok { throw ##class(%Exception.General).%New("Planner test failed: "_label) }
}

/// Build a three-order fixture with ten shared units. A needs ten, B and C need five each, and A has the earliest deadline.
ClassMethod Three() As %DynamicObject
{
    set spec=##class(BasketRescue.Allocation).Fixture(),spec.stock={"SKU":10},spec.recipes={"KIT":{"SKU":1}}
    set spec.route.sku="SKU",spec.route.onHand=0,spec.route.reserved=0,spec.event.sku="SKU",spec.event.quantity=0,spec.orders=[]
    for i=1:1:3 {
        set row={"basketType":"KIT","priority":0,"assemblyMinutes":10,"deliveryMinutes":10,"promisedMinute":100}
        set row.orderId=$piece("A,B,C",",",i),row.carrierCutoffMinute=20+i,row.baskets=$select(i=1:10,1:5)
        do spec.orders.%Push(row)
    }
    quit spec
}

/// Check recommendations and source evidence for both queues, including the initial sources of orders left short.
ClassMethod Run()
{
    set spec=..Three(),original=spec.%ToJSON(),result=##class(BasketRescue.RescuePlanner).Compare(spec)
    set baseline=result.candidates.%Get(0),whole=result.candidates.%Get(1)
    do ..Check((baseline.wholeOrders=1)&&(baseline.orders.%Get(0).orderId="A"),"deadline saves A")
    do ..Check((whole.wholeOrders=2)&&(result.recommended="whole-orders"),"smaller claims save two orders")
    set b=whole.orders.%Get(0),c=whole.orders.%Get(1),a=whole.orders.%Get(2),part=a.components.%Get(0)
    do ..Check((b.orderId="B")&&(c.orderId="C")&&b.fulfilled&&c.fulfilled&&(a.orderId="A")&&('a.fulfilled),"each shared unit used once")
    do ..Check((part.shortage=10)&&(part.sources.%Size()=0)&&(part.availableSources.%Get(0).units=10)&&(a.%GetTypeOf("readyMinute")="null"),"unsaved order retains original shared source and actual shortage")
    do ..Check((b.readyMinute=0)&&(b.components.%Get(0).sources.%Get(0).units=5),"immediately ready from local stock")
    do ..Check(spec.%ToJSON()=original,"inputs unchanged")
    set r=##class(BasketRescue.RescuePlanner).Compare(spec,0,"A")
    do ..Check((r.recommended="deadline")&&(r.candidates.%Get(1).wholeOrders=1)&&(r.candidates.%Get(1).orders.%Get(0).orderId="A"),"mandatory A precedes both queues, zero freight allowed")
    set r=##class(BasketRescue.RescuePlanner).Compare(spec,"","MISSING")
    do ..Check((r.recommended="")&&(r.candidates.%Get(0).reasonCode="pinned"),"unknown mandatory order explained")
    set spec.orders.%Get(0).baskets=11,r=##class(BasketRescue.RescuePlanner).Compare(spec,"","A")
    do ..Check((r.recommended="")&&(r.candidates.%Get(0).pinnedReason["short by 1"),"short mandatory order reports SKU and quantity")
    do ..Reservations(),..Reference(),..LotBoundary()
    write !,"PASS: rescue order counts, budgets, pin, shared-source evidence, native lot boundary, reservations, inbound and route charges",!
}

/// Verify ownership and deadlines for reservations and PO allocations. Other orders cannot spend an unclaimed exclusive balance.
ClassMethod Reservations()
{
    set spec=..Three(),spec.reservations={"A":{"SKU":10}},spec.reservationMinutes={"A":{"SKU":11}}
    set r=##class(BasketRescue.RescuePlanner).Compare(spec),plan=r.candidates.%Get(1),a=plan.orders.%Get(0)
    do ..Check((plan.wholeOrders=3)&&(a.orderId="A")&&(a.readyMinute=11)&&(a.components.%Get(0).fromReserved=10),"own reservation at exact deadline and zero shared ratio")
    set spec.reservationMinutes.A.SKU=12,r=##class(BasketRescue.RescuePlanner).Compare(spec),plan=r.candidates.%Get(1)
    do ..Check((plan.wholeOrders=2)&&(plan.orders.%Get(2).components.%Get(0).reservedAvailable=0),"late dedicated units excluded")
    set spec=..Three(),spec.stock.SKU=0,spec.event.quantity=10,spec.event.revisedMinute=11,spec.inboundAllocations={"B":5,"C":5}
    set r=##class(BasketRescue.RescuePlanner).Compare(spec),plan=r.candidates.%Get(0)
    do ..Check((plan.wholeOrders=2)&&(plan.orders.%Get(0).components.%Get(0).shortage=10),"assigned incoming cannot be borrowed by A")
    set b=plan.orders.%Get(1),source=b.components.%Get(0).sources.%Get(0)
    do ..Check((b.readyMinute=11)&&(source.kind="supplier")&&('source.shared)&&(source.units=5),"native PO ownership and ETA retained")
    set spec.inboundAllocations.C=6,failed=0
    try { set r=##class(BasketRescue.RescuePlanner).Compare(spec) }
    catch error { set failed=1 }
    do ..Check(failed,"reject overcommitted inbound")
    // Nine assigned PO units arrive by A's deadline. A needs one shared unit while B and C need five each.
    set spec=..Three(),spec.event.revisedMinute=11,spec.event.quantity=9,spec.inboundAllocations={"A":9}
    set r=##class(BasketRescue.RescuePlanner).Compare(spec),plan=r.candidates.%Get(1),a=plan.orders.%Get(0),part=a.components.%Get(0)
    do ..Check((a.orderId="A")&&(part.fromSupplier=9)&&(part.fromLocal=1)&&(a.readyMinute=11),"assigned inbound lowers shared demand and is consumed ahead of shared local units")
    do ..Check(plan.orders.%Get(1).fulfilled&&(plan.orders.%Get(1).orderId="B"),"dedicated purchase supply preserves remaining shared stock for B")
    set spec.event.revisedMinute=12,r=##class(BasketRescue.RescuePlanner).Compare(spec)
    do ..Check(r.candidates.%Get(1).orders.%Get(0).orderId="B","late assigned incoming cannot lower the ratio")
    set spec=..Three(),spec.orders=[],r=##class(BasketRescue.RescuePlanner).Compare(spec)
    do ..Check((r.recommended="")&&(r.candidates.%Get(0).reasonCode="empty"),"no verified orders yields no recommendation")
}

/// Recheck the CNY 48 and 65 historical route setups and the inclusive freight-budget boundary.
ClassMethod Reference()
{
    set single=##class(BasketRescue.Allocation).Fixture(),r=##class(BasketRescue.RescuePlanner).Compare(single)
    set base=r.candidates.%Get(0)
    do ..Check((base.wholeOrders=2)&&(base.freightCNY=48)&&(base.routes.%Size()=1),"single lane four-order reference")
    set network=##class(BasketRescue.Allocation).Fixture("allocation-network.json"),r=##class(BasketRescue.RescuePlanner).Compare(network,64)
    set base=r.candidates.%Get(0)
    do ..Check((base.wholeOrders=4)&&(base.freightCNY=65)&&(base.reasonCode="budget")&&('base.eligible),"network reference at CNY 64")
    set r=##class(BasketRescue.RescuePlanner).Compare(network,65),base=r.candidates.%Get(0)
    do ..Check(base.eligible&&(base.routes.%Size()=2)&&(base.transferUnits=26),"network reference at CNY 65")
    set early=base.orders.%Get(0)
    do ..Check((early.readyMinute=40)&&(early.latestAssemblyMinute=40),"inclusive assembly deadline")
    set spec=##class(BasketRescue.RescuePlanner).BenchmarkSpec(),r=##class(BasketRescue.RescuePlanner).Compare(spec)
    do ..Check((spec.orders.%Size()=10)&&(spec.network.routes.%Size()=2)&&(r.candidates.%Get(1).orders.%Size()=10),"ten orders and three lanes through both policies")
}

/// Create an isolated native BR-LOT-001 snapshot and verify that 70 units with exactly 21 days remaining cannot enter shared stock.
ClassMethod LotBoundary()
{
    set key="BR14-PLANNER-LOT-"_$job,shelf=##class(BasketRescue.Transfer).ForOrder("BR-LOT-001",.ignored)
    set shelf.orderId=key,shelf.toWarehouse=key_"-A",shelf.fromWarehouse=key_"-B"
    tstart
    try {
        do ##class(BasketRescue.ShelfOrder).Seed(shelf,key_"-SRC")
        set state=##class(BasketRescue.ShelfOrder).Project(key),found=0,iter=state.lots.%GetIterator()
        while iter.%GetNext(.idx,.lot) {
            if (lot.onHand=70)&&($piece(lot.expiresAt," ",1)="2027-01-01") {
                set found=(lot.reason="short-life")&&(lot.available=0)
            }
        }
        do ..Check(found&&(state.eligible=233),"day 21 excludes all 70 units in native lot snapshot")
        set spec=..Three(),spec.stock.SKU=state.eligible,spec.orders.%Get(0).baskets=234
        set r=##class(BasketRescue.RescuePlanner).Compare(spec,"","A")
        do ..Check((r.recommended="")&&(r.candidates.%Get(0).orders.%Get(0).components.%Get(0).shortage=1),"ineligible units cannot rescue pinned order")
        trollback 1
    } catch error { trollback 1 throw error }
}
}
