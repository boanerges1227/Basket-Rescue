#!/usr/bin/env python3
"""Reconcile the packaged warehouse model against the upstream CSV / 按官方快照核对打包模型。"""
import csv
from collections import Counter
from datetime import date
from decimal import Decimal
import io
import json
from pathlib import Path
import sqlite3
import sys
import tarfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]


def definition(source):
    """Read the class XData root / 解析类中唯一的 XML 定义。"""
    start = source.index("\n{\n<", source.index("XData ")) + 3
    return ET.fromstring(source[start:source.index("\n}", start)])


def verify(read):
    """Execute the cube scope against original and lookalike IDs / 验证同款合成批次不会混入。"""
    cube = definition(read("src/WarehouseCube.cls"))
    items = definition(read("src/WarehouseDashboard.cls"))
    pivot = items.find("pivot")
    widget = items.find("dashboard/widget")
    assert pivot.get("cubeName") == cube.get("name")
    assert widget.get("dataSource") == f"{pivot.get('folderName')}/{pivot.get('name')}.pivot"
    kpi = json.loads(read("data/warehouse-kpi.json"))
    assert kpi["deepseeKpiSpec"]["cube"] == cube.get("name")
    assert kpi["deepseeKpiSpec"]["kpiConditions"] == ["[ShelfLife].[H1].[Window].&[short-life]"]
    db = sqlite3.connect(":memory:")
    db.executescript("ATTACH ':memory:' AS BasketRescue; CREATE TABLE BasketRescue.OfficialLot(LotUID TEXT PRIMARY KEY); CREATE TABLE inventory(uid TEXT, sku TEXT, expiry TEXT, qty TEXT)")
    records = list(csv.DictReader(io.StringIO(read("data/crunchco/productInventory.csv"))))
    for row in records:
        db.execute("INSERT INTO BasketRescue.OfficialLot VALUES (?)", (row["id"],))
        for uid in (row["id"], "BR-COPY:" + row["id"]):
            db.execute("INSERT INTO inventory VALUES (?,?,?,?)", (uid, row["ProductId"], row["ExpirationDate"], row["Quantity"]))
    selected = list(db.execute("SELECT sku,expiry,qty FROM inventory WHERE " + cube.attrib["buildRestriction"]))
    counts, quantities = Counter(), Counter()
    boundary = []
    for sku, expiry, qty in selected:
        days = (date.fromisoformat(expiry[:10]) - date(2026, 12, 11)).days
        bucket = "expired" if days < 0 else "short-life" if days <= 21 else "long-life"
        counts[bucket] += 1
        quantities[bucket] += Decimal(qty)
        if sku == "PART004" and days == 21:
            boundary.append(Decimal(qty))
    assert counts == {"expired": 8, "short-life": 54, "long-life": 58}, counts
    assert quantities == {"expired": 5091, "short-life": 64569, "long-life": 53123}, quantities
    assert boundary == [70], boundary
    print("PASS: model wiring, 120 original lots, 120 copies excluded, 8/54/58 lots, 5091/64569/53123 units, day-21 gingerbread 70")


if __name__ == "__main__":
    if len(sys.argv) == 1:
        verify(lambda name: (ROOT / name).read_text())
    else:
        with tarfile.open(sys.argv[1]) as archive:
            verify(lambda name: archive.extractfile(name.replace("src/", "ipm/cls/BasketRescue/")).read().decode())
