"""Build the public, read-only rehearsal site. 仅打包公开演练数据和工作台静态资源。"""
import csv
import json
import shutil
from collections import defaultdict
from pathlib import Path
from export import ROOT, OUT, save

DATA = ROOT / 'data' / 'crunchco'
WEB = ROOT / 'web'


def records(name):
    """Read pinned public inputs. 读取已固定版本的公开样本。"""
    with (DATA/(name+'.csv')).open(encoding='utf-8') as stream:
        return list(csv.DictReader(stream))


def details():
    """Reconcile line-level history to the SCO projection. 按订单行时间累计到货量，逐单核对 SCO 结果。"""
    reports = json.loads((OUT/'suppliers.json').read_text())
    orders = {o['order']:dict(o, supplier=s, asOf=v['asOf'], lines=[], completedOn='')
              for s,v in reports.items() if s for o in v['orders']}
    ships = {r['ID']:r for r in records('supplyShipments')}
    receipts = defaultdict(list)
    for r in records('supplyShipmentLines'):
        ship = ships[r['ShipmentId']]
        receipts[r['OrderLineId']].append(dict(receipt=r['ID'],shipment=ship['ID'],quantity=int(r['Quantity']),
            delivered=ship['DeliveryDate'],eta=ship['ETA'],status=ship['Status']))
    for line in sorted(records('purchaseOrderLines'),key=lambda r:int(r['lineNumber'])):
        order = orders[line['OrderId']]
        needed = int(line['Quantity'])
        history = sorted(receipts[line['ID']],key=lambda r:(r['delivered'] or '9999',r['receipt']))
        received = by_due = 0
        for receipt in history:
            day = receipt['delivered'][:10]
            if day and day <= order['asOf']:
                if received < needed <= received + receipt['quantity']:
                    order['completedOn'] = max(day, order['completedOn'])
                received += receipt['quantity']
                if day <= order['requested']:
                    by_due += receipt['quantity']
        order['lines'].append(dict(line=line['ID'],sku=line['ProductId'],unit=line['UoM'],required=needed,
            received=received,byDue=by_due,outstanding=max(0,needed-received),receipts=history))
    for o in orders.values():
        if not o['lines'] or any(line['outstanding'] for line in o['lines']):
            o['completedOn']=''
        status = ('future' if o['requested'] > o['asOf'] else 'outstanding' if not o['completedOn']
                  else 'late' if o['completedOn'] > o['requested'] else 'on-time')
        if status != o['status']:
            raise ValueError(o['order'])
    save('details',orders)


def inventory():
    """Order inventory as in CrunchCoLots.Lookup. 按过期时间、批次、仓库排序。"""
    lots = defaultdict(list)
    for row in records('productInventory'):
        lots[row['ProductId']].append(dict(lotId=row['id'], expiresAt=row['ExpirationDate'],
            expiresOn=row['ExpirationDate'][:10], warehouse=row['LocationId'],
            available=float(row['Quantity']),unit=row['UoM']))
    for rows in lots.values():
        rows.sort(key=lambda r:(r['expiresAt'],r['lotId'],r['warehouse']))
        assert min(r['available'] for r in rows)>=0
    save('inventory',lots)
    save('catalog',json.loads((DATA/'catalog.json').read_text())['parts'])


def build():
    """Share the original UI and isolate the read transport. 复用工作台界面并隔离样本请求。"""
    import subprocess, sys
    subprocess.run([sys.executable, str(ROOT/"sales.py")],check=True)
    shutil.copy(WEB/"sales.json",OUT)
    shutil.copy(WEB/"inbound.json",OUT)
    details()
    inventory()
    shutil.copy(ROOT/'data'/'forecast-replay.json', OUT/'forecast.json')
    shutil.copy(DATA/'LICENSE',OUT/'CrunchCo-LICENSE.txt')
    shutil.copy(ROOT/'LICENSE',OUT/'LICENSE.txt')
    shutil.copy(ROOT/'tableau'/'BasketRescue.twbx', OUT)
    shutil.copy(ROOT/'demo'/'replay.js',OUT)
    (OUT/'.nojekyll').touch()
    for file in WEB.iterdir():
        if file.suffix not in ('.css','.js','.html'):
            continue
        text=file.read_text(encoding='utf-8')
        if file.suffix=='.html':
            text=text.replace('src="./i18n.js"></script>', 'src="./i18n.js"></script>\n  <script defer src="./replay.js"></script>')
            text=text.replace('./docs"', './docs.html"').replace('Read-only · SCO / SC','SCO replay · Sample data only')
            text=text.replace('<main id="workspace"', '''<div class="demo-bar"><span>Read-only SCO replay</span>
              <a href="#/suppliers">Review suppliers</a><a href="#/rescue">Multi-order rescue</a>
              <a href="./BasketRescue.twbx">Tableau ↗</a><a href="./docs.html">API explorer</a>
              </div><main id="workspace"''')
        if file.suffix=='.js':
            text=text.replace('await fetch(', 'await window.readSample(')
        if file.name=='app.js':
            text=text.replace('href="${escape(url)}"','href="./docs.html?item=${key(item)}&amp;asOf=${key(asOf)}"')
        if file.name=='styles.css':
            text+='\n.demo-bar{display:flex;flex-wrap:wrap;justify-content:center;gap:10px 22px;padding:12px;font-size:14px;color:var(--rc-amber);background:#122638}\n'
            text+='[data-native-warehouse],a[href^="/api/"],a[href="#/warehouse/live"]{display:none!important}\n'
        (OUT/file.name).write_text(text,encoding='utf-8')


if __name__=='__main__':
    build()
