"""验证次日采购风险的时点隔离、拆单收货、回放和打分发布门槛。"""
import copy
import json
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import forecast


class ForecastTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        """按版本锁定的四份官方数据重算一次完整回测。"""
        cls.data = forecast.read_inputs()
        cls.report = forecast.build(cls.data)

    def test_labels_and_budget(self):
        """锁定前段和独立留出段样本，确保两种方法在同一每日预算下评估。"""
        r = self.report
        self.assertEqual((r['development']['orders'], r['development']['late']), (398, 209))
        self.assertEqual((r['backtest']['orders'], r['backtest']['late']), (100, 52))
        for day in r['backtest']['daily']:
            self.assertEqual(day['selected'], min(5, day['orders']))
            for name in ('baseline', 'model'):
                self.assertEqual(day[name]['hits'] + day[name]['misses'], day['late'])
        self.assertTrue(all(x['late'] is None for x in r['days'][-1]['orders']))
        self.assertTrue(all(x['rankedBy'] == 'rule' for x in r['days'][:-1]))

    def test_when_future_changes(self):
        """改写未来实收及不带历史版本的 ETA，不得改变截点前的风险特征和预测排序。"""
        altered = copy.deepcopy(self.data)
        for ship in altered['supplyShipments']:
            ship['ETA'] = '2099-12-31'
            if ship['DeliveryDate'][:10] > '2026-12-04':
                ship['DeliveryDate'] = ''
        result = forecast.build(altered)
        cutoff = '2026-12-04'
        def visible(report):
            day = next(x for x in report['days'] if x['asOf'] == cutoff)
            return [(o['order'], o['ruleScore'], o['modelScore'], o['lines'], o['supplierHistory']) for o in day['orders']]
        self.assertEqual(visible(self.report), visible(result))
        self.assertEqual(self.report['artifact'], result['artifact'])

    def test_cutoff_and_split_receipts(self):
        """同一商品跨采购行不能互相抵消，拆分收货按时间累计，未到期结果为空。"""
        from collections import defaultdict
        from decimal import Decimal
        rows = [
            {'ID': 'a', 'Quantity': '10', 'ProductId': 'P', 'UoM': 'Each'},
            {'ID': 'b', 'Quantity': '4', 'ProductId': 'P', 'UoM': 'Each'},
        ]
        receipts = defaultdict(list, {
            'a': [('2026-12-01', Decimal(6)), ('2026-12-02', Decimal(5))],
            'b': [('2026-12-02', Decimal(2)), ('2026-12-03', Decimal(2))],
        })
        pending, ratio = forecast.line_snapshot(rows, receipts, '2026-12-01')
        self.assertEqual([x['missing'] for x in pending], [4, 4])
        self.assertAlmostEqual(ratio, 0.7)
        pending, ratio = forecast.line_snapshot(rows, receipts, '2026-12-02')
        self.assertEqual([x['line'] for x in pending], ['b'])
        self.assertAlmostEqual(ratio, 0.25)
        self.assertEqual(forecast.line_snapshot(rows, receipts, '2026-12-03'), ([], 0))

    def test_model_gate_and_cold_start(self):
        """样本不足和未来未成熟的标签不触发模型上线；独立留出段固定系数。"""
        report = self.report
        self.assertTrue(report['releaseChecks']['moreHits'])
        self.assertFalse(report['releaseChecks']['calibration'])
        self.assertFalse(report['releaseChecks']['stableHalves'])
        self.assertEqual(report['days'][-1]['rankedBy'], 'rule')
        self.assertEqual(report['artifact']['through'], '2026-12-04')
        self.assertEqual(report['artifact']['n'], 398)
        self.assertTrue(all(day['trainedThrough'] == '2026-12-04' for day in report['days'] if day['due'] >= '2026-12-05'))
        self.assertIsNone(report['days'][0]['trainedThrough'])
        for d in report['days']:
            self.assertEqual(len({o['order'] for o in d['orders']}), len(d['orders']))
            for order in d['orders']:
                self.assertEqual(order['late'] is None, order['dueMissing'] is None)
                if order['late'] is not None:
                    self.assertEqual(order['late'], bool(order['dueMissing']))

    def test_no_model_or_holdout(self):
        """样本不足、空留出或无充足校准组时，规则继续得到评估，模型不得通过放行。"""
        for days in [[], [{'due': '2026-12-05', 'orders': []}]]:
            stats = forecast.backtest(days)
            self.assertIsNone(stats['modelHits'])
            self.assertIsNone(stats['brier'])
            self.assertFalse(any(forecast.release_checks(stats).values()))
        single = {'order': 'x', 'ruleScore': .5, 'late': True, 'modelScore': None}
        stats = forecast.backtest([{'due': '2026-12-05', 'orders': [single]}])
        self.assertEqual(stats['ruleHits'], 1)
        self.assertIsNone(stats['daily'][0]['model'])
        self.assertFalse(all(forecast.release_checks(stats).values()))
        single['modelScore'] = .5
        stats = forecast.backtest([{'due': '2026-12-05', 'orders': [single]}])
        self.assertFalse(forecast.release_checks(stats)['calibration'])

    def test_deterministic_packaged_snapshot(self):
        """发布的离线快照必须与官方 CSV 和当前模型逐字节一致。"""
        self.assertEqual(forecast.encoded(self.report), forecast.OUTPUT.read_bytes())
        with forecast.OUTPUT.open() as f:
            self.assertEqual(self.report, json.load(f))

if __name__ == '__main__':
    unittest.main()
