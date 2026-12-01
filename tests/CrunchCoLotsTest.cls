Class BasketRescue.CrunchCoLotsTest Extends %RegisteredObject
{

/// Test the official snapshot, expiration boundary, tie order and reservations inside a rolled-back transaction.
/// 在回滚事务中验证即时库存、官方数据、并列顺序和预留。
ClassMethod Run()
{
    set depth=$tlevel
    tstart
    try {
        do ..Check(##class(%Dictionary.CompiledClass).%ExistsId("BasketRescue.CrunchCoLots"),"SCO lot lookup is installed")
        set n=##class(BasketRescue.CrunchCoLots).ImportFile("/basket/data/crunchco/productInventory.csv")
        do ..Check(n=120,"all 120 official rows processed")
        set pick=##class(BasketRescue.CrunchCoLots).Lookup("PART004")
        do ..Check(pick.asOf="2026-12-11","snapshot clock")
        do ..Check(pick.cutoff="2027-01-01","inclusive exclusion covers day 21")
        do ..Check(pick.lot.lotId="7c6c1fec-05e8-4c04-864c-c1be8d6d942e","official day-21 lot excluded")
        do ..Check((pick.lot.available=93)&&(pick.lot.warehouse="LOC-WARE-001")&&(pick.lot.unit="Each"),"official quantities and location")
        do ..Check(pick.lot.expiresAt="2027-01-04 16:46:00","source timestamp retained")
        do ..Check(pick.%GetTypeOf("catalog")="array","official product catalog returned")
        do ..Check(pick.catalog.%Size()=16,"catalog contains every stocked component")
        do ..Check(pick.catalog.%Get(3).name="Gingerbread Cookies (10 ct)","official product master label")
        do ..Check(pick.skipped.%Size()=5,"only ineligible official lots are reported")
        set rejected=pick.skipped.%Get(0)
        do ..Check((rejected.reason="expired")&&(rejected.available=320),"expired official quantity and reason")
        set rejected=pick.skipped.%Get(4)
        do ..Check((rejected.reason="short-life")&&(rejected.expiresOn="2027-01-01"),"day 21 reason")
        set pick=##class(BasketRescue.CrunchCoLots).Lookup("PART002")
        do ..Check(pick.lot.lotId="1c9129bd-4003-4e36-a232-46e49e7400e1","official day-22 lot selected")
        set row=##class(SC.Data.ProductInventory).uidIndexOpen(pick.lot.lotId)
        set row.quantityReserved=1560
        $$$ThrowOnError(row.%Save())
        set n=##class(BasketRescue.CrunchCoLots).ImportFile("/basket/data/crunchco/productInventory.csv")
        set pick=##class(BasketRescue.CrunchCoLots).Lookup("PART002")
        do ..Check(pick.lot.lotId="a19888ce-e9a9-4f0a-8783-a5829e81bd03","reinstall preserves reservations and skips fully reserved lots")

        do ..Fixture("BR-LOT-TEST-ZERO","2027-01-02 00:00:00",0,0)
        do ..Fixture("BR-LOT-TEST-EXPIRED","2026-12-10 23:59:59",10,0)
        do ..Fixture("BR-LOT-TEST-BOUND","2027-01-01 23:59:59",10,0)
        do ..Fixture("BR-LOT-TEST-MIXED","2027-01-02 00:00:30",8,1,"Case")
        do ..Fixture("BR-LOT-TEST-B","2027-01-02 01:00:00",8,1)
        do ..Fixture("BR-LOT-TEST-A","2027-01-02 01:00:00",8,2)
        set pick=##class(BasketRescue.CrunchCoLots).Lookup("BR-LOT-TEST")
        do ..Check((pick.lot.lotId="BR-LOT-TEST-A")&&(pick.lot.available=6),"stable ties and free stock in the same unit")
        set expected("BR-LOT-TEST-BOUND")="short-life",expected("BR-LOT-TEST-EXPIRED")="expired"
        set expected("BR-LOT-TEST-MIXED")="unit-mismatch",expected("BR-LOT-TEST-ZERO")="no-stock"
        do ..Check(pick.skipped.%Size()=4,"later eligible lots do not appear among rejections")
        set it=pick.skipped.%GetIterator()
        while it.%GetNext(.i,.entry) {
            do ..Check(entry.reason=$get(expected(entry.lotId)),"correct skip reason for "_entry.lotId)
            kill expected(entry.lotId)
        }
        do ..Check('$data(expected),"all rejected fixtures explained")
        set reason=##class(BasketRescue.CrunchCoLots).Eligibility("2027-01-02","2026-12-11",10,10,"Each","Each",.available)
        do ..Check((reason="reserved")&&(available=0),"shared rule explains exhausted reservation")
        set reason=##class(BasketRescue.CrunchCoLots).Eligibility("2027-01-02","2026-12-11",10,2,"Each","Each",.available)
        do ..Check((reason="")&&(available=8),"same shared rule for order authorizations")
        set pick=##class(BasketRescue.CrunchCoLots).Lookup("BR-LOT-TEST","2026-12-12")
        do ..Check(pick.%GetTypeOf("lot")="null","no eligible lot returns JSON null")
        set pick=##class(BasketRescue.CrunchCoLots).Lookup("UNKNOWN-LOT-TEST")
        do ..Check(pick.%GetTypeOf("lot")="null","unknown item returns JSON null")
        do ..Check((pick.skipped.%Size()=0)&&(pick.catalog.%Size()=16),"unknown item still returns catalog")
        for date="2026-02-29","2026-13-01","bad","9999-12-31" {
            set pick=##class(BasketRescue.CrunchCoLots).Lookup("PART002",date,.code)
            do ..Check(code=400,"reject invalid date "_date)
        }
        set pick=##class(BasketRescue.CrunchCoLots).Lookup(" ","2026-12-11",.code)
        do ..Check(code=400,"missing item")
        trollback 1
    } catch problem {
        if $tlevel>depth { trollback 1 }
        throw problem
    }
    write "PASS: official inventory, 21-day boundary, zero and reserved stock, ties, validation and replay",!
}

/// Create independent fixture lots using the native SCO reservation fields.
/// 使用原生 SCO 库存字段创建独立测试批次。
ClassMethod Fixture(id, expiry, qty, reserved, reservedUnit = "")
{
    set row=##class(SC.Data.ProductInventory).%New()
    set row.uid=id,row.lotNumber=id,row.productId="BR-LOT-TEST",row.siteLocationId="BR-TEST"
    set row.expirationDate=expiry,row.quantity=qty,row.quantityReserved=reserved,row.quantityUom="Each"
    set row.quantityReservedUom=reservedUnit
    $$$ThrowOnError(row.%Save())
}

/// Raise a labeled failure for the smoke runner.
/// 向冒烟测试报告带描述的失败。
ClassMethod Check(condition, label)
{
    if 'condition { throw ##class(%Exception.General).%New("Failed: "_label) }
}
}
