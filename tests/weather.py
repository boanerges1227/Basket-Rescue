#!/usr/bin/env python3
"""Verify the replay and live adapter contract against sample upstream responses."""
import io
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "weather"))
from server import START, live, replay, station


class WeatherTest(unittest.TestCase):
    def test_replay(self):
        """Repeated steps must reproduce the same hour and distinguish missing from delayed observations."""
        self.assertEqual([replay(str(i))["rh"] for i in range(6)], [63, 75, 81, 84, 69, 65])
        self.assertEqual(replay("1"), replay("1"))
        self.assertIsNone(replay("missing")["rh"])
        self.assertEqual(replay("stale")["clock"] - START, 10800)
        with self.assertRaises(ValueError):
            replay("-1")

    def test_live(self):
        """Restrict observations to the current hour and reject invalid units or values."""
        from datetime import datetime, timezone

        def reading(epoch, rh):
            """Build an upstream observation with station ID, UTC timestamp, quality flags and units."""
            return {"properties": {"station": "https://api.weather.gov/stations/KMDT",
                    "timestamp": datetime.fromtimestamp(epoch, timezone.utc).isoformat(),
                    "relativeHumidity": {"unitCode": "wmoUnit:percent", "value": rh, "qualityControl": "V"}}}

        payload = {"features": [reading(START + 3600, 98), reading(START + 2700, 54), reading(START, 60)]}

        def opener(request, timeout):
            """Provide a sample upstream stream and verify the official endpoint and timeout."""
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
