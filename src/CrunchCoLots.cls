/// Find the next eligible native SCO inventory lot using the contest snapshot clock.
Class BasketRescue.CrunchCoLots Extends %RegisteredObject
{

Parameter SnapshotDate = "2026-12-11";

/// Import the pinned six-column CSV atomically and preserve subsequent changes to stock and reservations on replay.
/// 在同一事务中校验并导入 120 条批次记录；重放时核对批次属性，保留已发生的库存和预留变化。
ClassMethod ImportFile(path As %String = "") As %Integer
{
    set officialPath=##class(BasketRescue.Assets).DataFile("crunchco/productInventory.csv")
    if path="" { set path=officialPath }
    set input=##class(%Stream.FileCharacter).%New()
    $$$ThrowOnError(input.LinkToFile(path))
    set header=$zstrip(input.ReadLine(),">",$char(13))
    if header'="id,LocationId,ProductId,Quantity,UoM,ExpirationDate" {
        throw ##class(%Exception.General).%New("Unexpected CrunchCo inventory header")
    }
    lock +^BasketRescueCrunchCoImport:15
    if '$test { throw ##class(%Exception.General).%New("CrunchCo inventory import is busy") }
    set depth=$tlevel,count=0
    try {
        tstart
        // Replace membership atomically only when importing the bundled snapshot.
        // 仅在导入随包官方文件时重建批次名单，任何一行失败则与库存一起回滚。
        if path=officialPath {
            &sql(DELETE FROM BasketRescue.OfficialLot)
            if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        }
        while 'input.AtEnd {
            set line=$zstrip(input.ReadLine(),">",$char(13))
            if line="" { continue }
            set id=$piece(line,",",1),site=$piece(line,",",2),item=$piece(line,",",3)
            set quantity=$piece(line,",",4),unit=$piece(line,",",5),expiry=$piece(line,",",6)
            if ($length(line,",")'=6)||(id="")||(site="")||(item="")||(unit="")||($data(seen(id))) {
                throw ##class(%Exception.General).%New("Invalid or duplicate CrunchCo record at row "_(count+2))
            }
            if (quantity'?1.N.1".".N)||(expiry'?4N1"-"2N1"-"2N1" "2N1":"2N1":"2N) {
                throw ##class(%Exception.General).%New("Invalid CrunchCo quantity or expiry at row "_(count+2))
            }
            set seen(id)=1,count=count+1
            if path=officialPath {
                &sql(INSERT INTO BasketRescue.OfficialLot (LotUID) VALUES (:id))
                if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
            }
            set row=##class(SC.Data.ProductInventory).uidIndexOpen(id)
            if $isobject(row) {
                // Verify stable lot attributes. Other workflows can consume or reserve the original quantity.
                if (row.siteLocationId'=site)||(row.productId'=item)||(row.expirationDate'=expiry)||(row.quantityUom'=unit)||((row.lotNumber'="")&&(row.lotNumber'=id)) {
                    throw ##class(%Exception.General).%New("Existing SCO inventory disagrees with source lot "_id)
                }
            } else {
                set row=##class(SC.Data.ProductInventory).%New()
                set row.uid=id,row.lotNumber=id,row.siteLocationId=site,row.productId=item
                set row.quantity=+quantity,row.quantityUom=unit,row.expirationDate=expiry
                $$$ThrowOnError(row.%Save())
            }
        }
        if count'=120 { throw ##class(%Exception.General).%New("Expected 120 CrunchCo inventory rows") }
        tcommit
    } catch problem {
        if $tlevel>depth { trollback 1 }
        lock -^BasketRescueCrunchCoImport
        throw problem
    }
    lock -^BasketRescueCrunchCoImport
    quit count
}

/// Return free units and the first blocking reason for one native SCO inventory row.
/// 计算同单位可用数量；先判断日期，再判断库存与预留，对外查询与订单分配共用。
ClassMethod Eligibility(expiry As %String, asOf As %String, quantity As %Numeric, reserved As %Numeric, unit As %String, reservedUnit As %String, Output available As %Numeric) As %String
{
    set available=0,stockReason=""
    if quantity<=0 {
        set stockReason="no-stock"
    } elseif (+reserved<0) {
        set stockReason="invalid-reservation"
    } elseif (+reserved>0)&&(reservedUnit'="")&&($zconvert(reservedUnit,"U")'=$zconvert(unit,"U")) {
        set stockReason="unit-mismatch"
    } elseif (quantity<=+reserved) {
        set stockReason="reserved"
    } else {
        set available=quantity-(+reserved)
    }
    // Compare calendar days. Day 21 ends at midnight, independent of the source timestamp.
    // 按日计算发货期限，基准日到第 21 天全天均不足三周，第 22 天零时起才可发货。
    set expiresOn=$piece(expiry," ",1)
    if (expiresOn'?4N1"-"2N1"-"2N)||(asOf'?4N1"-"2N1"-"2N) { quit "invalid-date" }
    set expiryDay=$zdateh(expiresOn,3,,,,,,,-1),pickDay=$zdateh(asOf,3,,,,,,,-1)
    if (expiryDay<0)||(pickDay<0) { quit "invalid-date" }
    if expiryDay<pickDay { quit "expired" }
    if expiryDay<=(pickDay+21) { quit "short-life" }
    quit stockReason
}

