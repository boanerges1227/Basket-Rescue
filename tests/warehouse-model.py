#!/usr/bin/env python3
"""Reconcile the packaged warehouse model with the upstream CSV."""
import csv
from collections import Counter
from datetime import date
from decimal import Decimal
import io
import json
from pathlib import Path
import re
import sqlite3
import sys
import tarfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]


def definition(source):
    """Parse the XML root from the class XData definition."""
    start = source.index("\n{\n<", source.index("XData ")) + 3
    return ET.fromstring(source[start:source.index("\n}", start)])


def verify_languages(read, items):
    """Compare queries, columns, layout, permissions and links across dashboards. Only column aliases should change."""
    pivots = {pivot.get("name"): pivot for pivot in items.findall("pivot")}
    dashboards = {view.get("name"): view for view in items.findall("dashboard")}
    en, zh = dashboards["Warehouse"], dashboards["Warehouse-zh-CN"]
    assert (en.get("shared"), en.get("public")) == (zh.get("shared"), zh.get("public")) == ("true", "true")
    assert zh.get("title") == "仓库运营"
    assert [w.get("name") for w in en] == [w.get("name") for w in zh] == ["Expiry", "Suppliers", "Humidity", "Orders"]
    for widget_en, widget_zh in zip(en, zh):
        name = widget_en.get("dataSource").split("/")[1]
        name_zh, ext = widget_zh.get("dataSource").split("/")[1].rsplit(".", 1)
        assert name_zh + "." + ext == name.replace(".", "-zh-CN.")
        assert widget_en.get("title") != widget_zh.get("title")
        if ext == "pivot":
            en_pivot, zh_pivot = pivots[name.removesuffix(".pivot")], pivots[name_zh]
            assert en_pivot.get("cubeName") == zh_pivot.get("cubeName")
            assert [(col.tag, col.get("spec")) for col in en_pivot] == [(col.tag, col.get("spec").replace("ZH].[", "].[")) for col in zh_pivot]
            assert all(a.get("text") != b.get("text") for a, b in zip(en_pivot, zh_pivot))
            assert all(col.get("levelCaption") == col.get("text") for col in zh_pivot.findall("columnLevel"))
            assert zh_pivot.get("listing") == en_pivot.get("listing") + "ZH"
        for a, b in zip(widget_en, widget_zh, strict=True):
            assert (a.get("name"), a.get("action")) == (b.get("name"), b.get("action"))
            assert a.get("label") != b.get("label")
            if a.get("name") == "ChangeLanguage":
                assert a.get("targetProperty").endswith("Warehouse-zh-CN.dashboard")
                assert b.get("targetProperty").endswith("Warehouse.dashboard")
            elif a.get("action") == "navigate":
                assert "?lang=en#/" in a.get("targetProperty")
                assert a.get("targetProperty").replace("?lang=en", "?lang=zh-CN") == b.get("targetProperty")
    for filename, name, dimension in [("WarehouseCube", "Lots", "ShelfLife"), ("SupplierCube", "Orders", "Supplier"), ("HumidityCube", "Locations", "Replay")]:
        cube = definition(read(f"src/{filename}.cls"))
        en_levels = cube.findall(f"dimension[@name='{dimension}']/hierarchy/level")
        zh_levels = cube.findall(f"dimension[@name='{dimension}ZH']/hierarchy/level")
        for a, b in zip(en_levels, zh_levels, strict=True):
            assert b.get("displayName")
            assert [a.get(k) for k in ["name", "sourceProperty", "sourceExpression"]] == [b.get(k) for k in ["name", "sourceProperty", "sourceExpression"]]
        if dimension != "Supplier":
            assert zh_levels[0].find("property[@isName='true']") is not None
        en_fields = cube.find(f"listing[@name='{name}']").get("fieldList")
        zh_fields = cube.find(f"listing[@name='{name}ZH']").get("fieldList")
        # Remove translated display labels before comparing SQL references, lot rules and column order.
        zh_fields = re.sub(r"\(BasketRescue\.BILabels_Chinese\(source\.(\w+)\)\)", r"\1", zh_fields)
        zh_fields = re.sub(r"\(BasketRescue\.BILabels_Chinese\((BasketRescue\.CrunchCoLots_ShippingReason\([^)]+\))\)\)", r"(\1)", zh_fields)
        assert re.sub(r" AS [^,]+", "", zh_fields) == re.sub(r" AS [^,]+", "", en_fields)
    en_kpi = definition(read("src/RescueProgressKPI.cls"))
    zh_kpi = definition(read("src/RescueProgressChineseKPI.cls"))
    assert en_kpi.get("sql").replace("'Basket orders'", "'礼篮订单'") == zh_kpi.get("sql")
    assert [(c.get("name"), c.get("columnNo")) for c in en_kpi] == [(c.get("name"), c.get("columnNo")) for c in zh_kpi]
    assert [c.get("displayName") for c in zh_kpi] == ["未结缺料订单", "截止前已发运"]
    print("PASS: bilingual BI dashboards, three pivots, localized listings, equivalent KPI queries and navigation")


def verify(read):
    """Check cube scope against original and lookalike lot IDs."""
    cube = definition(read("src/WarehouseCube.cls"))
    items = definition(read("src/WarehouseDashboard.cls"))
    verify_languages(read, items)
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
