#!/usr/bin/env python3
"""从只读网关核对指挥台的订单聚合、排期和预测回放资源。"""
import json
import os
from urllib.error import HTTPError
from urllib.request import urlopen

base = 'http://127.0.0.1:' + os.environ.get('BASKET_RESCUE_WEB_PORT', '52938') + '/basket-rescue/'


def read(query):
    """读取正常 HTTP 接口的 JSON，避免仅核对宿主文件。"""
    with urlopen(base + query, timeout=15) as response:
        return json.load(response)


def verify():
    """分别核对过滤、深链接、订单时钟及缺失输入，兼容已有发运凭据的数据库。"""
    data = read('data?view=command&key=BR-LOT-001')
    assert data['selectedOrder'] == 'BR-LOT-001' and data['assemblyMinutes'] == 30
    assert data['cutoff'] == 120 and data['clock'].startswith('2026-12-11 14:00')
    ids = [row['orderId'] for row in data['queue']]
    assert len(ids) == len(set(ids)) and 'BR-LOT-001' in ids
    assert data['queueTotal'] >= len(ids)
    for query, expected in [('unassigned', lambda row: not row['owner']),
                            ('exceptions', lambda row: row['stage'] == 'Exception')]:
        filtered = read('data?view=command&filter=' + query)
        assert all(expected(row) for row in filtered['queue'])
    assert read('data?view=command&key=DOES-NOT-EXIST')['selectedOrder'] == ''
    try:
        read('data?view=command&after=-1')
    except HTTPError as exc:
        assert exc.code == 400
    else:
        raise AssertionError('negative offset accepted')
    assert read('forecast-data')
    print('PASS: warehouse command queue, routing clock, filters, deep links and forecast asset')


if __name__ == '__main__':
    verify()
