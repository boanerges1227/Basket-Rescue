#!/usr/bin/env python3
"""Recompute order fill rates from the pinned upstream CSV files for source and IPM installs."""
import csv
from collections import Counter, defaultdict
from decimal import Decimal
from hashlib import sha256
from io import StringIO
import json
from pathlib import Path
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[1]


def verify(read):
    """Aggregate receipts by purchase line and cutoff, then compare order outcomes for all six suppliers."""
    path = "data/crunchco/"
    manifest = json.loads(read(path + "supplier-sources.json"))
    data = {}
    for entry in manifest["files"]:
        raw = read(path + entry["name"] + ".csv")
        assert sha256(raw).hexdigest() == entry["sha256"]
        rows = list(csv.DictReader(StringIO(raw.decode(), newline="")))
        data[entry["class"]] = {row["ID"]: row for row in rows}
        assert len(data[entry["class"]]) == len(rows) == entry["count"]

    orders = data["PurchaseOrder"]
    lines = data["PurchaseOrderLine"]
    required = defaultdict(dict)
    timely = Counter()
    by_snapshot = Counter()
    for key, line in lines.items():
        required[line["OrderId"]][key] = Decimal(line["Quantity"])
    for receipt in data["SupplyShipmentLine"].values():
        key = receipt["OrderLineId"]
        line = lines[key]
        shipment = data["SupplyShipment"][receipt["ShipmentId"]]
        assert (line["OrderId"], line["ProductId"], line["UoM"], line["lineNumber"]) == (
            receipt["OrderId"], receipt["ProductId"], receipt["UoM"], receipt["OrderLineNumber"])
        due = orders[line["OrderId"]]["RequestedDeliveryDate"]
        day = shipment["DeliveryDate"][:10]
        if day and day <= "2026-12-11":
            by_snapshot[key] += Decimal(receipt["Quantity"])
            if day <= due:
                timely[key] += Decimal(receipt["Quantity"])

    groups = defaultdict(Counter)
    for uid, order in orders.items():
        items = required[uid]
        assert items
        if order["RequestedDeliveryDate"] > "2026-12-11":
            result = "future"
        elif any(by_snapshot[k] < qty for k, qty in items.items()):
            result = "outstanding"
        elif any(timely[k] < qty for k, qty in items.items()):
            result = "late"
        else:
            result = "on-time"
        groups[order["SupplierId"]][result] += 1
    expected = [(219, 14, 4, 34), (128, 87, 6, 38), (178, 23, 8, 51), (173, 14, 8, 50),
                (111, 85, 3, 30), (197, 6, 3, 40)]
    assert len(groups) == len(expected)
    for i, counts in enumerate(expected, start=1):
        assert tuple(groups[f"SUP-{i:04d}"][k] for k in ("on-time", "late", "outstanding", "future")) == counts
    print("PASS: four SHA-256 digests and native-key joins; 6 suppliers, 1006 on-time / 1267 due, 229 late, 32 outstanding, 243 future")


if __name__ == "__main__":
    if len(sys.argv) == 1:
        verify(lambda name: (ROOT / name).read_bytes())
    else:
        with tarfile.open(sys.argv[1]) as package:
            verify(lambda name: package.extractfile(name).read())
