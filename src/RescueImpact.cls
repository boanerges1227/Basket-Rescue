/// Trace a rehearsal ETA revision through native purchase, shipment, inventory and sales records to explicitly assigned components.
Class BasketRescue.RescueImpact Extends %RegisteredObject
{

/// Load the packaged scenario. Its fixed UTC clock is the origin of all planning minutes.
ClassMethod Fixture() As %DynamicObject
{
    quit ##class(BasketRescue.Allocation).Fixture("rescue-impact.json")
}

/// Create the rehearsal records in one transaction. Reinstallation preserves receipts, reservations and allocation edits.
ClassMethod Seed()
{
    set c=..Fixture(),id=c.eventId
    lock +^BasketRescueImpactSeed(id):15
    if '$test { throw ##class(%Exception.General).%New("Impact sample initialization busy") }
    if $get(^BasketRescueImpactSeed(id)) { lock -^BasketRescueImpactSeed(id) quit }
    tstart
    try {
        set po=##class(SC.Data.PurchaseOrder).%New(),po.uid=c.purchaseOrderId,po.shipToLocationId=c.destination
        set po.supplierId="BR14-SUPPLIER",po.orderStatus="Open",po.requestedDeliveryDate=c.expectedETA
        $$$ThrowOnError(po.%Save())
        set line=##class(SC.Data.PurchaseOrderLine).%New(),line.uid=c.purchaseLineId,line.purchaseOrderId=po.uid
        set line.lineNumber=1,line.productId=c.sku,line.quantity=20,line.unitOfMeasure=c.unit,line.status="Active"
        $$$ThrowOnError(line.%Save())
        set ship=##class(SC.Data.SupplyShipment).%New(),ship.uid=c.shipmentId,ship.destinationLocationId=c.destination
        set ship.supplierId=po.supplierId,ship.status="Shipped",ship.estimatedTimeOfArrival=c.expectedETA
        $$$ThrowOnError(ship.%Save())
        set sl=##class(SC.Data.SupplyShipmentLine).%New(),sl.uid=c.shipmentLineId,sl.supplyShipmentId=ship.uid,sl.lineNumber=1
        set sl.purchaseOrderId=po.uid,sl.purchaseOrderLineId=line.uid,sl.purchaseOrderLineNumber=1
        set sl.productId=c.sku,sl.quantityShipped=20,sl.unitOfMeasure=c.unit
        $$$ThrowOnError(sl.%Save())
        // Capture both native ETA values. Observation timestamps use the actual UTC clock, independently of the rehearsal dates.
        do ##class(BasketRescue.ForecastETA).Observe(ship.uid)
        set ship.estimatedTimeOfArrival=c.revisedETA
        $$$ThrowOnError(ship.%Save())
        set version=##class(BasketRescue.ForecastETA).Observe(ship.uid)
        do ..SeedStock(c.inventoryId,c.source,c.sku,10),..SeedStock(c.destinationInventoryId,c.destination,c.sku,0)
        set it=c.orders.%GetIterator()
        while it.%GetNext(.i,.o) {
            set sample={},sample.orderId=o.orderId,sample.basket=c.basketType,sample.basketsOrdered=o.baskets
            set sample.warehouse=c.destination,sample.components=[],part={"perBasket":1,"available":0},part.sku=c.sku
            do sample.components.%Push(part)
            if ##class(SC.Data.SalesOrder).uidIndexExists(o.orderId) { throw ##class(%Exception.General).%New("Impact rehearsal order ID already in use: "_o.orderId) }
            $$$ThrowOnError(##class(BasketRescue.Import).Load(sample))
            if o.orderId="BR14-UNLINKED" { continue }
            set component=##class(BasketRescue.Component).OrderSKUOpen(o.orderId,c.sku,0)
            set link=##class(BasketRescue.RescueImpactLink).%New(),link.EventKey=id,link.OrderKey=o.orderId
            set link.PurchaseLine=line.uid,link.SalesLine=o.orderId_"-1",link.ComponentId=component.%Id()
            set link.SKU=c.sku,link.Destination=c.destination,link.Unit=c.unit,link.Quantity=o.baskets,link.EffectiveVersion=version
            $$$ThrowOnError(link.%Save())
        }
        set ^BasketRescueImpactSeed(id)=1
        tcommit
    } catch err { trollback 1 lock -^BasketRescueImpactSeed(id) throw err }
    lock -^BasketRescueImpactSeed(id)
}

/// Create an isolated lot with a known expiry. A conflicting inventory identifier aborts the entire seed transaction.
ClassMethod SeedStock(uid As %String, warehouse As %String, sku As %String, quantity As %Integer) [ Private ]
{
    set row=##class(SC.Data.ProductInventory).%New(),row.uid=uid,row.siteLocationId=warehouse,row.productId=sku
    set row.quantity=quantity,row.quantityReserved=0,row.quantityUom="Each",row.quantityReservedUom="Each"
    set row.lotNumber=uid_"-LOT",row.expirationDate="2027-06-01 00:00:00"
    $$$ThrowOnError(row.%Save())
}

/// Format a native UTC timestamp for display, leaving the field empty when no evidence exists.
ClassMethod UTC(stamp As %String) As %String [ Private ]
{
    if stamp="" { quit "" }
    quit $translate(stamp," ","T")_"Z"
}

/// Round up to scenario minutes. Supply received before the clock starts is available at minute zero.
ClassMethod Minute(stamp As %String, clock As %String) As %Integer [ Private ]
{
    if stamp="" { quit 1000000 }
    set a=$zdatetimeh(stamp,3,1),b=$zdatetimeh(clock,3,1)
    set elapsed=(($piece(a,",",1)-$piece(b,",",1))*86400)+$piece(a,",",2)-$piece(b,",",2)
    quit $select(elapsed<0:0,elapsed>60000000:1000000,1:(elapsed+59)\60)
}

/// Verify the stock identity, units, lot and shelf life. Preserve exclusion evidence and expose only eligible units.
ClassMethod Stock(uid As %String, wh As %String, c As %DynamicObject) As %DynamicObject [ Private ]
{
    set inv=##class(SC.Data.ProductInventory).uidIndexOpen(uid,0)
    set s={"onHand":0,"reserved":0,"eligibleFree":0,"reason":"missing-stock"},s.inventoryId=uid,s.warehouse=wh,s.sku=c.sku
    if '$isobject(inv) { quit s }
    set s.warehouse=inv.siteLocationId,s.sku=inv.productId,s.onHand=+inv.quantity,s.reserved=+inv.quantityReserved
    set s.unit=inv.quantityUom,s.reservedUnit=inv.quantityReservedUom,s.lot=inv.lotNumber,s.expiry=inv.expirationDate,s.updated=inv.lastUpdatedTime
    set s.reason=##class(BasketRescue.CrunchCoLots).Eligibility(s.expiry,c.packingDate,s.onHand,s.reserved,s.unit,s.reservedUnit,.free)
    if (s.warehouse'=wh)!(s.sku'=c.sku)!(s.lot="")!(s.unit'=c.unit)!(s.reservedUnit'=c.unit) { set s.reason="stock-mismatch" }
    if s.reason="" { set s.eligibleFree=+free }
    quit s
}

/// Match shipment lines on purchase identity, line number, destination, SKU and unit. Only unreceived shipments count as inbound.
ClassMethod Receipts(e As %DynamicObject, c As %DynamicObject, line As SC.Data.PurchaseOrderLine, Output error As %String, Output latest As %String) [ Private ]
{
    set key=c.purchaseLineId,error="",latest="",sawEvent=0
    &sql(DECLARE ImpactShips CURSOR FOR SELECT uid,supplyShipmentId,purchaseOrderId,purchaseOrderLineNumber,productId,unitOfMeasure,quantityShipped
         FROM SC_Data.SupplyShipmentLine WHERE purchaseOrderLineId=:key ORDER BY uid)
    &sql(OPEN ImpactShips)
    for {
        &sql(FETCH ImpactShips INTO :uid,:shipId,:po,:number,:sku,:unit,:qty)
        if SQLCODE=100 { quit }
        if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        set ship=##class(SC.Data.SupplyShipment).uidIndexOpen(shipId,0)
        set r={},r.shipmentLineId=uid,r.shipmentId=shipId,r.quantity=+qty,r.sku=sku,r.unit=unit,r.eta="",r.receivedUTC=""
        do e.receipts.%Push(r)
        if '$isobject(ship) { set error="receipt-mismatch" continue }
        set r.eta=..UTC(ship.estimatedTimeOfArrival),r.receivedUTC=..UTC(ship.actualTimeOfArrival),r.destination=ship.destinationLocationId
        if (po'=c.purchaseOrderId)!(number'=line.lineNumber)!(sku'=c.sku)!(unit'=c.unit)!(r.destination'=c.destination)!(qty<1)!(qty\1'=qty) {
            set error="receipt-mismatch" continue
        }
        if ship.uid=c.shipmentId { set sawEvent=1 }
        if ship.actualTimeOfArrival'="" { set e.receivedUnits=e.receivedUnits+qty }
        else {
            set e.inTransitUnits=e.inTransitUnits+qty
            if ship.estimatedTimeOfArrival="" { set error="receipt-mismatch" }
            if (latest'="")&&(ship.estimatedTimeOfArrival'=latest) { set error="mixed-inbound-eta" }
            if ship.estimatedTimeOfArrival]latest { set latest=ship.estimatedTimeOfArrival }
        }
    }
    &sql(CLOSE ImpactShips)
    if ('sawEvent)!(e.receivedUnits+e.inTransitUnits>e.orderedUnits) { set error="receipt-mismatch" }
    set e.unshippedUnits=$select(e.orderedUnits>(e.receivedUnits+e.inTransitUnits):e.orderedUnits-e.receivedUnits-e.inTransitUnits,1:0)
}

/// Validate each explicit assignment against the native sales line and stored component and explain any pending link.
ClassMethod Link(o As %DynamicObject, c As %DynamicObject, e As %DynamicObject, error As %String) As %DynamicObject [ Private ]
{
    set r={"status":"pending","quantity":0,"version":0,"executable":false},r.orderId=o.orderId
    set r.salesLineId=o.orderId_"-1",r.purchaseLineId="",r.componentId="",r.sku=c.sku,r.destination=c.destination,r.unit=c.unit
    set link=##class(BasketRescue.RescueImpactLink).ByOrderOpen(c.eventId,o.orderId,0)
    if '$isobject(link) { set r.reason="missing-allocation" quit r }
    set r.salesLineId=link.SalesLine,r.purchaseLineId=link.PurchaseLine,r.componentId=link.ComponentId,r.sku=link.SKU
    set r.destination=link.Destination,r.unit=link.Unit,r.quantity=+link.Quantity,r.version=+link.EffectiveVersion
    if (link.PurchaseLine'=c.purchaseLineId) { set r.reason="missing-purchase-line" quit r }
    if error'="" { set r.reason=error quit r }
    if (r.version<1)!(r.version>e.version) { set r.reason="inactive-allocation" quit r }
    set sale=##class(SC.Data.SalesOrderLine).uidIndexOpen(link.SalesLine,0),order=##class(SC.Data.SalesOrder).uidIndexOpen(o.orderId,0)
    if '$isobject(sale)||('$isobject(order)) { set r.reason="missing-order" quit r }
    if (sale.salesOrderId'=o.orderId)!(sale.productId'=c.basketType)!(sale.unitOfMeasure'=c.unit) { set r.reason="missing-order" quit r }
    set part=##class(BasketRescue.Component).%OpenId(r.componentId,0)
    if '$isobject(part) { set r.reason="missing-component" quit r }
    if part.OrderKey'=o.orderId { set r.reason="missing-component" quit r }
    if (r.destination'=e.destination)!(part.Warehouse'=e.destination) { set r.reason="warehouse-mismatch" quit r }
    if r.unit'=e.unit { set r.reason="unit-mismatch" quit r }
    if (r.sku'=e.sku)!(part.SKU'=e.sku) { set r.reason="sku-mismatch" quit r }
    // Additional recipe components lack verified supply in this scenario. Exclude the order until the complete recipe can be checked.
    set key=o.orderId
    &sql(SELECT COUNT(*) INTO :parts FROM BasketRescue.Component WHERE OrderKey=:key)
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    if parts'=1 { set r.reason="unverified-recipe" quit r }
    set r.baskets=+sale.quantity,r.perBasket=+part.PerBasket,r.required=r.baskets*r.perBasket,r.consumed=+part.Consumed
    if (r.quantity<1)!(r.quantity>r.required) { set r.reason="over-demand" quit r }
    set r.status="linked",r.reason="",r.orderStatus=order.orderStatus
    do r.%Set("executable",(order.orderStatus="Open")&&(r.consumed=0),"boolean")
    quit r
}

/// Read the promised arrival and physical receipt for a committed transfer. Assembled quantities no longer need rescue.
ClassMethod Commitment(order As %String, c As %DynamicObject, donor As %DynamicObject) As %DynamicObject [ Private ]
{
    set x={"quantity":0,"received":0,"held":0,"localHeld":0,"minute":0,"consumed":0,"reason":""},sku=c.sku,destination=c.destination
    set r=##class(BasketRescue.Reservation).OrderKeyIdxOpen(order,0)
    if '$isobject(r) { quit x }
    set p=##class(BasketRescue.TransferPlan).%OpenId(r.PlanId,0)
    if '$isobject(p)||(p.SKU'=sku)||(p.Destination'=destination) { quit x }
    set x.reservationId=r.%Id(),x.quantity=+r.Quantity,x.minute=+r.ArrivalMinute
    set x.confirmedUTC=..UTC(r.RecordedUTC),x.receivedUTC=..UTC(r.ReceivedUTC),x.assembledUTC=..UTC(r.AssembledUTC)
    if r.ReceivedUTC'="" { set x.received=x.quantity,x.minute=0 }
    if r.AssembledUTC="" { set x.held=x.quantity }
    else { set part=##class(BasketRescue.Component).OrderSKUOpen(order,sku,0) if $isobject(part) { set x.consumed=+part.Consumed } }
    // Hold the destination units counted in the confirmed single-order quote until assembly consumes them.
    if r.AssembledUTC="" {
        set frozen=$get(^BasketRescueLC(order,"decision"))
        if frozen'="" {
            set d=##class(%DynamicObject).%FromJSON(frozen),parts=d.shortages.%GetIterator()
            while parts.%GetNext(.i,.part) {
                if (part.sku=sku)&&(part.warehouse=destination) { set x.localHeld=+part.available quit }
            }
        }
    }
    // A pending transfer retains its quoted lot and expiry. A changed or ineligible source lot invalidates its planning credit.
    if x.held&&(r.ReceivedUTC="") {
        set x.lot=p.SourceLot,x.expiry=p.SourceExpiry
        set reason=##class(BasketRescue.CrunchCoLots).Eligibility(x.expiry,c.packingDate,x.quantity,0,c.unit,c.unit,.free)
        if (x.lot="")||(reason'="") { set x.reason="commitment-lot-mismatch" }
        if r.ShippedUTC="",(donor.lot'=x.lot)||(donor.expiry'=x.expiry)||(donor.sku'=sku)||(donor.warehouse'=p.SourceWarehouse)||(donor.unit'=c.unit)||(donor.reservedUnit'=c.unit)||(donor.reserved<x.quantity)||(donor.onHand<donor.reserved) {
            set x.reason="commitment-lot-mismatch"
        }
        if x.reason'="" { set x.held=0 }
    }
    quit x
}

/// Combine scheduled candidates and all live assignments. Newly linked orders remain visible even before a window is provided.
ClassMethod Candidates(c As %DynamicObject) As %DynamicArray [ Private ]
{
    set result=c.orders,it=result.%GetIterator(),event=c.eventId
    while it.%GetNext(.i,.o) { set seen(o.orderId)=1 }
    &sql(DECLARE ImpactCandidates CURSOR FOR SELECT OrderKey FROM BasketRescue.RescueImpactLink WHERE EventKey=:event ORDER BY OrderKey)
    &sql(OPEN ImpactCandidates)
    for {
        &sql(FETCH ImpactCandidates INTO :key)
        if SQLCODE=100 { quit }
        if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        if '$data(seen(key)) { set extra={},extra.orderId=key do result.%Push(extra) }
    }
    &sql(CLOSE ImpactCandidates)
    quit result
}

/// Rebuild demand and supply from native evidence. Reading a comparison does not change stock or create a receipt.
ClassMethod Snapshot() As %DynamicObject
{
    set c=..Fixture(),e={"lines":[],"receipts":[],"stock":[],"orderedUnits":0,"inTransitUnits":0,"receivedUnits":0,"unshippedUnits":0}
    set e.eventId=c.eventId,e.source="SCO rehearsal",e.purchaseOrderId=c.purchaseOrderId,e.purchaseLineId=c.purchaseLineId,e.shipmentId=c.shipmentId
    set e.sku=c.sku,e.unit=c.unit,e.destination=c.destination,e.clockUTC=..UTC(c.clockUTC),e.packingDate=c.packingDate
    set spec={},spec.scenarioId="BR14-IMPACT",spec.destination=c.destination,spec.source=c.source,spec.recipes={},spec.orders=[]
    set recipe={},spec.stock={},spec.reservations={},spec.reservationMinutes={},spec.inboundAllocations={}
    do recipe.%Set(c.sku,1),spec.recipes.%Set(c.basketType,recipe)
    set event={"type":"supplier-delay","quantity":0},event.eventId=c.eventId,event.sku=c.sku,spec.event=event
    set history=##class(BasketRescue.ForecastETA).History(c.shipmentId),e.version=0,e.observedUTC="",e.previousETA="",e.revisedETA=""
    set observed="",oldETA=c.expectedETA
    if history.%Size()>0 {
        set newest=history.%Get(0),e.version=+newest.version,e.observedUTC=$translate(newest.observedUTC," ","T"),observed=newest.eta
        if history.%Size()>1 { set oldETA=history.%Get(1).eta,e.previousETA=..UTC(oldETA) }
    }
    set spec.version=$select(e.version:e.version,1:1),event.expectedMinute=..Minute(oldETA,c.clockUTC)
    set ship=##class(SC.Data.SupplyShipment).uidIndexOpen(c.shipmentId,0),latest="",error=""
    if $isobject(ship) { set e.revisedETA=..UTC(ship.estimatedTimeOfArrival),latest=ship.estimatedTimeOfArrival }
    if (latest="")!(latest'=observed)!(e.version<1) { set error="unobserved-eta" }
    set po=##class(SC.Data.PurchaseOrder).uidIndexOpen(c.purchaseOrderId,0),line=##class(SC.Data.PurchaseOrderLine).uidIndexOpen(c.purchaseLineId,0)
    if '$isobject(po)||('$isobject(line)) { set error="missing-purchase-line" }
    elseif line.purchaseOrderId'=po.uid { set error="missing-purchase-line" }
    else {
        set e.orderedUnits=+line.quantity,e.unit=line.unitOfMeasure,e.sku=line.productId,e.destination=po.shipToLocationId
        if po.shipToLocationId'=c.destination { set error="warehouse-mismatch" }
        elseif line.productId'=c.sku { set error="sku-mismatch" }
        elseif line.unitOfMeasure'=c.unit { set error="unit-mismatch" }
        elseif (line.status'="Active")!(line.quantity<1)!(line.quantity\1'=line.quantity) { set error="inactive-allocation" }
        do ..Receipts(e,c,line,.receiptError,.maxETA)
        if (error="")&&(receiptError'="") { set error=receiptError }
        if maxETA]latest { set latest=maxETA }
    }
    set event.revisedMinute=..Minute(latest,c.clockUTC)
    set donor=..Stock(c.inventoryId,c.source,c),hub=..Stock(c.destinationInventoryId,c.destination,c)
    do e.stock.%Push(donor),e.stock.%Push(hub)
    set spec.route={"departureMinute":10,"transitMinutes":20,"fixedFreightCNY":0,"unitFreightCNY":2},spec.route.sku=c.sku
    set spec.route.onHand=donor.eligibleFree,spec.route.reserved=0
    set received=0,heldHere=0,consumed=0,candidates=..Candidates(c),it=candidates.%GetIterator()
    while it.%GetNext(.i,.o) {
        set r=..Link(o,c,e,error),x=..Commitment(o.orderId,c,donor),r.commitment=x
        if (r.status="linked")&&(x.reason'="") { set r.status="pending",r.reason=x.reason do r.%Set("executable",0,"boolean") }
        do e.lines.%Push(r)
        set received=received+x.received,consumed=consumed+x.consumed,heldHere=heldHere+x.localHeld
        if x.received { set heldHere=heldHere+x.held }
    }
    // The isolated bin opens empty. Add supplier and transfer receipts separately and subtract actual component consumption.
    set e.expectedDestinationUnits=e.receivedUnits+received-consumed,e.physicalDestinationUnits=hub.onHand
    if (error="")&&((hub.reason="missing-stock")||(e.expectedDestinationUnits'=hub.onHand)) { set error="receipt-mismatch" }
    // Enforce the purchase-line cap across all effective assignments, including claims outside this event.
    set purchaseKey=c.purchaseLineId,version=e.version
    &sql(SELECT COALESCE(SUM(Quantity),0) INTO :claimed FROM BasketRescue.RescueImpactLink
         WHERE PurchaseLine=:purchaseKey AND EffectiveVersion<=:version)
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    if (error="")&&(claimed>e.orderedUnits) { set error="over-supply" }
    set e.reconciliationReason=error,free=$select(hub.eligibleFree>heldHere:hub.eligibleFree-heldHere,1:0)
    do spec.stock.%Set(c.sku,$select(error="":free,1:0))
    // Offset early allocation slots by received units, then cap outstanding allocations by shipped supply. Unshipped units never enter the pool.
    set signed=e.receivedUnits,remaining=e.inTransitUnits,it=candidates.%GetIterator()
    while it.%GetNext(.i,.cfg) {
        set r=e.lines.%Get(i),x=r.commitment
        if (error'="")&&(r.status="linked") { set r.status="pending",r.reason=error do r.%Set("executable",0,"boolean") }
        if r.status'="linked" { continue }
        set offset=$select(signed<r.quantity:signed,1:r.quantity),signed=signed-offset
        set want=r.quantity-offset,units=$select(want<remaining:want,1:remaining),remaining=remaining-units,r.inboundUnits=units
        if 'cfg.%IsDefined("carrierCutoffMinute") { set r.status="pending",r.reason="missing-timing" do r.%Set("executable",0,"boolean") }
        if 'r.executable { continue }
        set o={},o.orderId=r.orderId,o.basketType=c.basketType,o.baskets=r.baskets,o.priority=cfg.priority
        for field="carrierCutoffMinute","promisedMinute","assemblyMinutes","deliveryMinutes" { do o.%Set(field,cfg.%Get(field)) }
        // Use a separate recipe key when a native per-basket quantity changes so another order keeps its own requirements.
        if r.perBasket'=1 {
            set o.basketType=c.basketType_"-"_r.perBasket,recipe={}
            do recipe.%Set(c.sku,r.perBasket),spec.recipes.%Set(o.basketType,recipe)
        }
        do spec.orders.%Push(o),spec.inboundAllocations.%Set(o.orderId,units)
        set event.quantity=event.quantity+units
        if x.held||x.localHeld {
            set held=x.held+x.localHeld
            if (hub.eligibleFree<heldHere) { set held=$select(x.received:0,1:x.held) }
            set map={},minutes={}
            do map.%Set(c.sku,held),minutes.%Set(c.sku,x.minute),spec.reservations.%Set(o.orderId,map),spec.reservationMinutes.%Set(o.orderId,minutes)
        }
    }
    set result={},result.spec=spec,result.impact=e
    quit result
}

/// Populate the single-order route from the same reconciled inbound supply and eligible donor inventory.
ClassMethod ApplyRoute(spec As %DynamicObject)
{
    set snap=..Snapshot(),batch=snap.spec,sku=batch.event.sku
    set spec.impactVersion=##class(BasketRescue.RescueDecision).Digest(snap.%ToJSON())
    set spec.impactEvent=batch.event.eventId,spec.impactEligibleFree=0,spec.supplierQuantity=0
    set spec.supplierArrivalMinutes=batch.event.revisedMinute,spec.transferFeeCNY=batch.route.fixedFreightCNY,spec.transferUnitFreightCNY=batch.route.unitFreightCNY
    if batch.inboundAllocations.%IsDefined(spec.orderId) {
        set spec.impactEligibleFree=batch.route.onHand-batch.route.reserved,spec.supplierQuantity=batch.inboundAllocations.%Get(spec.orderId)
    }
}

/// Project reconciled shared destination units into the shortage used to quote an individual transfer.
ClassMethod Inspect(order As %String) As %DynamicObject
{
    set report=##class(BasketRescue.Import).Inspect(order),snap=..Snapshot(),spec=snap.spec,gaps=[],it=report.shortages.%GetIterator()
    while it.%GetNext(.i,.part) {
        if spec.stock.%IsDefined(part.sku) {
            set part.available=spec.stock.%Get(part.sku),part.missing=part.required-part.available
        }
        if part.missing>0 { do gaps.%Push(part) }
    }
    set report.shortages=gaps
    quit report
}
}
