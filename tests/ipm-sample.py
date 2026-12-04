#!/usr/bin/env python3
"""Check the packaged demo at its public gateway. 验证全新 IPM 安装后的只读网关与样例。"""

import json
import os
from pathlib import Path
from urllib.request import urlopen


def main():
    """Compare served assets and initial SCO projections to the release fixtures.

    逐字节比较已安装的网页资源和预测快照，并核实两张告警、货架期库存和共享库存试算。
    """
    root = Path(__file__).resolve().parents[1]
    port = os.environ.get('BASKET_RESCUE_WEB_PORT', '52903')
    base = f'http://127.0.0.1:{port}/basket-rescue/'
    for route, name in [('', 'index.html'), ('app.js', 'app.js'), ('suppliers.js', 'suppliers.js'), ('styles.css', 'styles.css'),
                        ('command.js', 'command.js'), ('command.css', 'command.css'),
                        ('lifecycle.js', 'lifecycle.js'), ('forecast.js', 'forecast.js')]:
        with urlopen(base + route, timeout=15) as response:
            assert response.read() == (root / 'web' / name).read_bytes(), name
    with urlopen(base + 'forecast-data', timeout=15) as response:
        assert response.read() == (root / 'data' / 'forecast-replay.json').read_bytes(), 'forecast-replay.json'
    with urlopen(base + 'data', timeout=15) as response:
        snapshot = json.load(response)
    assert {risk['orderId'] for risk in snapshot['risks']} == {'BR-DEMO-001', 'BR-LOT-001'}, snapshot['risks']
    assert snapshot['receipts'] == [], snapshot['receipts']
    shelf = snapshot['shelfOrder']
    expected = dict(orderId='BR-LOT-001', onHand=713, eligible=233, excluded=480, required=273, shortfall=40)
    for key, value in expected.items():
        assert shelf[key] == value, (key, shelf[key], value)
    with urlopen(base + 'allocation', timeout=15) as response:
        allocation = json.load(response)
    assert allocation['recorded'] and allocation['recommendation'] == 'transfer', allocation
    assert (allocation['wait']['wholeOrders'], allocation['transfer']['wholeOrders']) == (1, 2), allocation
    # 从安装后的网关读取原生数据投影，核对三项业务共享的仓库入口。
    with urlopen(base + 'data?view=warehouse', timeout=15) as response:
        warehouse = json.load(response)
    assert int(warehouse['shortLife']) == 54
    assert warehouse['weather']['active'] and warehouse['weather']['issueId']
    with urlopen(base + 'suppliers', timeout=15) as response:
        suppliers = json.load(response)
    assert suppliers['totals']['due'] == 1267 and suppliers['totals']['onTime'] == 1006
    print('PASS: warehouse overview, active humidity issue and supplier performance')
    print('PASS: installed web assets, two native shortage alerts, shelf-life balances and allocation replay')


if __name__ == '__main__':
    main()
