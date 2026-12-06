/// Verify frozen decision replay, scoped confirmation and stale quote handling in the native database.
Class BasketRescue.RescueDecisionTest Extends %RegisteredObject
{

/// Fail the test with the business invariant that no longer holds.
ClassMethod Check(value As %Boolean, message As %String)
{
    if 'value { throw ##class(%Exception.General).%New("Decision: "_message) }
}

/// Mutate an ETA or a lot after quoting. No change to the chosen quantity is needed to invalidate the quote.
ClassMethod Changed(field As %String)
{
    tstart
    try {
        set o="BR14-B",preview=##class(BasketRescue.RescueDecision).Preview(),cmd={"pinned":"","budget":null,"strategy":"whole-orders"},cmd.version=preview.version
        set d=##class(BasketRescue.RescueDecision).Save(cmd,o,"Decision QA")
        do ..Check(d.id'="","eligible decision saved")
        set q=##class(BasketRescue.Transfer).WebAction("quote",o,"",d.id)
        do ..Check(q.status="quoted","current saved decision can quote")
        set wrong=##class(BasketRescue.Transfer).WebAction("confirm",o,q.planId,"")
        do ..Check(wrong.error'="","standalone confirmation cannot reuse a decision-bound quote")
        if field="eta" {
            set s=##class(SC.Data.SupplyShipment).uidIndexOpen("BR14-SHIP")
            set s.estimatedTimeOfArrival="2026-12-18 10:00:00"
            $$$ThrowOnError(s.%Save())
            do ##class(BasketRescue.ForecastETA).Observe(s.uid)
        } else {
            set s=##class(SC.Data.ProductInventory).uidIndexOpen("BR14-DONOR-STOCK")
            set s.expirationDate="2027-01-08 00:00:00"
            $$$ThrowOnError(s.%Save())
        }
        set check=##class(BasketRescue.RescueDecision).Check(d.id,o)
        do ..Check('check.current,field_" changed after preview")
        set stale=##class(BasketRescue.Transfer).WebAction("confirm",o,q.planId,d.id)
        do ..Check((stale.status="requote")&&(stale.reason="decision-changed"),field_" invalidates native confirmation")
        set again=##class(BasketRescue.RescueDecision).Save(cmd,o,"Decision QA"),past=##class(BasketRescue.RescueDecision).Read(d.id)
        do ..Check((again.id=d.id)&&(past.preview.version=preview.version),field_" leaves the original decision recoverable")
        do ..Check('##class(BasketRescue.Reservation).OrderKeyIdxExists(o),"no reservation on stale quote")
        trollback 1
    } catch err { trollback 1 throw err }
}

/// Both mutations roll back before the next scenario starts.
ClassMethod Run()
{
    do ..Changed("eta"),..Changed("lot")
    write !,"PASS: native ETA and lot invalidation, decision-bound confirmation and immutable retries",!
}
}
