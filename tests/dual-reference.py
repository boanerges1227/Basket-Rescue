"""离线核算 v1.8 候选场景，复用独立 SQLite 销售视图，不调用前端求解器。"""
import csv
import runpy
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "dist" / "reference"
DB = runpy.run_path(str(ROOT / "tests/coverage-oracle.py"))["database"]()
KEYS = ("PART001", "PART004")


def orders(day):
    """按要求日展开尚欠销售行，只使用快照日已知的发运和未过效期门槛的库存。"""
    stock = Counter(dict(DB.execute("""SELECT ProductId, CAST(SUM(Quantity) AS INTEGER)
        FROM productInventory WHERE upper(UoM)='EACH' AND date(ExpirationDate)>date(?,'+21 days')
        GROUP BY ProductId""", (day,))))
    needs = defaultdict(Counter)
    for oid, sku, qty in DB.execute("""SELECT o.id,b.ItemId,SUM(o.qty*b.Quantity)
        FROM outstanding o JOIN BOM b ON o.sku=b.ProductId
        WHERE o.requested<=? AND b."Is Alternate"='NO' AND upper(b."Unit of Measure")='EACH'
        GROUP BY o.id,o.requested,b.ItemId ORDER BY o.requested,o.id,b.ItemId""", (day,)):
        needs[oid][sku] = int(qty)
    baskets = DB.execute("SELECT SUM(qty) FROM outstanding WHERE requested<=?", (day,)).fetchone()[0]
    available, total, skipped = stock.copy(), Counter(), {}
    for oid, row in needs.items():
        total.update(row)
        if row <= available:
            available.subtract(row)
        else:
            skipped[oid] = row
    return len(needs), int(baskets), total-stock, available, skipped


def options(rows, free):
    """保护全部基线订单。每个新增单数和第一料耗用量只保留第二料用量最小的方案。"""
    a, b = KEYS
    dp = {(0, 0): (0, ())}
    for oid, row in rows.items():
        # 从上轮快照扩展，确保每张订单只选一次。
        for (k, x), (y, picked) in list(dp.items()):
            key = (k+1, x+row[a])
            candidate = (y+row[b], picked+(oid,))
            if key not in dp or candidate < dp[key]:
                dp[key] = candidate
    groups = defaultdict(dict)
    for (k, x), (y, picked) in dp.items():
        pair = max(0, x-free[a]), max(0, y-free[b])
        groups[k][pair] = min(groups[k].get(pair, picked), picked)
    for k, pairs in sorted(groups.items()):
        # 随第一料递增，第二料必须严格减少，才不是可被替代的组合。
        best = float("inf")
        for (x, y), picked in sorted(pairs.items()):
            if y < best:
                best = y
                consumed = Counter()
                for oid in picked:
                    consumed.update(rows[oid])
                assert consumed <= free+Counter({a:x,b:y})
                yield k, x, y, picked


def shipments():
    """按发运行匹配采购行，筛选截点已发未签收的两料记录，按原 ETA 分类，禁止视作可用库存。"""
    def read(table):
        """读取固定的采购运输 CSV。"""
        with (ROOT/"data/crunchco"/(table+".csv")).open(encoding="utf-8-sig") as f:
            return list(csv.DictReader(f))
    po = {i["ID"]:i for i in read("purchaseOrders")}
    lines = {i["ID"]:i for i in read("purchaseOrderLines")}
    ships = {i["ID"]:i for i in read("supplyShipments")}
    cut = "2026-12-11"
    seen = set()
    for item in read("supplyShipmentLines"):
        s, p, o = ships[item["ShipmentId"]], lines[item["OrderLineId"]], po[item["OrderId"]]
        sku = item["ProductId"]
        if sku not in KEYS or not (o["PlacedDate"]<=cut and s["ShipDate"][:10]<=cut) or s["DeliveryDate"]:
            continue
        assert item["ID"] not in seen and p["ProductId"]==sku and p["OrderId"]==o["ID"]
        assert p["Status"]=="Active" and s["SupplierId"]==o["SupplierId"] and s["Status"]=="Shipped"
        assert s["DestinationId"]==o["ShipTo"]=="LOC-WARE-001" and item["UoM"].upper()==p["UoM"].upper()=="EACH"
        seen.add(item["ID"])
        eta = s["ETA"][:10]
        label = "日期待核" if not eta else "已过期" if eta<cut else "当日" if eta==cut else "截至16日" if eta<="2026-12-16" else "更晚"
        yield sku,label,eta,int(item["Quantity"]),o["SupplierId"],p["ID"],item["ID"]


def main():
    """生成双料候选组合、对应新增订单和在途核对表。"""
    OUT.mkdir(parents=True, exist_ok=True)
    with (OUT/"双料试算.csv").open("w",encoding="utf-8-sig",newline="") as f:
        w = csv.writer(f)
        w.writerow(["包装日","保留基线","目标单数",*KEYS,"新增订单ID"])
        for n in range(16,24):
            day = f"2026-12-{n}"
            count,baskets,gap,free,rows = orders(day)
            base = count-len(rows)
            print(day,count,baskets,base,dict(gap))
            if set(gap)!=set(KEYS):
                continue
            for k,x,y,ids in options(rows,free):
                w.writerow([day,base,base+k,x,y,"|".join(ids)])
    with (OUT/"在途核对.csv").open("w",encoding="utf-8-sig",newline="") as f:
        w=csv.writer(f)
        w.writerow(["物料","预计到货分组","ETA","发运量","供应商","采购行ID","发运行ID"])
        group=defaultdict(list)
        for row in sorted(shipments()):
            w.writerow(row)
            group[row[:2]].append(row[3])
        print({k:(len(v),sum(v)) for k,v in group.items()})


if __name__=="__main__":
    main()
