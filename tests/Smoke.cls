Class BasketRescue.Smoke Extends %RegisteredObject
{

/// Run boundary cases in a transaction and roll back the test data, keeping the demo order.
ClassMethod Run()
{
    try {
        set sample = ##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("order.json"))
        set sc = ##class(BasketRescue.Import).Load(sample)
        $$$ThrowOnError(sc)
        set sc = ##class(BasketRescue.Import).Load(sample)
        $$$ThrowOnError(sc)
        set actual = ##class(BasketRescue.Import).Inspect(sample.orderId)
        do ..Check(actual.basketsOrdered = 100, "order quantity")
        do ..Check(actual.shortages.%Size() = 1, "one short component")
        set short = actual.shortages.%Get(0)
        do ..Check(short.sku = "BR-CHOCOLATE", "component")
        do ..Check(short.required = 100, "demand")
        do ..Check(short.available = 60, "stock")
        do ..Check(short.missing = 40, "shortage")
        write actual.%ToJSON(),!

        set originalIssue = ##class(BasketRescue.Demo).FindOpenIssue(sample.orderId)
        do ##class(BasketRescue.Demo).Refresh()
        set replayIssue = ##class(BasketRescue.Demo).FindOpenIssue(sample.orderId)
        set current=##class(BasketRescue.Import).Inspect(sample.orderId,1)
        do ..Check($isobject(replayIssue)=(current.shortages.%Size()>0),"KPI follows signed deliveries")
        if $isobject(originalIssue) { do ..Check(originalIssue.uid=replayIssue.uid,"same SCO issue after replay") }
        tstart
        set sample.basketsOrdered = 101
        set sc = ##class(BasketRescue.Import).Load(sample)
        do ..Check($system.Status.IsError(sc), "conflicting replay rejected")
        set actual = ##class(BasketRescue.Import).Inspect(sample.orderId)
        do ..Check(actual.basketsOrdered=100, "original snapshot preserved")
        set sample.basketsOrdered = 100
        set sample.orderId = "BR-TEST-COVERED"
        set item = sample.components.%Get(0), item.available = 100
        set sc = ##class(BasketRescue.Import).Load(sample)
        $$$ThrowOnError(sc)
        set actual = ##class(BasketRescue.Import).Inspect(sample.orderId)
        do ..Check(actual.shortages.%Size() = 0, "stock exactly meets demand")
        do ..Check(##class(BasketRescue.ShortageCube).Coverage(sample.orderId,"BasketRescue")="Covered", "fully supplied order excluded from KPI")

        set sample.orderId = "BR-TEST-INVALID"
        set item = sample.components.%Get(1), item.perBasket = -1
        set sc = ##class(BasketRescue.Import).Load(sample)
        do ..Check($system.Status.IsError(sc), "invalid quantity rejected")
        trollback
        write "PASS: replay, component quantities, exact stock, invalid input",!
    } catch error {
        if $tlevel trollback
        write error.DisplayString(),!
        zhalt 1
    }
}

/// Raise a labeled error so the integration test can exit with a failure status.
ClassMethod Check(ok As %Boolean, label As %String)
{
    if 'ok { throw ##class(%Exception.General).%New("Failed: "_label) }
}
}
