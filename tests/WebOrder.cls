/// Maintain the isolated stock used for the operator walkthrough.
Class BasketRescue.WebOrder Extends %RegisteredObject
{
/// Create the test order once, or move one competing reservation before confirmation.
ClassMethod Run(action As %String)
{
    set id="BR-WEB-001", spec=##class(BasketRescue.Transfer).ForOrder(id,.inv)
    if action="init" {
        set sample=##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("order.json")), sample.orderId=id
        set sc=##class(BasketRescue.Import).Load(sample)
        $$$ThrowOnError(sc)
        do ##class(BasketRescue.Transfer).Seed(spec,inv),##class(BasketRescue.Demo).Refresh()
    }
    if (action="hold")!(action="release") {
        set before=$select(action="hold":20,1:21), after=$select(action="hold":21,1:20)
        &sql(UPDATE SC_Data.ProductInventory SET quantityReserved=:after WHERE uid=:inv AND quantity=60 AND quantityReserved=:before)
        if (SQLCODE<0)!(%ROWCOUNT'=1) {throw ##class(%Exception.General).%New("Stock differs from the unconfirmed fixture")}
    }
    &sql(SELECT quantity,quantityReserved INTO :onHand,:reserved FROM SC_Data.ProductInventory WHERE uid=:inv)
    if SQLCODE'=0 {throw ##class(%Exception.General).%New("Missing fixture inventory")}
    &sql(SELECT COUNT(*) INTO :count FROM BasketRescue.Reservation WHERE OrderKey=:id)
    if SQLCODE'=0 {throw ##class(%Exception.General).%New("Unable to count receipts")}
    write !,id," on-hand=",onHand," reserved=",reserved," available=",onHand-reserved," receipts=",count,!
}
}
