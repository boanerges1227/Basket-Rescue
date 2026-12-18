"""从固定的比赛数据生成只读销售行投影，授权信息见 data/crunchco/LICENSE。"""
import csv
import hashlib
import json
import re
from collections import defaultdict
from datetime import date, datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DATA = ROOT / 'data/crunchco'
FILES = ['salesOrders','salesOrderLines','salesShipments','salesShipmentLines','BOM','productInventory']
DAY = '2026-12-11'
CUTOFF = (date.fromisoformat(DAY) + timedelta(days=21)).isoformat()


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


def index(rows, key='ID'):
    """六张表逐表检查主键，冲突时拒绝重复累计。"""
    result = {r[key]:r for r in rows}
    if len(rows) != len(result) or not all(result):
        raise ValueError('duplicate or empty source id')
    return result


def quantity(raw):
    """原始库存包含 480.0 一类整数值，禁止截断小数或让浏览器丢失精度。"""
    if re.fullmatch(r'[0-9]{1,16}(?:\.0+)?', raw or ''):
        n = int(raw.split('.')[0])
        if n < 2**53:
            return n
    return None


def valid_time(raw):
    """用仓库本地日期比较，不对原始时刻作时区转换。"""
    try:
        return datetime.fromisoformat(raw).date().isoformat() == raw[:10]
    except (TypeError, ValueError):
        return False


def recipes(rows):
    """标准配方要求每个组件唯一且用量为正，不能通过跳过坏行减少需求。"""
    bom = defaultdict(dict)
    for item in index(rows, 'bomid').values():
        if item['Is Alternate'] == 'YES':
            continue
        product, part = item['ProductId'], item['ItemId']
        n = quantity(item['Quantity'])
        if not (product and part and n and item['Is Alternate'] == 'NO' and item['Unit of Measure'].upper() == 'EACH'):
            raise ValueError('invalid BOM')
        if part in bom[product]:
            raise ValueError('duplicate BOM component')
        bom[product][part] = n
    return bom


def inventory(rows, issues):
    """保留原批次和时刻用于等待试算，旧页面的合格库存仍按业务日计算。"""
    eligible = defaultdict(int)
    lots = []
    for key, lot in index(rows, 'id').items():
        sku, warehouse = lot['ProductId'], lot['LocationId']
        expires, unit, qty = lot['ExpirationDate'], lot['UoM'], quantity(lot['Quantity'])
        if not (sku and warehouse and valid_time(expires) and unit.upper() == 'EACH') or qty is None:
            issues.append(dict(code='lot', id=key))
            continue
        lots.append(dict(id=key, sku=sku, warehouse=warehouse, expires=expires, unit=unit, qty=qty))
        if expires[:10] > CUTOFF:
            eligible[sku] += qty
    # 日期视为仓库零点。统一解析 T 与空格分隔的时刻，仅用作排序，不改原始字段。
    return sorted(lots, key=lambda lot:(datetime.fromisoformat(lot['expires']).replace(tzinfo=None), lot['id'])), eligible


def project(tables):
    """按销售行累计业务日已发生的发运，保留原始发运凭据与异常原因。"""
    orders = index(tables['salesOrders'])
    shipments = index(tables['salesShipments'])
    lines = index(tables['salesOrderLines'])
    history, issues = defaultdict(list), []
    bom = recipes(tables['BOM'])
    lots, stock = inventory(tables['productInventory'], issues)
    for x in index(tables['salesShipmentLines']).values():
        line, ship = lines.get(x['OrderLineId']), shipments.get(x['ShipmentId'])
        order = orders.get(x['OrderId'])
        qty = quantity(x['Quantity'])
        code = None
        if (not ship or not line or not order or line['OrderId'] != x['OrderId']
                or line['ProductId'] != x['ProductId'] or ship['CustomerId'] != order['CustomerId']):
            code = 'link'
        elif line['UoM'].upper() != 'EACH' or x['UoM'].upper() != 'EACH':
            code = 'unit'
        elif not valid_time(ship['ShipDate']) or qty is None:
            code = 'invalid'
        if code:
            # 关联冲突时，两边订单都需核实。不能仅排除一张错误的发运行。
            affected = {x['OrderId']}
            if line:
                affected.add(line['OrderId'])
            for order_id in sorted(affected):
                issues.append(dict(code=code, id=x['ID'], order=order_id, line=x['OrderLineId'], shipment=x['ShipmentId']))
        elif ship['ShipDate'][:10] <= DAY:
            history[line['ID']].append([x['ID'], ship['ID'], ship['ShipDate'], qty])
    out = []
    for key, line in lines.items():
        order = orders.get(line['OrderId'])
        if not order:
            issues.append(dict(code='link', id=key, line=key, order=line['OrderId']))
            continue
        needed = quantity(line['Quantity'])
        movements = sorted(history[key], key=lambda m:(m[2], m[0]))
        sent = sum(m[3] for m in movements)
        code = None
        if not needed or not order['CustomerId'] or not all(valid_time(order[f]) for f in ('RequestShipDate','CommittedShipDate')):
            code = 'invalid'
        elif line['UoM'].upper() != 'EACH':
            code = 'unit'
        elif line['ProductId'] not in bom:
            code = 'recipe'
        elif sent > needed:
            code = 'over'
        if code:
            issues.append(dict(code=code, id=key, line=key, order=order['ID']))
        out.append(dict(id=key, order=order['ID'], store=order['CustomerId'], sku=line['ProductId'], unit=line['UoM'],
                        requested=order['RequestShipDate'], promised=order['CommittedShipDate'],
                        demand=needed, sent=sent, open=max(0, needed-sent) if needed else None, history=movements))
    out.sort(key=lambda x:(x['requested'], x['order'], x['id']))
    blocked = {i.get('order') for i in issues}
    due = [x for x in out if x['order'] not in blocked and x['requested'][:10] <= DAY]
    return dict(day=DAY, lines=out, issues=issues, bom=bom, stock=stock, lots=lots,
                totals=[len(due),len({x['order'] for x in due}),len({x['order'] for x in due if x['open']})])


def build():
    """六张表校验通过后，用含版本及逐文件 SHA-256 的清单摘要标识快照。"""
    doc = project(read())
    manifest = (DATA/'sales-sources.json').read_bytes()
    doc['source'] = json.loads(manifest)['commit']
    doc['snapshotHash'] = hashlib.sha256(manifest).hexdigest()
    return doc


def write_web():
    """独立校验两份清单，保留原销售指纹及旧单据重算口径。"""
    import forecast
    import inbound
    sales = build()
    rows = inbound.build(forecast.read_inputs(), DAY)
    digest = hashlib.sha256((DATA/'supplier-sources.json').read_bytes()).hexdigest()
    for name, body in [('sales', sales), ('inbound', dict(day=DAY, manifest=digest, rows=rows))]:
        (ROOT/'web'/(name+'.json')).write_text(json.dumps(body,separators=(',',':')))


if __name__=='__main__':
    write_web()
