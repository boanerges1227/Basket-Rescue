/// 使用 IRIS 内置 Python 的标准 CSV 解析器和原生 SQL 将四份已校验 SHA-256 的文件导入 SCO。
Class BasketRescue.SupplierImport Extends %RegisteredObject
{

/// 校验 SHA-256、表头、源主键和行数。安装包包含原始字节；缺少文件时从固定官方提交下载。
ClassMethod LoadNative(manifestPath As %String) [ Language = python ]
{
    from pathlib import Path
    from urllib.request import urlopen
    import csv, hashlib, io, json
    import iris

    manifest = Path(manifestPath)
    spec = json.loads(manifest.read_text(encoding="utf-8"))
    native = []
    for entry in spec["files"]:
        filename = entry["name"] + ".csv"
        path = manifest.parent / filename
        if path.exists():
            content = path.read_bytes()
        else:
            url = ("https://raw.githubusercontent.com/isc-chlangle/sc-developer-contest-setup/"
                   + spec["commit"] + "/dataset/" + filename)
            with urlopen(url, timeout=30) as response:
                content = response.read(4 * 1024 * 1024)
        if hashlib.sha256(content).hexdigest() != entry["sha256"]:
            raise ValueError("Digest mismatch for " + filename)
        reader = csv.DictReader(io.StringIO(content.decode("utf-8"), newline=""))
        if reader.fieldnames != entry["source"].split():
            raise ValueError("Unexpected header in " + filename)
        records = {}
        for row in reader:
            uid = row["ID"]
            if not uid or uid in records or None in row or None in row.values():
                raise ValueError("Invalid or duplicate row in " + filename + ": " + uid)
            records[uid] = row
        if len(records) != entry["count"]:
            raise ValueError("Row count mismatch for " + filename)
        try:
            native.append(iris.cls("BasketRescue.SupplierImport").ImportTable(entry, records))
        except Exception as exc:
            raise ValueError(f"Reading {filename}: {exc!r}") from exc
    try:
        iris.cls("BasketRescue.SupplierImport").BuildFacts(*native)
    except Exception as exc:
        raise ValueError(f"Building supplier facts: {exc!r}") from exc
}

/// 按原生唯一编号幂等保存，逐字段读回并比较四张 SCO 表。现有同编号单据发生差异即回滚。
ClassMethod ImportTable(entry As %SYS.Python, records As %SYS.Python) As %SYS.Python [ Language = python ]
{
    import iris
    from decimal import Decimal

    dates = {"PlacedDate", "RequestShipDate", "ShipDate", "ETA", "DeliveryDate",
             "RequestedDeliveryDate", "CommittedDeliveryDate"}
    numbers = {"Quantity", "OrderValue", "Value"}
    source = entry["source"].split()
    columns = entry["native"].split()
    table = "SC_Data." + entry["class"]
    fields = ",".join(columns)
    inserts = {}

    def normalize(key, value):
        # 原生时间戳的补零和数字格式不影响业务值；缺省字段对应 SQL NULL。
        if value is None or value == "":
            return ""
        if key in dates:
            stamp = str(value).replace("T", " ").split(".")[0]
            return stamp + " 00:00:00" if len(stamp) == 10 else stamp
        if key in numbers:
            return Decimal(str(value))
        return str(value)

    def read_batch(ids):
        # 只选取固定清单内的主键，避免其他采购或运输凭据进入历史快照。
        marks = ",".join("?" for _ in ids)
        result = iris.sql.exec("SELECT " + fields + " FROM " + table + " WHERE uid IN (" + marks + ")", *ids)
        return {row[0]: dict(zip(source, (normalize(k, v) for k, v in zip(source, row)))) for row in result}

    verified = {}
    keys = list(records)
    # 首行先完成真实写入和读回；相同流程随后分批校验整表。
    batches = [keys[:1]] + [keys[i:i+90] for i in range(1, len(keys), 90)]
    for ids in batches:
        previous = read_batch(ids)
        inserted = False
        expected = {}
        for uid in ids:
            wanted = {key: normalize(key, records[uid][key]) for key in source}
            expected[uid] = wanted
            if uid not in previous:
                # 空日期留给原生 SQL 默认 NULL，避免驱动将空值传给时间戳转换器。
                included = tuple(i for i,k in enumerate(source) if wanted[k] != "")
                if included not in inserts:
                    names = ",".join(columns[i] for i in included)
                    marks = ",".join("?" for _ in included)
                    inserts[included] = iris.sql.prepare(f"INSERT INTO {table} ({names}) VALUES ({marks})")
                try:
                    inserts[included].execute(*(str(wanted[source[i]]) for i in included))
                except Exception as exc:
                    raise ValueError(f"Cannot import {table} {uid}: {exc}") from exc
                inserted = True
        actual = read_batch(ids) if inserted else previous
        for uid in ids:
            if actual.get(uid) != expected[uid]:
                raise ValueError("Existing SCO record differs from snapshot: " + table + " " + uid)
        verified.update(actual)
    return verified
}

/// 从已核对的原生数据构造每张采购单的快照。收货凭据通过采购行与运输头双向关联。
ClassMethod BuildFacts(orders As %SYS.Python, lines As %SYS.Python, ships As %SYS.Python, receipts As %SYS.Python) [ Language = python ]
{
    from collections import defaultdict
    import iris, json

    cutoff = iris.cls("BasketRescue.CrunchCoLots")._GetParameter("SnapshotDate")
    order_lines = defaultdict(list)
    deliveries = defaultdict(list)
    for line in lines.values():
        if line["OrderId"] not in orders or line["Status"] != "Active" or line["Quantity"] <= 0:
            raise ValueError("Invalid purchase line " + line["ID"])
        order_lines[line["OrderId"]].append(line)
    for receipt in receipts.values():
        line = lines[receipt["OrderLineId"]]
        shipment = ships[receipt["ShipmentId"]]
        order = orders[line["OrderId"]]
        if (receipt["OrderId"] != line["OrderId"] or receipt["OrderLineNumber"] != line["lineNumber"]
                or receipt["ProductId"] != line["ProductId"] or receipt["UoM"] != line["UoM"]
                or shipment["SupplierId"] != order["SupplierId"] or shipment["DestinationId"] != order["ShipTo"]
                or receipt["Quantity"] <= 0):
            raise ValueError("Inconsistent shipment and purchase line " + receipt["ID"])
        deliveries[line["ID"]].append({
            "receipt": receipt["ID"], "shipment": shipment["ID"], "quantity": int(receipt["Quantity"]),
            "delivered": shipment["DeliveryDate"], "eta": shipment["ETA"], "status": shipment["Status"]
        })

    save = iris.sql.prepare("INSERT INTO BasketRescue.SupplierOrder "
                            "(OrderUID,Supplier,Warehouse,Requested,Outcome,Detail) VALUES (?,?,?,?,?,?)")
    for uid, order in orders.items():
        requested = order["RequestedDeliveryDate"][:10]
        completed = ""
        all_full = True
        detail_lines = []
        if not order_lines[uid]:
            raise ValueError("Order without active lines " + uid)
        for line in sorted(order_lines[uid], key=lambda r: int(r["lineNumber"])):
            needed = int(line["Quantity"])
            evidence = sorted(deliveries[line["ID"]], key=lambda r: (r["delivered"] or "9999", r["receipt"]))
            received = 0
            by_due = 0
            for receipt in evidence:
                day = receipt["delivered"][:10]
                if not day or day > cutoff:
                    continue
                previous = received
                received += receipt["quantity"]
                if day <= requested:
                    by_due += receipt["quantity"]
                if previous < needed <= received:
                    completed = max(completed, day)
            all_full = all_full and received >= needed
            detail_lines.append({"line": line["ID"], "sku": line["ProductId"], "unit": line["UoM"],
                                 "required": needed, "received": received, "byDue": by_due,
                                 "outstanding": max(0, needed-received), "receipts": evidence})
        if not all_full:
            completed = ""
        # 未来要求日单独列示；整单齐套日取各采购行首次足量收货日中的最晚一天。
        if requested > cutoff:
            status = "future"
        elif not all_full:
            status = "outstanding"
        elif completed <= requested:
            status = "on-time"
        else:
            status = "late"
        detail = {"asOf": cutoff, "supplier": order["SupplierId"], "order": uid, "warehouse": order["ShipTo"],
                  "requested": requested, "completedOn": completed, "status": status, "lines": detail_lines}
        try:
            save.execute(uid, order["SupplierId"], order["ShipTo"], requested, status, json.dumps(detail))
        except Exception as exc:
            raise ValueError(f"Saving supplier order {uid}: {exc!r}") from exc
}
}
