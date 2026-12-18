"""独立从六份 CSV 建立 SQLite 对照，整单选择使用 0/1 动态规划。"""
import csv
import json
import sqlite3
import sys
from pathlib import Path

DATA = Path(__file__).resolve().parents[1] / "data/crunchco"


def database():
    """直接建表，只把业务日结束前已经发生的发运计入销售行。"""
    db = sqlite3.connect(":memory:")
    for table in ("salesOrders", "salesOrderLines", "salesShipments", "salesShipmentLines", "BOM", "productInventory"):
        with (DATA / (table + ".csv")).open(encoding="utf-8-sig", newline="") as stream:
            rows = csv.reader(stream)
            columns = next(rows)
            db.execute(f'CREATE TABLE {table} (' + ','.join(f'"{c}"' for c in columns) + ')')
            db.executemany(f'INSERT INTO {table} VALUES (' + ','.join('?' * len(columns)) + ')', rows)
    db.executescript("""
        CREATE TEMP VIEW outstanding AS
        WITH moved AS (
            SELECT x.OrderLineId, SUM(x.Quantity) AS sent
            FROM salesShipmentLines x JOIN salesShipments s ON x.ShipmentId=s.ID
            WHERE date(s.ShipDate)<='2026-12-11' AND upper(x.UoM)='EACH'
            GROUP BY x.OrderLineId
        )
        SELECT o.ID AS id, o.CustomerId AS store, o.RequestShipDate AS requested,
            o.CommittedShipDate AS promised, l.ProductId AS sku, l.Quantity-coalesce(m.sent,0) AS qty
        FROM salesOrders o JOIN salesOrderLines l ON o.ID=l.OrderId
        LEFT JOIN moved m ON l.ID=m.OrderLineId
        WHERE upper(l.UoM)='EACH' AND l.Quantity-coalesce(m.sent,0)>0;
    """)
    return db


def reconstruct(db):
    """用 SQL 分别统计订单篮数、配方需求和可用库存，避免展开配方时重复计篮。"""
    due = db.execute("SELECT count(*) FROM salesOrders WHERE RequestShipDate<='2026-12-11'").fetchone()[0]
    rows = list(db.execute("""
        SELECT id, store, SUM(qty) FROM outstanding WHERE requested<='2026-12-11'
        GROUP BY id ORDER BY requested,id"""))
    promised = [row[0] for row in db.execute("""
        SELECT DISTINCT id FROM outstanding WHERE promised<='2026-12-11' ORDER BY promised,id""")]
    ids = [r[0] for r in rows]
    assert [due, len(rows), sum(r[2] for r in rows), len({r[1] for r in rows})] == [3213, 113, 139, 10]
    assert len(promised) == 97 and len(set(ids).intersection(promised)) == 95
    stock = dict(db.execute("""
        SELECT ProductId, CAST(SUM(Quantity) AS INTEGER) FROM productInventory
        WHERE date(ExpirationDate)>date('2026-12-11','+21 days') AND upper(UoM)='EACH'
        GROUP BY ProductId"""))
    needs = {order: {} for order in ids}
    for order, sku, n in db.execute("""
        SELECT o.id, b.ItemId, SUM(o.qty*b.Quantity) FROM outstanding o JOIN BOM b ON o.sku=b.ProductId
        WHERE o.requested<='2026-12-11' AND b."Is Alternate"='NO' AND upper(b."Unit of Measure")='EACH'
        GROUP BY o.id,b.ItemId"""):
        needs[order][sku] = n
    demand = {part: sum(v.get(part, 0) for v in needs.values()) for part in set().union(*needs.values())}
    assert len(demand) == 16 and [k for k, n in demand.items() if n > stock[k]] == ["PART001"]
    assert (demand["PART001"], stock["PART001"]) == (86, 70)
    # 对照基线按完整订单检测所有组件，一张单无法配齐则原封不动保留库存。
    balance, base = stock.copy(), []
    for order in ids:
        if all(balance[k] >= n for k, n in needs[order].items()):
            base.append(order)
            for k, n in needs[order].items():
                balance[k] -= n
    assert [len(base), sum(q for order, _, q in rows if order in base)] == [104, 125]
    return dict(ids=ids, promised=promised, needs=needs, stock=stock, base=base)


def dynamic_program(oracle):
    """逐单选或不选。键为已选单数和放弃基线单数，同耗量保留较早的订单序号。"""
    base = set(oracle["base"])
    stock = oracle["stock"]["PART001"]
    dp = {(0, 0): (0, ())}
    for index, order in enumerate(oracle["ids"]):
        units = oracle["needs"][order].get("PART001", 0)
        nxt = {}
        for (chosen, lost), (used, indices) in dp.items():
            for key, candidate in (((chosen, lost + (order in base)), (used, indices)),
                                   ((chosen + 1, lost), (used + units, indices + (index,)))):
                if key[1] <= 3 and (key not in nxt or candidate < nxt[key]):
                    nxt[key] = candidate
        dp = nxt
    # 每个目标的下界和实际给定到货上限下的最大名单分别计算。
    minimum, attainable = [], []
    for limit in range(4):
        cells = [(n, lost, used, picked) for (n, lost), (used, picked) in dp.items() if lost <= limit]
        minimum.append([max(0, min(used for n, _, used, _ in cells if n >= target) - stock)
                        for target in range(104, 114)])
        plans = []
        for extra in range(17):
            _, _, _, picked = min((-n, lost, used, picks) for n, lost, used, picks in cells if used <= stock + extra)
            plans.append([oracle["ids"][i] for i in picked])
        attainable.append(plans)
    assert [row[4] for row in minimum] == [5, 3, 1, 0]
    assert [len(attainable[0][n]) for n in (4, 5, 16)] == [107, 108, 113]
    return dict(minimum=minimum, attainable=attainable)


if __name__ == "__main__":
    data = reconstruct(database())
    data.update(dynamic_program(data))
    if "--json" in sys.argv:
        print(json.dumps(data))
    else:
        print("COVERAGE_SQL_OK 3213 113 139 10 promised 97 overlap 95 PART001 86/70")
        print("COVERAGE_DP_OK 40 targets 68 plans", [row[4] for row in data["minimum"]])
