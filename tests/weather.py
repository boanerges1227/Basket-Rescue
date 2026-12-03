#!/usr/bin/env python3
"""验证回放边界与真实天气适配的数据契约；上游响应样例不作为实时联网证据。"""
import io
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "weather"))
from server import START, live, replay, station


class WeatherTest(unittest.TestCase):
    def test_replay(self):
        """同一步重复读取必须返回同一小时；缺测与延迟有独立标记。"""
        self.assertEqual([replay(str(i))["rh"] for i in range(6)], [63, 75, 81, 84, 69, 65])
        self.assertEqual(replay("1"), replay("1"))
        self.assertIsNone(replay("missing")["rh"])
        self.assertEqual(replay("stale")["clock"] - START, 10800)
        with self.assertRaises(ValueError):
            replay("-1")

    def test_live(self):
        """只选择当前小时，不使用未来预报，不接受上游单位或数值错误。"""
        from datetime import datetime, timezone

        def reading(epoch, rh):
            """构造带官方站号、UTC 时刻、质控与单位的模拟上游观测。"""
            return {"properties": {"station": "https://api.weather.gov/stations/KMDT",
                    "timestamp": datetime.fromtimestamp(epoch, timezone.utc).isoformat(),
                    "relativeHumidity": {"unitCode": "wmoUnit:percent", "value": rh, "qualityControl": "V"}}}

        payload = {"features": [reading(START + 3600, 98), reading(START + 2700, 54), reading(START, 60)]}

        def opener(request, timeout):
            """构造上游流，验证固定官方端点与超时配置。"""
            self.assertIn("api.weather.gov/stations/KMDT/", request.full_url)
            self.assertGreater(timeout, 0)
            return io.BytesIO(json.dumps(payload).encode())

        result = live(START + 3700, opener, Path("/unused-station-cache"))
        self.assertEqual((result["rh"], result["observed"], result["measured"]), (54, START, START + 2700))
        self.assertIsNone(station(payload, START)["rh"])
        payload["features"][1]["properties"]["relativeHumidity"]["value"] = 110
        with self.assertRaises(ValueError):
            station(payload, START + 3700)


if __name__ == "__main__":
    unittest.main()
