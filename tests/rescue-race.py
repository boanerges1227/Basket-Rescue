#!/usr/bin/env python3
"""Post competing native reservations in a disposable SCO rehearsal and replay the winning decision."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import subprocess
from threading import Barrier


def session(container, statement, **values):
    """Pass identifiers as data and extract the explicit completion marker from a separate IRIS session."""
    cmd = ["docker", "exec", "-i"]
    for key, value in values.items():
        cmd += ["-e", f"BR_{key}={value}"]
    cmd += [container, "iris", "session", "IRIS", "-U", "SC"]
    script = ' try { ' + statement + ' write !,"BR_RESULT ",result.%ToJSON(),! } catch e {write !,e.DisplayString(),! zhalt 1}\n halt\n'
    out = subprocess.run(cmd, input=script, text=True, capture_output=True, timeout=45)
    for line in out.stdout.splitlines():
        if out.returncode == 0 and line.startswith("BR_RESULT "):
            return json.loads(line[len("BR_RESULT "):])
    raise RuntimeError(out.stdout + out.stderr)


def run(container):
    """Use the three exercise orders only, leaving the shipment, customer receipt and audit trail available for inspection."""
    def read(statement, **args):
        return session(container, statement, **args)

    def quote(order, decision):
        return read('set result=##class(BasketRescue.Transfer).WebAction("quote",$system.Util.GetEnviron("BR_ORDER"),"",$system.Util.GetEnviron("BR_DECISION"))', ORDER=order, DECISION=decision)

    def freeze(order):
        return read('set o=$system.Util.GetEnviron("BR_ORDER"),p=##class(BasketRescue.RescueDecision).Preview("",o),cmd={"budget":null},cmd.version=p.version,cmd.pinned=o,cmd.strategy=p.recommended,result=##class(BasketRescue.RescueDecision).Save(cmd,o,"Race QA")', ORDER=order)

    def confirm(order, plan, decision):
        return read('set result=##class(BasketRescue.Transfer).WebAction("confirm",$system.Util.GetEnviron("BR_ORDER"),$system.Util.GetEnviron("BR_PLAN"),$system.Util.GetEnviron("BR_DECISION"))', ORDER=order, PLAN=plan, DECISION=decision)

    preview = read('set result=##class(BasketRescue.RescueDecision).Preview()')
    stock = next(s for s in preview["impact"]["stock"] if s["inventoryId"] == "BR14-DONOR-STOCK")
    assert (stock["onHand"], stock["reserved"]) == (10, 0), "Use an unused exercise donor"
    assert sorted(o["orderId"] for o in preview["spec"]["orders"]) == ["BR14-A", "BR14-B", "BR14-C"]
    old = freeze("BR14-B")["id"]
    original = quote("BR14-B", old)
    assert original["status"] == "quoted", original

    # Mimic a stock count after two operators have seen the original plan.
    read('set r=##class(SC.Data.ProductInventory).uidIndexOpen("BR14-DONOR-STOCK"),r.quantity=5,s=r.%Save() if $system.Status.IsError(s) {throw ##class(%Exception.StatusException).CreateFromStatus(s)} set result={}')
    assert quote("BR14-B", old)["reason"] == "decision-changed"
    assert confirm("BR14-B", original["planId"], old)["status"] == "requote"

    ids = {order: freeze(order)["id"] for order in ("BR14-B", "BR14-C")}
    plans = {order: quote(order, decision) for order, decision in ids.items()}
    assert all(q["status"] == "quoted" and q["quantity"] == 5 and q["freightCNY"] == 10 for q in plans.values()), plans
    barrier = Barrier(2)

    def compete(order):
        """Start the two native confirmations together on different sales orders sharing one donor."""
        barrier.wait(timeout=10)
        return order, confirm(order, plans[order]["planId"], ids[order])

    with ThreadPoolExecutor(max_workers=2) as pool:
        results = dict(pool.map(compete, plans))
    assert sorted(r["status"] for r in results.values()) == ["confirmed", "requote"], results
    winner = next(o for o, r in results.items() if r["status"] == "confirmed")
    receipt = results[winner]["reservationId"]
    replay = confirm(winner, plans[winner]["planId"], ids[winner])
    assert replay["status"] == "replayed" and replay["reservationId"] == receipt, replay
    counters = read('set inv=##class(SC.Data.ProductInventory).uidIndexOpen("BR14-DONOR-STOCK",0),result={},result.reserved=+inv.quantityReserved,rs=##class(%SQL.Statement).%ExecDirect(,"SELECT COUNT(*) AS N FROM BasketRescue.Reservation WHERE OrderKey IN (\'BR14-B\',\'BR14-C\')") do rs.%Next() set result.count=+rs.N')
    assert counters == {"reserved": 5, "count": 1}, counters

    # Follow the native transfer through to shipment and record signed customer acceptance.
    movement = read('set o=$system.Util.GetEnviron("BR_ORDER"),r=$system.Util.GetEnviron("BR_RECEIPT") for a="ship","receive","assemble","dispatch" { set result=##class(BasketRescue.Transfer).WebAction(a,o,r) if result.error\'="" {throw ##class(%Exception.General).%New(result.error)} }', ORDER=winner, RECEIPT=receipt)
    assert movement["basketsAssembled"] == 5 and movement["stage"] == "Dispatched", movement
    claimed = read('set o=$system.Util.GetEnviron("BR_ORDER"),cmd={"action":"claim","expectedVersion":0,"requestId":"race-claim"},result=##class(BasketRescue.Lifecycle).Post(o,cmd,"Race QA")', ORDER=winner)
    assert claimed["status"] == "posted", claimed
    pod = read('set o=$system.Util.GetEnviron("BR_ORDER"),p=##class(BasketRescue.Lifecycle).Report(o),cmd={"action":"pod","outcome":"accepted","requestId":"race-pod","reference":"LOCAL-POD-140","minute":100,"quantity":5},cmd.expectedVersion=p.version,cmd.line=p.lines.%Get(0).id,result=##class(BasketRescue.Lifecycle).Post(o,cmd,"Race QA")', ORDER=winner)
    assert "error" not in pod, pod
    history = read('set result=##class(BasketRescue.RescueDecision).Read($system.Util.GetEnviron("BR_ID"))', ID=ids[winner])
    actual = next(o for o in history["actual"] if o["order"] == winner)
    assert actual["receivedQty"] == 5 and actual["shipmentId"] == movement["shipmentId"], actual
    assert actual["stage"] == "Delivered" and actual["lines"][0]["pod"], actual
    assert history["preview"]["version"] != read('set result=##class(BasketRescue.RescueDecision).Preview()')["version"]
    print(json.dumps({"winner": winner, "competitors": {o:r["status"] for o,r in results.items()}, "reserved": counters, "receipt": receipt, "shipment": actual["shipmentId"], "signed": actual["receivedQty"], "decision": ids[winner]}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--post-in-disposable-container", required=True, metavar="CONTAINER", help="Post exercise shipments in this fresh v1.4 test database")
    run(parser.parse_args().post_in_disposable_container)
