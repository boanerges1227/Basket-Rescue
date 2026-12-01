/// Exercise shelf-life allocation through the native transfer and sales shipment transaction.
/// 复用真实调拨与发运事务，验证临期保护、整单回滚和重试。
Class BasketRescue.ShelfOrderTest Extends %RegisteredObject
{

/// Isolate every run in a transaction and use separate warehouses from the public scenario.
/// 测试仓与演示仓完全隔离，结束后回滚库存与订单。
ClassMethod Run()
{
    do ##class(BasketRescue.Smoke).Check(##class(%Dictionary.CompiledClass).%ExistsId("BasketRescue.ShelfOrder"),"shelf-aware order installed")
    set key="BR-TEST-LOT-"_$job,spec=##class(BasketRescue.Transfer).ForOrder("BR-LOT-001",.ignore)
    set spec.orderId=key,spec.toWarehouse=key_"-A",spec.fromWarehouse=key_"-B",uid=key_"-SOURCE"
    tstart
    try {
        set cls="BasketRescue.ShelfOrder",official=..Originals()
        do $classmethod(cls,"Seed",spec,uid)
        set state=$classmethod(cls,"Project",key)
        do ..Check((state.required=273)&&(state.onHand=713)&&(state.eligible=233)&&(state.excluded=480)&&(state.shortfall=40),"official PART004 copied into frozen scenario")
        &sql(UPDATE SC_Data.ProductInventory SET expirationDate='2027-01-01 23:59:59' WHERE uid=:uid)
        set near=##class(BasketRescue.Transfer).Quote(spec,uid)
        do ..Check((near.status="wait")&&(near.available=0),"donor day 21 cannot be quoted")
        do ##class(BasketRescue.Transfer).PreviewRoutes(spec,uid)
        set similar=##class(BasketRescue.Dispatch).Compare(##class(BasketRescue.Import).Inspect(key,1),spec,spec.scenarios.%Get(1))
        do ..Check(similar.recommendation="wait","browser scenarios also reject the near-expiry donor")
        &sql(UPDATE SC_Data.ProductInventory SET expirationDate='2027-03-01 12:00:00' WHERE uid=:uid)
        set q=##class(BasketRescue.Transfer).Quote(spec,uid),first=key_":7c6c1fec-05e8-4c04-864c-c1be8d6d942e"
        &sql(UPDATE SC_Data.ProductInventory SET quantityReserved=1 WHERE uid=:first)
        set stale=##class(BasketRescue.Transfer).Confirm(q.planId,10,spec)
        do ..Check(stale.status="requote","destination change rejects stale quote")
        &sql(UPDATE SC_Data.ProductInventory SET quantityReserved=0 WHERE uid=:first)
        set q=##class(BasketRescue.Transfer).Quote(spec,uid),r=##class(BasketRescue.Transfer).Confirm(q.planId,10,spec)
        do ..Check((r.stage="Reserved")&&(r.quantity=40),"reserve forty eligible donor units")
        set dup=##class(BasketRescue.Transfer).Confirm(q.planId,10,spec)
        do ..Check(dup.reservationId=r.reservationId,"same transfer reservation")
        &sql(UPDATE SC_Data.ProductInventory SET expirationDate='2027-01-01 23:59:59' WHERE uid=:uid)
        set invalid=##class(BasketRescue.Fulfillment).Post(key,r.reservationId,"ship",spec)
        do ..Check(invalid.%IsDefined("error"),"new expiry prevents posting a stale confirmed lot")
        &sql(UPDATE SC_Data.ProductInventory SET expirationDate='2027-03-01 12:00:00' WHERE uid=:uid)
        set shipped=##class(BasketRescue.Fulfillment).Post(key,r.reservationId,"ship",spec)
        set repeat=##class(BasketRescue.Fulfillment).Post(key,r.reservationId,"ship",spec)
        do ..Check(repeat.status="replayed","source debited only once")
        set received=##class(BasketRescue.Fulfillment).Post(key,r.reservationId,"receive",spec)
        set twice=##class(BasketRescue.Fulfillment).Post(key,r.reservationId,"receive",spec)
        do ..Check((received.stage="Received")&&(twice.status="replayed"),"sign once")
        do ..Check($classmethod(cls,"Project",key).eligible=273,"signed stock eligible before assembly")
        &sql(UPDATE SC_Data.ProductInventory SET quantityReserved=1 WHERE uid=:first)
        set failed=##class(BasketRescue.Fulfillment).Post(key,r.reservationId,"assemble",spec)
        do ..Check(failed.%IsDefined("error"),"recheck reservations before assembly")
        do ..Check($classmethod(cls,"Project",key).onHand=753,"failed assembly leaves all lots unchanged")
        &sql(UPDATE SC_Data.ProductInventory SET quantityReserved=0 WHERE uid=:first)
        set built=##class(BasketRescue.Fulfillment).Post(key,r.reservationId,"assemble",spec)
        do ..Check((built.basketsAssembled=273)&&(built.lotPicks.%Size()=5),"assemble from five FEFO lots")
        set amounts=$lb(93,50,60,30,40),dates=$lb("2027-01-04","2027-01-14","2027-01-24","2027-01-27","2027-03-01")
        for i=0:1:4 {
            set pick=built.lotPicks.%Get(i)
            do ..Check((pick.quantity=$lg(amounts,i+1))&&($piece(pick.expiresAt," ",1)=$lg(dates,i+1))&&(pick.remaining=0),"FEFO lot "_(i+1))
        }
        do ..Check(built.lotPicks.%Get(4).lotId=built.sourceLotId,"preserve donor lot at receipt and assembly")
        set again=##class(BasketRescue.Fulfillment).Post(key,r.reservationId,"assemble",spec)
        do ..Check(again.lotPicks.%ToJSON()=built.lotPicks.%ToJSON(),"retry replays exact FEFO journal")
        set sent=##class(BasketRescue.Fulfillment).Post(key,r.reservationId,"dispatch",spec)
        set again=##class(BasketRescue.Fulfillment).Post(key,r.reservationId,"dispatch",spec)
        do ..Check((sent.stage="Dispatched")&&(sent.shipmentId=again.shipmentId),"one native sales shipment")
        do $classmethod(cls,"Seed",spec,uid)
        do ..V1Slots(r.reservationId,q.planId,key)
        set state=$classmethod(cls,"Project",key)
        do ..Check((state.excluded=480)&&(state.onHand=480)&&(state.shortfall=0),"seed replay preserves excluded stock and fulfilled order")
        do ..Check(official=..Originals(),"official nine native rows remain byte-for-byte equivalent")
        &sql(SELECT COUNT(*),SUM(quantityShipped) INTO :count,:total FROM SC_Data.SalesShipmentLine WHERE salesOrderId=:key)
        do ..Check((count=1)&&(total=273),"native sales shipment linked to the correct order")
        trollback 1
    } catch e { trollback 1 throw e }
    write !,"PASS: 713 physical vs 233 eligible, 40-unit transfer, FEFO assembly, protected 480 units and shipment replay",!
}

/// Check physical positions from the released v1 storage definitions when new columns are added.
/// 对照发布版物理存储验证槽位，防止新增属性导致历史回执、报价数据错位。
ClassMethod V1Slots(reservationId As %Integer, planId As %Integer, order As %String)
{
    set receipt=$get(^BasketRescue.ReservationD(reservationId)),plan=$get(^BasketRescue.TransferPlanD(planId))
    do ..Check(($listget(receipt,2)=order)&&($listget(receipt,3)=planId)&&($listget(receipt,4)=40),"v1 receipt identity and reservation quantity slots")
    do ..Check($listget(receipt,26)=("BR-OUT-"_reservationId),"v1 sales shipment slot")
    do ..Check(($listget(plan,2)=order)&&($listget(plan,11)=40)&&($listget(plan,12)=80),"v1 quote identity, quantity and freight slots")
}

/// Independently read the official native lots before and after posting the rescue order.
/// 对原生官方批次另行查询，逐个核对流水前后的来源数量、预留与效期。
ClassMethod Originals() As %String
{
    set out=[]
    &sql(DECLARE originalLots CURSOR FOR SELECT uid,quantity,quantityReserved,expirationDate,lotNumber FROM SC_Data.ProductInventory
         WHERE productId='PART004' AND siteLocationId='LOC-WARE-001' ORDER BY uid)
    &sql(OPEN originalLots)
    while SQLCODE=0 {
        &sql(FETCH originalLots INTO :uid,:qty,:reserved,:expiry,:lot)
        if SQLCODE'=0 { quit }
        set row={},row.uid=uid,row.qty=qty,row.reserved=reserved,row.expiry=expiry,row.lot=lot
        do out.%Push(row)
    }
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    &sql(CLOSE originalLots)
    do ..Check(out.%Size()=9,"all nine official PART004 lots present")
    quit out.%ToJSON()
}

/// Raise the labeled discrepancy to the smoke runner. 把失败原因返回给集成测试脚本。
ClassMethod Check(ok As %Boolean, label As %String) { do ##class(BasketRescue.Smoke).Check(ok,label) }
}
