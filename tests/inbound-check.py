"""核对四表投影，保证在途行与库存始终分开。"""
import csv
import json
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root))
import forecast
import inbound

tables = forecast.read_inputs()
rows = inbound.build(tables)
assert rows == json.loads((root / 'web/inbound.json').read_text())['rows']
assert len(rows) == len({r['id'] for r in rows}) == 21
assert all(r['eta'] < forecast.SNAPSHOT for r in rows[:9])
for sku, totals in [('PART001', [(4,1080),(1,117),(5,1251),(0,0)]),
                    ('PART004', [(5,1280),(0,0),(5,1010),(1,251)])]:
    buckets = [[] for _ in totals]
    for r in rows:
        if r['sku'] == sku:
            eta = r['eta']
            index = 0 if eta < forecast.SNAPSHOT else 1 if eta == forecast.SNAPSHOT else 2 if eta <= '2026-12-16' else 3
            buckets[index].append(r['qty'])
    assert [(len(b), sum(b)) for b in buckets] == totals

if len(sys.argv)>1:
    with open(sys.argv[1], encoding='utf-8-sig') as f:
        expected = {(r[0],r[2],int(r[3]),r[4],r[5],r[6]) for r in list(csv.reader(f))[1:]}
    assert expected == {(r['sku'],r['eta'],r['qty'],r['supplier'],r['line'],r['id']) for r in rows}

# 从已知运输记录构造重复行、拆分发运、未知 ETA 及跨仓冲突。
sample = rows[0]
case = {name:[next(dict(r) for r in tables[name] if r['ID']==sample[key])]
        for name,key in [('purchaseOrders','po'),('purchaseOrderLines','line'),
                         ('supplyShipments','shipment'),('supplyShipmentLines','id')]}
shipment = case['supplyShipments'][0]
line = case['supplyShipmentLines'][0]
shipment['ETA'] = ''
case['supplyShipmentLines'].append(dict(line,ID='split',Quantity='1'))
assert len(inbound.build(case))==2 and inbound.build(case)[0]['eta']==''
shipment['DeliveryDate'] = forecast.SNAPSHOT
assert inbound.build(case)==[]
shipment['DeliveryDate'] = ''
for record,key,bad in [(line,'ID','split'),(line,'Quantity','-1'),(line,'UoM','kg'),(line,'OrderId','other'),
                       (line,'ProductId','other'),(shipment,'SupplierId','other'),(shipment,'DestinationId','other')]:
    value=record[key]
    record[key]=bad
    try:
        inbound.build(case)
    except ValueError:
        pass
    else:
        raise AssertionError(key)
    finally:
        record[key]=value
print('BR18_INBOUND_OK 21 shipments 9 overdue, split, missing ETA and conflict checks')
