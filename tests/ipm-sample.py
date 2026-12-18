#!/usr/bin/env python3
"""Check the packaged sample through its read-only gateway."""

import argparse
import json
import os
from pathlib import Path
from urllib.request import urlopen


def main():
    """Compare served assets and initial SCO projections to the release fixtures."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prior-shipment", type=Path, help="Gateway receipt projection saved before a v1.3 upgrade")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    port = os.environ.get('BASKET_RESCUE_WEB_PORT', '52903')
    base = f'http://127.0.0.1:{port}/basket-rescue/'
    assets = ('dual.js','dual.css','inbound.json','coverage.js','coverage-risk.js','coverage-review.js','coverage-view.js','coverage.css','docs.js',
              'desk.js','desk-rules.js','desk-ai.js','desk.css','sales.json','index.html', 'app.js', 'suppliers.js', 'styles.css', 'command.js', 'command.css',
              'lifecycle.js', 'forecast.js', 'rescue.js', 'i18n.js', 'i18n-command.js', 'i18n-purchase.js', 'i18n-warehouse.js')
    for name in assets:
        route = '' if name == 'index.html' else name
        with urlopen(base + route, timeout=15) as response:
            assert response.read() == (root / 'web' / name).read_bytes(), name
    # 核验真实安装内容，防止归档缺少新版批次字段或匿名入口混入写请求。
    with urlopen(base + 'sales.json',timeout=15) as response:
        sales = json.load(response)
    assert len(sales['lots']) == 120 and len(sales['snapshotHash']) == 64 and sales['totals'][2] == 113
    with urlopen(base + 'openapi.json',timeout=15) as response:
        paths = json.load(response)['paths']
    assert len(paths)==11 and '/inbound.json' in paths and all(set(value)=={'get'} for value in paths.values())
    assert 'coverage-review' not in str(paths)
    with urlopen(base + 'forecast-data', timeout=15) as response:
        assert response.read() == (root / 'data' / 'forecast-replay.json').read_bytes(), 'forecast-replay.json'
    with urlopen(base + 'data', timeout=15) as response:
        snapshot = json.load(response)
    expected_risks = {'BR-LOT-001', 'BR14-A', 'BR14-B', 'BR14-C', 'BR14-UNLINKED'}
    if args.prior_shipment:
        previous = json.loads(args.prior_shipment.read_text())['receipts']
        assert len(previous) == 1 and previous[0]['orderId'] == 'BR-DEMO-001'
        with urlopen(base + 'data?view=receipt&key=' + str(previous[0]['reservationId']), timeout=15) as response:
            assert json.load(response)['receipts'] == previous
        print(f"PASS: {len(previous[0])} original receipt fields preserved for {previous[0]['shipmentId']}")
    else:
        expected_risks.add('BR-DEMO-001')
        assert snapshot['receipts'] == [], snapshot['receipts']
    assert {risk['orderId'] for risk in snapshot['risks']} == expected_risks, snapshot['risks']
    shelf = snapshot['shelfOrder']
    expected = dict(orderId='BR-LOT-001', onHand=713, eligible=233, excluded=480, required=273, shortfall=40)
    for key, value in expected.items():
        assert shelf[key] == value, (key, shelf[key], value)
    with urlopen(base + 'allocation', timeout=15) as response:
        allocation = json.load(response)
    assert allocation['recorded'] and allocation['recommendation'] == 'transfer', allocation
    assert (allocation['wait']['wholeOrders'], allocation['transfer']['wholeOrders']) == (1, 2), allocation
    # Check the warehouse projections exposed by the installed gateway.
    with urlopen(base + 'data?view=warehouse', timeout=15) as response:
        warehouse = json.load(response)
    assert int(warehouse['shortLife']) == 54
    assert warehouse['weather']['active'] and warehouse['weather']['issueId']
    with urlopen(base + 'suppliers', timeout=15) as response:
        suppliers = json.load(response)
    assert suppliers['totals']['due'] == 1267 and suppliers['totals']['onTime'] == 1006
    print('PASS: warehouse overview, active humidity issue and supplier performance')
    print('PASS: installed web assets, native shortage alerts, shelf-life balances and allocation replay')


if __name__ == '__main__':
    main()
