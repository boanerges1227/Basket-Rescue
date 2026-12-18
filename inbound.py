from datetime import date


def build(tables, day='2026-12-11'):
    """从四表提取PART001/PART004在途运输行，逾期优先排序。"""
    pos = tables['purchaseOrders']               # ID,SupplierId,PlacedDate,ShipTo
    pols = tables['purchaseOrderLines']          # ID,OrderId,ProductId,Quantity,UoM,Status
    ships = tables['supplyShipments']            # ID,SupplierId,Status,DestinationId,ShipDate,ETA,DeliveryDate
    slines = tables['supplyShipmentLines']       # ID,ShipmentId,OrderLineId,OrderId,ProductId,Quantity,UoM

    def idx(rows, key, label):
        """构建ID索引，检查重复ID，重复抛ValueError。"""
        d = {}
        for r in rows:
            if not r[key] or r[key] in d:
                raise ValueError(f"{label} ID重复: {r[key]}")
            d[r[key]] = r
        return d

    po_map = idx(pos, 'ID', 'purchaseOrders')
    pol_map = idx(pols, 'ID', 'purchaseOrderLines')
    ship_map = idx(ships, 'ID', 'supplyShipments')

    # 同一发运可以拆为多行，但运输行 ID 不可重复。
    result = []
    for sl in idx(slines, 'ID', 'supplyShipmentLines').values():
        pol = pol_map.get(sl['OrderLineId'])
        if sl['ProductId'] not in ('PART001', 'PART004') and (not pol or pol['ProductId'] not in ('PART001','PART004')):
            continue
        ship = ship_map.get(sl['ShipmentId'])
        po = po_map.get(sl['OrderId'])
        if not (ship and po and pol):
            raise ValueError('运输关联缺失 ' + sl['ID'])
        if ship['DeliveryDate'] or po['PlacedDate'][:10] > day or ship['ShipDate'][:10] > day:
            continue
        for stamp in (po['PlacedDate'], ship['ShipDate'], ship['ETA'] or day):
            date.fromisoformat(stamp[:10])
        if not (pol['Status']=='Active' and ship['Status']=='Shipped'
                and po['ShipTo']==ship['DestinationId']=='LOC-WARE-001'
                and po['SupplierId'] and po['SupplierId']==ship['SupplierId']
                and sl['OrderId']==pol['OrderId'] and sl['ProductId']==pol['ProductId']
                and pol['UoM'].upper()==sl['UoM'].upper()=='EACH'):
            raise ValueError('在途行字段不匹配 ' + sl['ID'])
        # 发运数量必须为正整数，否则抛ValueError
        try:
            qty = int(sl['Quantity'])
        except (ValueError, TypeError):
            raise ValueError(f"运输行数量非整数: {sl['ID']}")
        if qty <= 0:
            raise ValueError(f"运输行数量非正整数: {sl['ID']}")
        # 构建结果行，ETA取前10位，空则空字符串
        eta = ship['ETA'][:10] if ship['ETA'] else ''
        result.append({
            'sku': pol['ProductId'], 'supplier': po['SupplierId'],
            'po': pol['OrderId'], 'line': pol['ID'],
            'shipment': sl['ShipmentId'], 'id': sl['ID'],
            'qty': qty, 'eta': eta, 'shipDate': ship['ShipDate'][:10],
        })

    # 空 ETA 无法判定逾期，另列在有日期的运输行之后。
    result.sort(key=lambda r: (not r['eta'], r['eta'], r['id']))
    return result
