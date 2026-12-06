#!/usr/bin/env python3
"""Replay next-day shortages for CrunchCo purchase orders using the Python standard library."""
import argparse
from collections import Counter, defaultdict
import csv
from datetime import date, timedelta
from decimal import Decimal
import hashlib
import io
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parent
INPUT = ROOT / 'data' / 'crunchco'
OUTPUT = ROOT / 'data' / 'forecast-replay.json'
SNAPSHOT = '2026-12-11'
HOLDOUT = '2026-12-05'
VERSION = 'po-risk-lr-v1'
FEATURES = ['missingShare', 'supplierLateRate', 'openLineShare', 'orderAgeDays']


def read_inputs():
    """Verify upstream bytes and row counts before replacing an existing report."""
    manifest = json.loads((INPUT / 'supplier-sources.json').read_text())
    tables = {}
    for entry in manifest['files']:
        raw = (INPUT / (entry['name'] + '.csv')).read_bytes()
        if hashlib.sha256(raw).hexdigest() != entry['sha256']:
            raise ValueError('Input digest mismatch: ' + entry['name'])
        tables[entry['name']] = list(csv.DictReader(io.StringIO(raw.decode())))
        if len(tables[entry['name']]) != entry['count']:
            raise ValueError('Input row count mismatch: ' + entry['name'])
    return tables


def day_before(value):
    """Produce the forecast at the end of the calendar day before delivery is due."""
    return (date.fromisoformat(value) - timedelta(days=1)).isoformat()


def receipt_indices(tables):
    """Aggregate actual receipts by purchase line and keep shipment ETAs separate."""
    lines = defaultdict(list)
    receipts = defaultdict(list)
    ships = {s['ID']: s for s in tables['supplyShipments']}
    for row in tables['purchaseOrderLines']:
        if row['Status'] == 'Active':
            lines[row['OrderId']].append(row)
    for row in tables['supplyShipmentLines']:
        actual = ships[row['ShipmentId']]['DeliveryDate'][:10]
        if actual:
            receipts[row['OrderLineId']].append((actual, Decimal(row['Quantity'])))
    return lines, receipts


def line_snapshot(rows, receipts, cutoff):
    """Accumulate split receipts through the observation date, cap overdelivery and average fractions across units."""
    missing = []
    ratios = []
    for row in rows:
        needed = Decimal(row['Quantity'])
        if needed <= 0:
            raise ValueError('Nonpositive purchase quantity: ' + row['ID'])
        delivered = sum(q for d, q in receipts[row['ID']] if d <= cutoff)
        remaining = max(needed - delivered, 0)
        ratios.append(float(remaining / needed))
        if remaining:
            missing.append(dict(line=row['ID'], sku=row['ProductId'], unit=row['UoM'],
                                required=float(needed), received=float(delivered), missing=float(remaining)))
    return missing, sum(ratios) / len(rows)


