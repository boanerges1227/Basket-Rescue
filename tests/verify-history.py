"""只读复核现有并发验收结果。网络超时后可重新核实，不重放库存和签收动作。"""
import sys
import json
import runpy
from pathlib import Path

session=runpy.run_path(str(Path(__file__).with_name('rescue-race.py')))['session']
container=sys.argv[1]
keys=session(container,'set result=[],rs=##class(%SQL.Statement).%ExecDirect(,"SELECT DecisionKey FROM BasketRescue.RescueDecision") while rs.%Next() { do result.%Push(rs.%Get("DecisionKey")) }')
current=session(container,'set result=##class(BasketRescue.RescueDecision).Preview()')
found=[]
for key in keys:
    saved=session(container,'set result=##class(BasketRescue.RescueDecision).Read($system.Util.GetEnviron("BR_ID"))',ID=key)
    for order in saved['actual']:
        if order['stage']=='Delivered' and order['order']==saved['preview']['pinned']:
            assert order['receivedQty']==5 and order['lines'][0]['pod']
            assert saved['preview']['version']!=current['version']
            found.append(dict(winner=order['order'],signed=order['receivedQty'],shipment=order['shipmentId'],decision=key))
assert found
assert len(set(x['winner'] for x in found))==1
print(json.dumps(found[-1]))
