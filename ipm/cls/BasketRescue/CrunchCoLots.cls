/// Find the next eligible native SCO inventory lot using the contest snapshot clock.
Class BasketRescue.CrunchCoLots Extends %RegisteredObject
{

Parameter SnapshotDate = "2026-12-11";

/// Import the pinned six-column CSV atomically and preserve subsequent changes to stock and reservations on replay.
/// 在同一事务中校验并导入 120 条批次记录；重放时核对批次属性，保留已发生的库存和预留变化。
ClassMethod ImportFile(path As %String = "") As %Integer
{
    if path="" { set path=##class(BasketRescue.Assets).DataFile("crunchco/productInventory.csv") }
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
    // Compare from midnight on day 22, preserving source timestamps to order picks within each day.
    // 第 21 天全天都在排除范围内；从下一天零时起比较原始时间戳，以确定同一天内的先后顺序。
    set first=$zdate(day+22,3)_" 00:00:00"
    &sql(SELECT TOP 1 COALESCE(lotNumber,uid),expirationDate,siteLocationId,
        quantity-COALESCE(quantityReserved,0),quantityUom
        INTO :lotId,:expiry,:site,:available,:unit
        FROM SC_Data.ProductInventory
        WHERE productId=:item AND expirationDate>=:first
        AND quantity>COALESCE(quantityReserved,0) AND COALESCE(quantityReserved,0)>=0
        AND (COALESCE(quantityReserved,0)=0 OR quantityReservedUom IS NULL OR quantityReservedUom=quantityUom)
        ORDER BY expirationDate, COALESCE(lotNumber,uid),siteLocationId,uid)
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    if SQLCODE=0 {
        set lot={},lot.lotId=lotId,lot.expiresAt=expiry,lot.expiresOn=$piece(expiry," ",1)
        set lot.warehouse=site,lot.available=+available,lot.unit=unit,payload.lot=lot
    }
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