def observations(tables):
    """Walk due dates forward, using receipts visible at cutoff and supplier history from previously matured orders."""
    lines, receipts = receipt_indices(tables)
    grouped = defaultdict(list)
    next_day = (date.fromisoformat(SNAPSHOT) + timedelta(days=1)).isoformat()
    for order in tables['purchaseOrders']:
        due = order['RequestedDeliveryDate'][:10]
        if due <= next_day and lines[order['ID']]:
            grouped[due].append(order)
    counts, late_counts = Counter(), Counter()
    daily = {}
    for due in sorted(grouped):
        as_of = day_before(due)
        past_n, past_late = sum(counts.values()), sum(late_counts.values())
        prior = (past_late + 1) / (past_n + 2)
        candidates, matured = [], []
        for order in sorted(grouped[due], key=lambda o: o['ID']):
            oid, supplier = order['ID'], order['SupplierId']
            placed = order['PlacedDate'][:10]
            if placed > due:
                continue
            late = None
            closing = {}
            if due <= SNAPSHOT:
                due_missing, _ = line_snapshot(lines[oid], receipts, due)
                closing = {line['line']: line['missing'] for line in due_missing}
                late = bool(closing)
                matured.append((supplier, late))
            if placed > as_of:
                continue
            missing, fraction = line_snapshot(lines[oid], receipts, as_of)
            if not missing:
                continue
            n = counts[supplier]
            rate = (late_counts[supplier] + 10 * prior) / (n + 10)
            age = (date.fromisoformat(as_of) - date.fromisoformat(placed)).days
            features = [fraction, rate, len(missing) / len(lines[oid]), age]
            # Every candidate has one day left. Compare supplier history, unfilled fraction and time in transit.
            rule_score = 0.5 * rate + 0.4 * fraction + 0.1 * min(age / 14, 1)
            candidates.append(dict(order=oid, supplier=supplier, warehouse=order['ShipTo'], lines=missing,
                                   supplierHistory={'due': n, 'late': late_counts[supplier]},
                                   dueMissing=closing if late is not None else None,
                                   features=features, ruleScore=round(rule_score, 8), late=late))
        for supplier, late in matured:
            counts[supplier] += 1
            late_counts[supplier] += int(late)
        daily[due] = candidates
    return daily


def sigmoid(x):
    """Clamp the exponent to avoid floating-point overflow."""
    return 1 / (1 + math.exp(-max(-40, min(40, x))))


def fit(rows, trained_through):
    """Standardize features using matured labels and fit L2 logistic regression in deterministic iteration order."""
    n = len(rows)
    labels = [int(r['late']) for r in rows]
    if n < 30 or len(set(labels)) < 2:
        return None
    cols = list(zip(*(r['features'] for r in rows)))
    means = [sum(col) / n for col in cols]
    scales = [max(0.001, math.sqrt(sum((x-m)**2 for x in col) / n)) for col, m in zip(cols, means)]
    samples = [[1.0] + [(v-m)/s for v, m, s in zip(row['features'], means, scales)] for row in rows]
    weights = [0.0] * (len(FEATURES)+1)
    for _ in range(80):
        grad = [0.0] * len(weights)
        for x, y in zip(samples, labels):
            err = sigmoid(sum(a*b for a, b in zip(weights, x))) - y
            for j, val in enumerate(x):
                grad[j] += val * err
        for j, g in enumerate(grad):
            weights[j] -= 0.35 * (g/n + (0.04 * weights[j] if j else 0))
    return {'version': VERSION, 'through': trained_through, 'n': n, 'features': FEATURES,
            'mean': means, 'scale': scales, 'weights': weights}


def score_day(rows, model):
    """Save scores and feature contributions to log odds relative to the training means."""
    for row in rows:
        row['modelScore'] = None
        row['modelFactors'] = []
        if model is None:
            continue
        terms = [w*(v-m)/s for w, v, m, s in zip(model['weights'][1:], row['features'], model['mean'], model['scale'])]
        row['modelScore'] = round(sigmoid(model['weights'][0] + sum(terms)), 8)
        indices = sorted(range(len(terms)), key=lambda i: -abs(terms[i]))[:2]
        row['modelFactors'] = [{'name': FEATURES[i], 'direction': 'higher' if terms[i] >= 0 else 'lower',
                                'contribution': round(terms[i], 5)} for i in indices]


