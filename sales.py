"""从固定的比赛数据生成只读销售行投影，授权信息见 data/crunchco/LICENSE。"""
import csv
import hashlib
import json
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DATA = ROOT / 'data/crunchco'
FILES = ['salesOrders','salesOrderLines','salesShipments','salesShipmentLines','BOM','productInventory']
DAY = '2026-12-11'


def read():
    """按版本清单检查内容，避免同名的新快照悄悄改变历史结果。"""
    pinned = json.loads((DATA/'sales-sources.json').read_text())
    tables = {}
    for name in FILES:
        path = DATA/(name+'.csv')
        if hashlib.sha256(path.read_bytes()).hexdigest()!=pinned['files'][name]:
            raise ValueError(name+' checksum')
        with path.open(encoding='utf-8-sig',newline='') as stream:
            tables[name]=list(csv.DictReader(stream))
    return tables


def index(rows):
    """主键冲突时拒绝重复累计。"""
    result={r['ID']:r for r in rows}
    if len(rows)!=len(result):
        raise ValueError('duplicate source id')
    return result


def project(tables):
    """按销售行累计业务日已发生的发运，保留原始发运凭据与异常原因。"""
    orders=index(tables['salesOrders'])
    shipments=index(tables['salesShipments'])
    lines=index(tables['salesOrderLines'])
    history=defaultdict(list)
    issues=[]
    for x in index(tables['salesShipmentLines']).values():
        line=lines.get(x['OrderLineId'])
        ship=shipments.get(x['ShipmentId'])
        code=None
        if not ship or not line or not orders.get(line['OrderId']) or line['OrderId']!=x['OrderId'] or line['ProductId']!=x['ProductId']:
            code='link'
        elif line['UoM']!=x['UoM']:
            code='unit'
        elif not ship['ShipDate'] or int(x['Quantity'])<0:
            code='invalid'
        if code:
            issues.append(dict(code=code,id=x['ID'],line=x['OrderLineId'],shipment=x['ShipmentId']))
        elif ship['ShipDate'][:10]<=DAY:
            history[line['ID']].append([x['ID'],ship['ID'],ship['ShipDate'],int(x['Quantity'])])
    # 仅允许使用同单位、效期大于 21 天的批次。组件清单只作核对，不据此推断采购分配。
    eligible=defaultdict(int)
    for lot in tables['productInventory']:
        if lot['ExpirationDate'][:10]>'2027-01-01' and lot['UoM'].upper()=='EACH':
            eligible[lot['ProductId']]+=float(lot['Quantity'])
    bom=defaultdict(dict)
    for item in tables['BOM']:
        if item['Is Alternate']=='NO' and item['Unit of Measure'].upper()=='EACH':
            bom[item['ProductId']][item['ItemId']]=int(item['Quantity'])
    out=[]
    for key,line in lines.items():
        order=orders.get(line['OrderId'])
        if not order:
            issues.append(dict(code='link',id=key,line=key))
            continue
        needed=int(line['Quantity'])
        movements=sorted(history[key],key=lambda m:(m[2],m[0]))
        sent=sum(m[3] for m in movements)
        if sent>needed:
            issues.append(dict(code='over',id=key,line=key))
        out.append(dict(id=key,order=order['ID'],store=order['CustomerId'],sku=line['ProductId'],
                        requested=order['RequestShipDate'],promised=order['CommittedShipDate'],
                        demand=needed,sent=sent,open=max(0,needed-sent),history=movements))
    out.sort(key=lambda x:(x['requested'],x['order'],x['id']))
    due=[x for x in out if x['requested'] and x['requested']<=DAY]
    return dict(day=DAY,lines=out,issues=issues,bom=bom,stock=eligible,
                totals=[len(due),len({x['order'] for x in due}),len({x['order'] for x in due if x['open']})])


def build():
    """完整重建固定快照。同一批输入重复执行不会增加发运数量。"""
    doc=project(read())
    doc['source']=json.loads((DATA/'sales-sources.json').read_text())['commit']
    return doc


if __name__=='__main__':
    destination=ROOT/'web/sales.json'
    destination.write_text(json.dumps(build(),separators=(',',':')))
