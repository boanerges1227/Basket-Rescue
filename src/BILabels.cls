/// Translate dashboard members and detail statuses while preserving the purchase, shelf-life and humidity codes.
Class BasketRescue.BILabels Extends %RegisteredObject
{

/// Translate known business codes and units. Return unfamiliar codes verbatim.
ClassMethod Chinese(code As %String) As %String [ SqlProc ]
{
    quit $case(code,"expired":"已过期","short-life":"临期（21 天内）","long-life":"效期超过 21 天","shippable":"可发货","reserved":"已全部预留","no-stock":"无库存","unit-mismatch":"预留单位不符","invalid-date":"到期日无效","invalid-reservation":"预留数量无效","Alert":"告警","Normal":"正常","on-time":"按时收齐","late":"逾期收齐","outstanding":"欠交","future":"未到期","Each":"件",:code)
}
}
