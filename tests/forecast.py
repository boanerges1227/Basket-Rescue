"""Verify forecasting cutoffs, split receipts, historical replay and model promotion criteria."""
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
        """Run a full backtest with the four pinned upstream inputs."""
        cls.data = forecast.read_inputs()
        cls.report = forecast.build(cls.data)

    def test_labels_and_budget(self):
        """Keep training and holdout samples separate and compare rankings under equal daily budgets."""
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
        """Future receipts and unversioned ETAs must not change features or rankings at an earlier cutoff."""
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
        """Keep receipts on their purchase line, accumulate splits chronologically and leave unmatured outcomes empty."""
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
        """Insufficient or unmatured labels cannot promote a model. The holdout uses fixed coefficients."""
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
        """Always evaluate the baseline and block promotion when samples, holdout data or calibration groups are insufficient."""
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
        """Rebuilding from the official CSV files must reproduce the published snapshot byte for byte."""
        self.assertEqual(forecast.encoded(self.report), forecast.OUTPUT.read_bytes())
        with forecast.OUTPUT.open() as f:
            self.assertEqual(self.report, json.load(f))

if __name__ == '__main__':
    unittest.main()