/// Expose the picker decision in native BI listings / 让原生看板明细与拣货查询使用同一个排除原因。
ClassMethod ShippingReason(expiry As %String, quantity As %Numeric, reserved As %Numeric, unit As %String, reservedUnit As %String) As %String [ SqlProc ]
{
    set reason=..Eligibility(expiry,..#SnapshotDate,quantity,reserved,unit,reservedUnit,.available)
    quit $select(reason="":"shippable",1:reason)
}

/// Find the earliest lot with free units after the inclusive 21-day shipping horizon.
/// 排除截至基准日加 21 天（含当天）过期的库存；从第 22 天零时起，按到期时间选择仍有可用数量的首个批次。
ClassMethod Lookup(item As %String, asOf As %String = {..#SnapshotDate}, Output code As %Integer) As %DynamicObject
{
    set code=400
    if (item="")||($length(item)>100)||(item'=$zstrip(item,"<>W")) {
        quit {"error":"A nonempty item identifier of up to 100 characters is required"}
    }
    if asOf'?4N1"-"2N1"-"2N { quit {"error":"asOf must be a valid ISO date (YYYY-MM-DD)"} }
    set day=$zdateh(asOf,3,,,,,,,-1)
    if (day<0)||(day>($zdateh("9999-12-31",3)-22)) {
        quit {"error":"asOf must be a valid ISO date with a representable shipping horizon"}
    }
    set code=200,payload={},payload.item=item,payload.asOf=asOf,payload.cutoff=$zdate(day+21,3)
    do payload.%Set("lot","","null")
    set catalog=##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("crunchco/catalog.json"))
    set payload.catalog=catalog.parts,payload.skipped=[]
    // Preserve the native timestamp and stable tie order. Only rejected rows enter the explanation list.
    // 保留完整到期时间和固定的并列顺序；可用批次仅取首个，其他合格批次不列为跳过。
    &sql(DECLARE itemLots CURSOR FOR
        SELECT COALESCE(lotNumber,uid),expirationDate,siteLocationId,quantity,quantityReserved,quantityUom,quantityReservedUom
        FROM SC_Data.ProductInventory WHERE productId=:item
        ORDER BY expirationDate, COALESCE(lotNumber,uid),siteLocationId,uid)
    &sql(OPEN itemLots)
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    while 1 {
        &sql(FETCH itemLots INTO :lotId,:expiry,:site,:quantity,:reserved,:unit,:reservedUnit)
        if SQLCODE'=0 { quit }
        set reason=..Eligibility(expiry,asOf,quantity,reserved,unit,reservedUnit,.available)
        if (reason="")&&(payload.%GetTypeOf("lot")="object") { continue }
        set lot={},lot.lotId=lotId,lot.expiresOn=$piece(expiry," ",1),lot.warehouse=site
        set lot.available=+available,lot.unit=unit
        if reason="" {
            set lot.expiresAt=expiry,payload.lot=lot
        } else {
            set lot.reason=reason
            do payload.skipped.%Push(lot)
        }
    }
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    &sql(CLOSE itemLots)
    quit payload
}

/// Return a JSON result or a distinct client or server error for the local read-only route.
/// 读取批次查询参数并返回 JSON；输入无效返回 400，读取 SCO 数据异常返回 500。
ClassMethod Serve() As %Status
{
    set %response.ContentType="application/json"
    do %response.SetHeader("Cache-Control","no-store")
    try {
        set item=$get(%request.Data("item",1)),date=$get(%request.Data("asOf",1),..#SnapshotDate)
        if ($data(%request.Data("item",2)))||($data(%request.Data("asOf",2))) {
            set code=400,payload={"error":"Each query parameter must be supplied only once"}
        } else {
            set payload=..Lookup(item,date,.code)
        }
        if code=400 { set %response.Status="400 Bad Request" }
    } catch problem {
        set %response.Status="500 Internal Server Error",payload={"error":"Unable to read SCO inventory"}
    }
    do payload.%ToJSON()
    quit $$$OK
}
}
