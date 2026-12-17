"""Export a fresh SCO contest fixture. 仅导出隔离样本，避免发布操作员数据。"""
import csv
import json
import os
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'dist' / 'demo'
BASE = 'http://127.0.0.1:' + os.getenv('BASKET_RESCUE_WEB_PORT', '52873') + '/basket-rescue/'
ORDERS = ['BR-LOT-001', 'BR-DEMO-001', 'BR14-A', 'BR14-B', 'BR14-C', 'BR14-UNLINKED']


def read(route, **params):
    """Read only the local review gateway. 通过本地网关读取 SCO 投影。"""
    with urlopen(BASE + route + '?' + urlencode(params), timeout=45) as response:
        return json.load(response)


def save(name, data):
    """Keep JSON separate from scripts. 将响应保存为独立 JSON 文件。"""
    (OUT / (name + '.json')).write_text(json.dumps(data, separators=(',', ':')), encoding='utf-8')


def suppliers():
    """Reconcile one row per purchase before packaging. 按采购单去重，核对每个供应商的交付结果。"""
    summary = read('suppliers')
    reports = {'': summary}
    rows = []
    for metric in summary['suppliers']:
        key = metric['supplier']
        report = reports[key] = read('suppliers', supplier=key)
        if report['asOf'] != summary['asOf'] or report['supplier'] != key:
            raise ValueError('Inconsistent SCO snapshot')
        for status, column in [('on-time','onTime'), ('outstanding','outstanding'), ('late','late'), ('future','future')]:
            if sum(o['status'] == status for o in report['orders']) != metric[column]:
                raise ValueError((key, status))
        rows.extend((key, o['order'], o['requested'], o['status'], o['warehouse']) for o in report['orders'])
    if len(rows) != 1510 or len(set(r[1] for r in rows)) != 1510 or summary['asOf'] != '2026-12-11':
        raise ValueError('Unexpected sample')
    with (OUT.parent / 'Purchases.csv').open('w', newline='', encoding='utf-8') as out:
        writer = csv.writer(out)
        writer.writerow(['Supplier','Purchase','Requested','Outcome','Warehouse','Orders'])
        writer.writerows((*row,1) for row in rows)
    save('suppliers', reports)
    return rows


def export():
    """Freeze only the clean demo order set. 仅允许无实收、无经办人的演练库。"""
    OUT.mkdir(parents=True, exist_ok=True)
    state = read('data')
    if state['receipts'] or sorted(r['orderId'] for r in state['risks']) != sorted(ORDERS):
        raise ValueError('Use a fresh contest installation')
    save('openapi', read('openapi.json'))
    suppliers()
    data = {k:read('data', view=k) for k in ('warehouse','home','risks','records')}
    for key in ORDERS:
        data['orders/'+key] = read('data', view='orders', key=key)
        life = read('lifecycle', order=key)
        if life.get('owner') or life.get('events') or life.get('movements'):
            raise ValueError('Use a clean rehearsal without operator activity')
        data['lifecycle/'+key] = life
    for mode in ('all','open','exceptions','unassigned'):
        for key in [''] + ORDERS:
            report = read('data', view='command', key=key, filter=mode)
            if any(o.get('owner') for o in report['queue']):
                raise ValueError('Unexpected operator')
            data['command/'+mode+'/'+key] = report
    data['allocation'] = read('allocation')
    save('views', data)
    save('plans',{pin:read('rescue',pinned=pin) for pin in ('','BR14-A','BR14-B','BR14-C')})
    print('Captured warehouse, plans and supplier totals', flush=True)


if __name__ == '__main__':
    export()
