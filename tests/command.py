#!/usr/bin/env python3
"""Validate order aggregation, dispatch windows and forecast replay through the read-only gateway."""
import json
import os
from urllib.error import HTTPError
from urllib.request import urlopen

base = 'http://127.0.0.1:' + os.environ.get('BASKET_RESCUE_WEB_PORT', '52938') + '/basket-rescue/'


def read(query):
    """Read the JSON response over HTTP."""
    with urlopen(base + query, timeout=15) as response:
        return json.load(response)


def verify():
    """Check filters, deep links, order clocks and missing inputs in fresh or upgraded databases."""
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