def backtest(days):
    """Compare rankings under the same daily staffing budget, including misses, Brier score and observed calibration."""
    metrics = []
    pooled = []
    for day in days:
        rows = day['orders']
        late = sum(int(r['late']) for r in rows)
        counts = dict(due=day['due'], orders=len(rows), selected=min(5, len(rows)), late=late)
        for name, key in [('baseline', 'ruleScore'), ('model', 'modelScore')]:
            if any(r[key] is None for r in rows):
                counts[name] = None
                continue
            ranked = sorted(rows, key=lambda r: (-r[key], r['order']))
            hits = sum(int(r['late']) for r in ranked[:5])
            counts[name] = {'hits': hits, 'misses': late-hits}
        pooled.extend(rows)
        metrics.append(counts)
    scored = [r for r in pooled if r['modelScore'] is not None]
    bins = []
    for b in range(4):
        group = [r for r in scored if min(3, int(r['modelScore']*4)) == b]
        if group:
            bins.append({'range': [b/4, (b+1)/4], 'n': len(group),
                         'predicted': round(sum(x['modelScore'] for x in group)/len(group), 5),
                         'observed': round(sum(x['late'] for x in group)/len(group), 5)})
    complete = bool(pooled) and len(scored) == len(pooled)
    return {'orders': len(pooled), 'late': sum(x['late'] for x in pooled), 'daily': metrics,
            'ruleHits': sum(x['baseline']['hits'] for x in metrics),
            'modelHits': sum(x['model']['hits'] for x in metrics) if complete else None,
            'brier': round(sum((r['modelScore']-r['late'])**2 for r in scored) / len(scored), 5) if scored else None,
            'calibration': bins}


def release_checks(report):
    """Set sample, daily-yield and calibration thresholds before applying the candidate beyond the holdout."""
    daily = report['daily']
    half = len(daily)//2
    available = report['modelHits'] is not None
    large_bins = [b for b in report['calibration'] if b['n'] >= 10]
    def gain(part):
        # Compare stability only when both halves exist and every day has model predictions.
        return sum(d['model']['hits'] - d['baseline']['hits'] for d in part)
    return {
        'sample': report['orders'] >= 80 and min(report['late'], report['orders']-report['late']) >= 20,
        'moreHits': available and report['modelHits'] > report['ruleHits'],
        'stableHalves': available and half > 0 and all(gain(part) >= 0 for part in (daily[:half], daily[half:])),
        'calibration': bool(large_bins) and all(abs(b['observed']-b['predicted']) <= 0.15 for b in large_bins),
    }


def build(tables):
    """Advance the training window daily and freeze the coefficients through the holdout week."""
    grouped = observations(tables)
    train, days = [], []
    frozen = None
    for due, rows in grouped.items():
        as_of = day_before(due)
        if due >= HOLDOUT:
            if frozen is None:
                frozen = fit(train, day_before(HOLDOUT))
            model = frozen
        else:
            model = fit(train, as_of)
        score_day(rows, model)
        days.append({'due': due, 'asOf': as_of, 'trainedThrough': model['through'] if model else None,
                     'rankedBy': 'rule', 'orders': sorted(rows, key=lambda r: (-r['ruleScore'], r['order']))})
        if due < HOLDOUT:
            train.extend(rows)
    evaluation = backtest([d for d in days if HOLDOUT <= d['due'] <= SNAPSHOT])
    checks = release_checks(evaluation)
    if all(checks.values()):
        for d in days:
            if d['due'] > SNAPSHOT:
                d['rankedBy'] = 'model'
                d['orders'].sort(key=lambda r: (-r['modelScore'], r['order']))
    return {'version': VERSION, 'snapshot': SNAPSHOT, 'holdoutFrom': HOLDOUT, 'dailyBudget': 5,
            'artifact': frozen, 'development': {'orders': len(train), 'late': sum(r['late'] for r in train)},
            'backtest': evaluation, 'releaseChecks': checks, 'days': days}


def encoded(report):
    """Use stable keys and numeric precision so source and IPM output can be compared byte for byte."""
    return (json.dumps(report, ensure_ascii=False, separators=(',', ':'), allow_nan=False) + '\n').encode()


def main():
    """Rebuild or verify the snapshot locally. Serving forecasts requires no retraining or network access."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='Verify packaged bytes without writing')
    args = parser.parse_args()
    report = build(read_inputs())
    payload = encoded(report)
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_bytes() != payload:
            raise SystemExit('Forecast replay differs from pinned inputs. Run python3 forecast.py')
    else:
        OUTPUT.write_bytes(payload)
    print(json.dumps({'development': report['development'], 'backtest': report['backtest'],
                      'releaseChecks': report['releaseChecks']}, indent=2))

if __name__ == '__main__':
    main()
