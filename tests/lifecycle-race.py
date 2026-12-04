#!/usr/bin/env python3
"""验证两个独立 IRIS 会话同时认领及交接时的重放与版本控制。"""
from concurrent.futures import ThreadPoolExecutor
import json
import os
import subprocess
from threading import Barrier
from uuid import uuid4


def session(container, order, program, **inputs):
    """将测试键和 JSON 作为环境传入独立 IRIS 进程，要求有明确的成功标记。"""
    env = dict(os.environ, BR_RACE_ORDER=order, **inputs)
    cmd = ["docker", "exec", "-i", "-e", "BR_RACE_ORDER", container]
    for name in inputs:
        cmd[-1:-1] = ["-e", name]
    cmd += ["iris", "session", "IRIS", "-U", "SC"]
    source = ' set key=$system.Util.GetEnviron("BR_RACE_ORDER")\n try { ' + program + ' } catch err { write !,err.DisplayString(),! zhalt 1 }\n halt\n'
    output = subprocess.run(cmd, input=source, env=env, text=True, capture_output=True, timeout=30)
    payload = next((s[8:] for s in output.stdout.splitlines() if s.startswith("BR_RACE ")), None)
    if output.returncode or payload is None:
        raise RuntimeError(order + "\n" + output.stdout + output.stderr)
    return json.loads(payload)


def concurrent(container, order, left, right):
    """在同一主机屏障后向两个独立数据库连接发出请求。"""
    barrier = Barrier(2)

    def submit(payload):
        barrier.wait(timeout=10)
        return session(container, order, 'set cmd=##class(%DynamicObject).%FromJSON($system.Util.GetEnviron("BR_RACE_INPUT")),r=##class(BasketRescue.Lifecycle).Post(key,cmd,"Alex") write !,"BR_RACE ",r.%ToJSON(),!',
                       BR_RACE_INPUT=json.dumps(payload))

    with ThreadPoolExecutor(max_workers=2) as pool:
        return list(pool.map(submit, [left, right]))


def main():
    """只创建并清理本轮随机订单，在真实会话中检查同一请求号和并发不同请求。"""
    container = subprocess.check_output(["docker", "compose", "ps", "-q", "sco"], text=True).strip()
    key = "BR-LC-RACE-" + uuid4().hex
    create = ('set o=##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("order.json")),o.orderId=key '
              'if ##class(SC.Data.SalesOrder).uidIndexExists(key) { zhalt 1 } '
              'set sc=##class(BasketRescue.Import).Load(o) if $system.Status.IsError(sc) { zhalt 1 } write !,"BR_RACE 1",!')
    session(container, key, create)
    try:
        claim = dict(action="claim", requestId="same", expectedVersion=0)
        replies = concurrent(container, key, claim, claim)
        assert sorted(r["status"] for r in replies) == ["posted", "replayed"], replies
        assert replies[0]["eventId"] == replies[1]["eventId"], replies
        give = dict(action="handoff", expectedVersion=1, reason="Shift change")
        replies = concurrent(container, key, dict(give, owner="Pat", requestId="handoff-A"),
                              dict(give, owner="Sam", requestId="handoff-B"))
        assert sum(r.get("status") == "posted" for r in replies) == 1, replies
        assert sum("error" in r for r in replies) == 1, replies
        state = session(container, key, 'set r=##class(BasketRescue.Lifecycle).Report(key) write !,"BR_RACE ",r.%ToJSON(),!')
        assert state["version"] == 2 and len(state["events"]) == 2 and state["owner"] in ("Pat","Sam"), state
    finally:
        # 仅清理刚才由本运行创建且带随机键的 3 类原生对象和审计数据。
        cleanup = ('tstart  set rs=##class(%SQL.Statement).%ExecDirect(,"DELETE FROM BasketRescue.Component WHERE OrderKey=?",key) '
                   'if rs.%SQLCODE<0 { trollback 1 zhalt 1 } '
                   'set line=##class(SC.Data.SalesOrderLine).uidIndexOpen(key_"-1"),sc=line.%DeleteId(line.%Id()) '
                   'if $system.Status.IsError(sc) { trollback 1 zhalt 1 } '
                   'set o=##class(SC.Data.SalesOrder).uidIndexOpen(key),sc=o.%DeleteId(o.%Id()) '
                   'if $system.Status.IsError(sc) { trollback 1 zhalt 1 } '
                   'kill ^BasketRescueLC(key) tcommit  write !,"BR_RACE 1",!')
        session(container, key, cleanup)
    print("BR_LIFECYCLE_CONCURRENT_OK")


if __name__ == "__main__":
    main()
