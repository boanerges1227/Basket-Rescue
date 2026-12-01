/// Immutable source snapshot and frozen packing date for one lot-controlled rescue order.
/// 保存批次履约订单的来源快照和固定装箱日期。
Class BasketRescue.ShelfOrder Extends %Persistent
{
Property OrderKey As %String(MAXLEN=60) [ Required ];
Property Warehouse As %String(MAXLEN=60);
Property SKU As %String(MAXLEN=60);
Property PackingDate As %String(MAXLEN=10);
Property SourceUID As %String(MAXLEN=120);
Property ReceivingUID As %String(MAXLEN=120);
Property OpeningLots As %String(MAXLEN=32767);
Property RequiredUnits As %Integer;
Index OrderIdx On OrderKey [ Unique ];

/// Install the scenario only once; the order, opening balances and source provenance commit together.
/// 只执行一次初始化，原始快照、分仓库存和订单在同一事务内提交。
ClassMethod Seed(spec As %DynamicObject = "", source As %String = "")
{
    if '$isobject(spec) { set spec=##class(BasketRescue.Transfer).ForOrder("BR-LOT-001",.source) }
    set key=spec.orderId
    lock +^BasketRescueShelfSeed(key):15
    if '$test { throw ##class(%Exception.General).%New("Shelf order seed busy") }
    tstart
    try {
        if '..OrderIdxExists(key) { do ..CreateScenario(spec,source) }
        tcommit
    } catch e {
        trollback 1
        lock -^BasketRescueShelfSeed(key)
        throw e
    }
    lock -^BasketRescueShelfSeed(key)
}

/// Copy only PART004 from the pinned CSV, preserving its original IDs, quantities and timestamps.
/// 从固定版本 CSV 提取 PART004，保留来源编号、原数量和到期时间，库存扣用仅写入副本。
ClassMethod CreateScenario(spec As %DynamicObject, source As %String) [ Private ]
{
    set key=spec.orderId,date=spec.packingDate,wh=spec.toWarehouse,sku=spec.component
    set csv=##class(%Stream.FileCharacter).%New()
    $$$ThrowOnError(csv.LinkToFile(##class(BasketRescue.Assets).DataFile("crunchco/productInventory.csv")))
    set header=$zstrip(csv.ReadLine(),">",$char(13))
    if header'="id,LocationId,ProductId,Quantity,UoM,ExpirationDate" { throw ##class(%Exception.General).%New("Unexpected official inventory header") }
    set opening=[],eligible=0
    while 'csv.AtEnd {
        set row=$zstrip(csv.ReadLine(),">",$char(13))
        if $piece(row,",",3)'="PART004" { continue }
        set id=$piece(row,",",1),qty=+$piece(row,",",4),unit=$piece(row,",",5),expiry=$piece(row,",",6)
        if (unit'="Each")||($piece(row,",",2)'="LOC-WARE-001")||(qty<1)||(qty\1'=qty) { throw ##class(%Exception.General).%New("Unexpected official PART004 lot "_id) }
        set reason=##class(BasketRescue.CrunchCoLots).Eligibility(expiry,date,qty,0,unit,unit,.free)
        if reason="" { set eligible=eligible+free }
        set uid=key_":"_id
        do ..CreateStock(uid,id,wh,sku,qty,expiry)
        set original={},original.sourceUid=id,original.inventoryUid=uid,original.expiresAt=expiry,original.quantity=qty
        do opening.%Push(original)
    }
    if opening.%Size()'=9 { throw ##class(%Exception.General).%New("Expected nine official PART004 lots") }
    set dest=key_":INBOUND",donor=key_"-DONOR",expiry="2027-03-01 12:00:00"
    do ..CreateStock(source,donor,spec.fromWarehouse,sku,40,expiry)
    do ..CreateStock(dest,donor,wh,sku,0,expiry)
    set anchor=..%New(),anchor.OrderKey=key,anchor.Warehouse=wh,anchor.SKU=sku,anchor.PackingDate=date
    set anchor.SourceUID=source,anchor.ReceivingUID=dest,anchor.OpeningLots=opening.%ToJSON(),anchor.RequiredUnits=eligible+40
    set sample={},sample.orderId=key,sample.basket="BR-SHELF-GIFT",sample.warehouse=wh,sample.basketsOrdered=anchor.RequiredUnits
    set part={},part.sku=sku,part.perBasket=1,part.available=eligible,sample.components=[]
    do sample.components.%Push(part)
    $$$ThrowOnError(##class(BasketRescue.Import).Load(sample))
    $$$ThrowOnError(anchor.%Save())
}

/// Create a separate native inventory row for the original lot or the synthetic donor lot.
/// 为来源批次和合成调入批次建立各自独立的原生库存行。
ClassMethod CreateStock(uid As %String, lot As %String, wh As %String, sku As %String, qty As %Integer, expiry As %String) [ Private ]
{
    if ##class(SC.Data.ProductInventory).uidIndexExists(uid) { throw ##class(%Exception.General).%New("Stock ID already in use: "_uid) }
    set row=##class(SC.Data.ProductInventory).%New(),row.uid=uid,row.lotNumber=lot,row.siteLocationId=wh,row.productId=sku
    set row.quantity=qty,row.quantityReserved=0,row.quantityUom="Each",row.quantityReservedUom="Each",row.expirationDate=expiry
    $$$ThrowOnError(row.%Save())
}

/// Read physical and eligible balances at the order's immutable packing date, including units already assembled.
/// 使用订单冻结日期计算账面、可发、排除量和未满足需求，已装配数量计入履约。
ClassMethod Project(order As %String = "BR-LOT-001") As %DynamicObject
{
    set anchor=..OrderIdxOpen(order,0)
    if '$isobject(anchor) { quit "" }
    set state={},state.orderId=order,state.item="PART004",state.warehouse=anchor.Warehouse,state.sku=anchor.SKU
    set state.asOf=anchor.PackingDate,state.required=+anchor.RequiredUnits,state.onHand=0,state.eligible=0,state.lots=[]
    set state.openingLots=##class(%DynamicArray).%FromJSON(anchor.OpeningLots)
    set wh=anchor.Warehouse,sku=anchor.SKU
    &sql(DECLARE shelfLots CURSOR FOR SELECT uid,lotNumber,expirationDate,quantity,quantityReserved,quantityUom,quantityReservedUom
         FROM SC_Data.ProductInventory WHERE siteLocationId=:wh AND productId=:sku ORDER BY expirationDate,lotNumber,uid)
    &sql(OPEN shelfLots)
    while SQLCODE=0 {
        &sql(FETCH shelfLots INTO :uid,:id,:expiry,:onHand,:reserved,:unit,:reservedUnit)
        if SQLCODE'=0 { quit }
        set lot={},lot.inventoryUid=uid,lot.lotId=id,lot.sourceUid=id,lot.expiresAt=expiry
        set lot.onHand=+onHand,lot.reserved=+reserved,lot.warehouse=wh
        set lot.reason=##class(BasketRescue.CrunchCoLots).Eligibility(expiry,state.asOf,onHand,reserved,unit,reservedUnit,.free)
        if (lot.reason="")&&(unit'="Each") { set lot.reason="unit-mismatch" }
        set lot.available=$select(lot.reason="":free,1:0)
        set state.eligible=state.eligible+lot.available,state.onHand=state.onHand+lot.onHand
        do state.lots.%Push(lot)
    }
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    &sql(CLOSE shelfLots)
    set component=##class(BasketRescue.Component).OrderSKUOpen(order,anchor.SKU,0)
    set state.consumed=+component.Consumed,state.excluded=state.onHand-state.eligible
    set gap=state.required-state.consumed-state.eligible,state.shortfall=$select(gap>0:gap,1:0)
    quit state
}

/// Project the single-recipe lot order into the same decision input as other rescue orders.
/// 将批次订单的实时有效库存转换为既有策略引擎使用的缺口格式。
ClassMethod Inspect(order As %String, Output stamp As %String) As %DynamicObject
{
    set state=..Project(order),report={},report.orderId=order,report.basketsOrdered=state.required,report.shortages=[]
    set stamp=$system.Encryption.Base64Encode($system.Encryption.SHAHash(256,state.lots.%ToJSON()))
    if state.shortfall {
        set gap={},gap.sku=state.sku,gap.warehouse=state.warehouse,gap.required=state.required
        set gap.available=state.eligible+state.consumed,gap.missing=state.shortfall
        do report.shortages.%Push(gap)
    }
    quit report
}

/// Debit eligible, unreserved batches by expiry and stable lot ID; persist the journal with the shipment receipt.
/// 按到期时间和批次编号扣减有效未预留库存，在同一事务保存批次明细。
ClassMethod Consume(r As BasketRescue.Reservation, needed As %Integer, Output remaining As %Integer) As %String
{
    set state=..Project(r.OrderKey),left=needed,journal=[],wh=state.warehouse,sku=state.sku
    if state.eligible<needed { quit "Insufficient eligible free stock for "_sku_"." }
    set iter=state.lots.%GetIterator()
    while iter.%GetNext(.i,.lot) {
        if 'left { quit }
        if 'lot.available { continue }
        set use=$select(lot.available<left:lot.available,1:left),uid=lot.inventoryUid,id=lot.lotId,expiry=lot.expiresAt
        set balance=lot.onHand,reserved=lot.reserved
        // Guard every row against concurrent quantity, expiry, reservation, and lot identity changes.
        // 每次扣减均复核批次身份、到期时间、数量及预留，任一变动触发整单回滚。
        &sql(UPDATE SC_Data.ProductInventory SET quantity=quantity-:use WHERE uid=:uid AND productId=:sku AND siteLocationId=:wh
             AND lotNumber=:id AND expirationDate=:expiry AND quantity=:balance AND COALESCE(quantityReserved,0)=:reserved
             AND quantityUom='Each' AND (COALESCE(quantityReserved,0)=0 OR quantityReservedUom IS NULL OR quantityReservedUom='Each')
             AND quantity-COALESCE(quantityReserved,0)>=:use)
        if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        if %ROWCOUNT'=1 { quit }
        set pick={},pick.lotId=id,pick.inventoryUid=uid,pick.expiresAt=expiry,pick.quantity=use,pick.remaining=balance-use
        do journal.%Push(pick)
        set left=left-use
    }
    if left { quit "Lot balances changed during assembly. Review eligible stock and retry." }
    set r.LotPicks=journal.%ToJSON(),remaining=state.onHand-needed
    quit ""
}
}
