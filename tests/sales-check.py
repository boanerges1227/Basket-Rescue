"""独立 SQLite 逐行核对固定 CSV 与界面使用的对账投影。"""
import csv, json, sqlite3, sys
from pathlib import Path
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root))
import sales
db=sqlite3.connect(':memory:')
for name in sales.FILES:
    with (sales.DATA/(name+'.csv')).open() as f:
        reader=csv.reader(f)
        headers=next(reader)
        db.execute(f'CREATE TABLE {name} ('+','.join('"'+x+'"' for x in headers)+')')
        db.executemany(f'INSERT INTO {name} VALUES ('+','.join('?'*len(headers))+')',reader)
sql="""SELECT l.ID, o.ID, o.RequestShipDate, l.Quantity,
       sum(case when s.ShipDate < '2026-12-12' then cast(x.Quantity as integer) else 0 end)
       FROM salesOrders o JOIN salesOrderLines l ON o.ID=l.OrderId
       LEFT JOIN salesShipmentLines x ON x.OrderLineId=l.ID
       LEFT JOIN salesShipments s ON s.ID=x.ShipmentId GROUP BY l.ID"""
doc=sales.build()
assert doc==sales.build()
output=json.loads((root/'web/sales.json').read_text())
assert output==doc
lines={r['id']:r for r in doc['lines']}
due=set()
open_orders=set()
n=0
for key,order,day,qty,shipped in db.execute(sql):
    r=lines[key]
    assert (r['order'],r['demand'],r['sent'],r['open'])==(order,int(qty),shipped,max(0,int(qty)-shipped)),key
    if day<='2026-12-11':
        n+=1
        due.add(order)
        if shipped<int(qty):open_orders.add(order)
assert len(lines)==7161 and len(set(r['order'] for r in lines.values()))==3620
assert [n,len(due),len(open_orders)]==doc['totals']
print('BR16_SALES_SQL_OK',len(lines),doc['totals'],'exceptions',len(doc['issues']))
# 构造未出现的异常，确保未来发运不冲减历史欠交。
sample=sales.read()
x=sample['salesShipmentLines'][0]
x['Quantity']='3'
assert any(i['code']=='over' for i in sales.project(sample)['issues'])
x['UoM']='Wrong'
assert any(i['code']=='unit' for i in sales.project(sample)['issues'])
x['OrderLineId']='missing'
assert any(i['code']=='link' for i in sales.project(sample)['issues'])
sample=sales.read()
for row in sample['salesShipments']: row['ShipDate']='2026-12-12'
assert not any(r['sent'] for r in sales.project(sample)['lines'])
print('BR16_SALES_NEGATIVE_OK')
# 按订单核对分批、多次、未发运与未来到期样例，保留原始行定位。
from collections import defaultdict
grouped=defaultdict(list)
for line in lines.values():
    grouped[line['order']].append(line)
cases=defaultdict(list)
for order, detail in grouped.items():
    sent=sum(r['sent'] for r in detail)
    gap=sum(r['open'] for r in detail)
    ship={m[1] for r in detail for m in r['history'] if m[3]}
    for name,flag in [('zero',not sent),('partial',sent and gap),('split',len(ship)>1),
                      ('done',not gap),('future',detail[0]['requested']>sales.DAY)]:
        if flag:
            cases[name].append((order,sent,gap,len(ship)))
for name,count in dict(zero=434,partial=70,split=638,done=3116,future=407).items():
    assert len(cases[name])==count
    print(name,count,cases[name][0])
