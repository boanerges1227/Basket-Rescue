"""Hourly outdoor RH for the CrunchCo Harrisburg site, served on the Compose network."""
from datetime import datetime
import json
import math
import os
from pathlib import Path
import sys
import tempfile
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import URLError
from urllib.request import Request, urlopen

SITE = "LOC-WARE-001"
START = 1796976000  # 2026-12-11 08:00 UTC
REPLAY = (63, 75, 81, 84, 69, 65)
LIVE_URL = "https://api.weather.gov/stations/KMDT/observations?limit=36"
STATION_CACHE = Path(tempfile.gettempdir()) / "basket-rescue-kmdt.json"


def sample(mode, hour, rh, clock):
    """Use the same contract for replay and live weather, including the original observation clock."""
    return dict(warehouse=SITE, mode=mode, observed=hour, clock=clock, rh=rh,
                source="Synthetic outdoor weather replay" if mode == "replay"
                else "NOAA/NWS KMDT Harrisburg airport outdoor station")


def replay(step):
    """Map each step to a deterministic six-hour humidity cycle so retries reproduce the same event."""
    if step in ("missing", "stale"):
        return sample("replay", START, None if step == "missing" else 95,
                      START if step == "missing" else START + 10800)
    if not step.isascii() or not step.isdecimal() or len(step) > 5:
        raise ValueError("Unknown replay step")
    index = int(step)
    hour = START + 3600 * index
    return sample("replay", hour, REPLAY[index % len(REPLAY)], hour)


def station(payload, now):
    """Select the latest quality-controlled observation from the last completed UTC hour. Treat invalid or absent values as missing."""
    observations = []
    boundary = now // 3600 * 3600
    for feature in payload["features"]:
        row = feature["properties"]
        if row["station"] != "https://api.weather.gov/stations/KMDT":
            raise ValueError("Unexpected station")
        observed = int(datetime.fromisoformat(row["timestamp"]).timestamp())
        if observed < boundary:
            observations.append((observed, row))
    if not observations:
        return sample("live", boundary - 3600, None, now)
    observed, row = max(observations, key=lambda entry: entry[0])
    humidity = row["relativeHumidity"]
    if humidity["unitCode"] != "wmoUnit:percent":
        raise ValueError("Unexpected humidity unit")
    rh = humidity["value"]
    if humidity.get("qualityControl") not in {"V", "S", "C", "G"}:
        rh = None
    if rh is not None and (type(rh) not in (int, float) or not math.isfinite(rh) or not 0 <= rh <= 100):
        raise ValueError("Invalid relative humidity")
    result = sample("live", observed // 3600 * 3600, rh, now)
    result["measured"] = observed
    return result


def live(now=None, opener=urlopen, cache=STATION_CACHE):
    """Prefer an official observation relayed by the operator over a direct request to the same endpoint."""
    now = int(time.time()) if now is None else now
    if cache.exists() and 0 <= now - int(cache.stat().st_mtime) < 300:
        result = station(json.loads(cache.read_bytes()), now)
        result["transport"] = "host HTTPS relay"
        return result
    request = Request(LIVE_URL, headers={"User-Agent": "BasketRescue-Humidity/1"})
    with opener(request, timeout=8) as response:
        result = station(json.load(response), now)
    result["transport"] = "direct HTTPS"
    return result


def cache_station(payload):
    """Validate the relay and atomically replace the cache. Freshness follows the observation time."""
    station(payload, int(time.time()))
    with tempfile.NamedTemporaryFile(dir=STATION_CACHE.parent, mode="w", delete=False) as handle:
        json.dump(payload, handle)
    os.replace(handle.name, STATION_CACHE)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        """Accept only known endpoints and keep a separate HTTP failure replay for testing."""
        if self.path == "/health":
            result, code = {"ready": True}, 200
        elif self.path == "/v1/replay/error":
            result, code = {"error": "Simulated upstream outage"}, 503
        elif self.path.startswith("/v1/replay/"):
            try:
                result, code = replay(self.path.removeprefix("/v1/replay/")), 200
            except ValueError as error:
                result, code = {"error": str(error)}, 400
        elif self.path == "/v1/live":
            try:
                result, code = live(), 200
            except (URLError, OSError, ValueError, KeyError, IndexError, TypeError):
                result, code = {"error": "NOAA KMDT observation feed unavailable"}, 502
        else:
            result, code = {"error": "Unknown endpoint"}, 404
        body = json.dumps(result, allow_nan=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    if sys.argv[1:] == ["--cache-station"]:
        cache_station(json.load(sys.stdin))
        sys.exit(0)
    ThreadingHTTPServer(("0.0.0.0", int(os.environ.get("PORT", 8080))), Handler).serve_forever()
