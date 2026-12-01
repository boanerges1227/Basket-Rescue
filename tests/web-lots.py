#!/usr/bin/env python3
"""Exercise the live lot lookup through the gateway. 通过网关测试真实批次响应。"""

import json
import os
from urllib.error import HTTPError
from urllib.request import urlopen


def lookup(query):
    """Read the actual HTTP status and JSON response. 读取接口状态与 JSON。"""
    port = os.environ.get("BASKET_RESCUE_WEB_PORT", "52873")
    url = f"http://127.0.0.1:{port}/basket-rescue/lots/next?{query}"
    try:
        response = urlopen(url, timeout=10)
    except HTTPError as error:
        response = error
    with response:
        assert response.headers.get_content_type() == "application/json", response.headers
        assert response.headers["Cache-Control"] == "no-store", response.headers
        return response.status, json.load(response)


def main():
    """Check a real lot, absence and invalid parameters. 验证推荐、跳过原因、目录和非法参数。"""
    status, data = lookup("item=PART002")
    assert status == 200 and data["asOf"] == "2026-12-11", (status, data)
    assert data["cutoff"] == "2027-01-01", data
    assert data["lot"] == {
        "lotId": "1c9129bd-4003-4e36-a232-46e49e7400e1",
        "expiresAt": "2027-01-02 16:48:00",
        "expiresOn": "2027-01-02",
        "warehouse": "LOC-WARE-001",
        "available": 1560,
        "unit": "Each",
    }, data
    status, data = lookup("item=PART004&asOf=2026-12-11")
    assert status == 200 and data["lot"]["available"] == 93, (status, data)
    assert len(data["catalog"]) == 16 and data["catalog"][3] == {
        "item": "PART004", "name": "Gingerbread Cookies (10 ct)"
    }, data
    assert len(data["skipped"]) == 5 and [lot["reason"] for lot in data["skipped"]] == [
        "expired", "short-life", "short-life", "short-life", "short-life"
    ], data
    assert data["skipped"][-1] == {
        "lotId": "d205327a-20e4-4eb7-a7a7-1fb601614e7a", "expiresOn": "2027-01-01",
        "warehouse": "LOC-WARE-001", "available": 70, "unit": "Each", "reason": "short-life",
    }, data
    catalog = data["catalog"]
    for query in ("item=UNKNOWN-BR-TEST", "item=PART002&asOf=2027-05-01"):
        status, data = lookup(query)
        assert status == 200 and data["lot"] is None and data["catalog"] == catalog, (query, status, data)
        assert len(data["skipped"]) == (0 if "UNKNOWN" in query else 6), data
    for query in ("", "item=PART002&asOf=2026-02-29", "item=PART002&item=PART004", "item=PART002&asOf="):
        status, data = lookup(query)
        assert status == 400 and data["error"], (query, status, data)
    print("PASS: CrunchCo live HTTP lookup, boundary, absence and validation")


if __name__ == "__main__":
    main()
