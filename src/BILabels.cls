/// 原生看板的中文成员名称和明细状态共用此函数；底层采购、效期、湿度代码保持原值。
Class BasketRescue.BILabels Extends %RegisteredObject
{

/// 仅替换已知业务代码和计量单位；新代码保留原值，避免显示空白或误分类。
ClassMethod Chinese(code As %String) As %String [ SqlProc ]
{
    quit $case(code,"expired":"已过期","short-life":"临期（21 天内）","long-life":"效期超过 21 天","shippable":"可发货","reserved":"已全部预留","no-stock":"无库存","unit-mismatch":"预留单位不符","invalid-date":"到期日无效","invalid-reservation":"预留数量无效","Alert":"告警","Normal":"正常","on-time":"按时收齐","late":"逾期收齐","outstanding":"欠交","future":"未到期","Each":"件",:code)
}
}
