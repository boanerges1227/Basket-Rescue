#!/usr/bin/env python3
"""Run a loopback-only operator session for a single Basket Rescue order."""
import argparse
import hmac
import json
import os
from http import HTTPStatus
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
import secrets
import sqlite3
from journal import ledger
import subprocess
from socketserver import TCPServer
from threading import Lock
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, quote, urlsplit
from urllib.request import ProxyHandler, build_opener

ROOT = Path(__file__).resolve().parent
IRIS_COMMAND = """ try { set result=##class(BasketRescue.Transfer).WebAction($system.Util.GetEnviron("BR_ACTION"),$system.Util.GetEnviron("BR_ORDER"),$system.Util.GetEnviron("BR_PLAN"),$system.Util.GetEnviron("BR_DECISION")) write !,"BR_RESULT ",result.%ToJSON(),! } catch problem { zhalt 1 }
 halt
"""
LIFECYCLE_COMMAND = """ try { set payload=##class(%DynamicObject).%FromJSON($system.Util.GetEnviron("BR_BODY")),result=##class(BasketRescue.Lifecycle).Post($system.Util.GetEnviron("BR_ORDER"),payload,$system.Util.GetEnviron("BR_ACTOR"),+$system.Util.GetEnviron("BR_WRITE_OFF")) write !,"BR_RESULT ",result.%ToJSON(),! } catch problem { zhalt 1 }
 halt
"""
# Recompute the decision under the local operator identity before freezing it.
SAVE_COMMAND = """ try { set cmd=##class(%DynamicObject).%FromJSON($system.Util.GetEnviron("BR_BODY")),result=##class(BasketRescue.RescueDecision).Save(cmd,$system.Util.GetEnviron("BR_ORDER"),$system.Util.GetEnviron("BR_ACTOR")) write !,"BR_RESULT ",result.%ToJSON(),! } catch problem { zhalt 1 }
 halt
"""
# 复核命令只由独立的回环会话发出，身份和主管标志固定在服务进程中。
REVIEW_COMMAND = """ try { set cmd=##class(%DynamicObject).%FromJSON($system.Util.GetEnviron("BR_BODY")),result=##class(BasketRescue.CoverageReview).Apply(cmd,$system.Util.GetEnviron("BR_ACTOR"),+$system.Util.GetEnviron("BR_SUPERVISOR")) write !,"BR_RESULT ",result.%ToJSON(),! } catch e { zhalt 1 }
 halt
"""
LIST_COMMAND = """ write !,"BR_RESULT ",##class(BasketRescue.CoverageReview).List().%ToJSON(),!
 halt
"""
ASSETS = {"": ("index.html", "text/html")}
for name in ("dual.js", "coverage.js", "coverage-risk.js", "coverage-view.js", "coverage-review.js", "desk-rules.js", "desk-ai.js", "desk.js", "app.js", "suppliers.js", "command.js", "lifecycle.js", "forecast.js", "rescue.js",
             "i18n.js", "i18n-command.js", "i18n-purchase.js", "i18n-warehouse.js"):
    ASSETS[name] = (name, "text/javascript")
ASSETS["inbound.json"] = ("inbound.json", "application/json")
ASSETS["sales.json"] = ("sales.json", "application/json")
for name in ("dual.css", "coverage.css", "desk.css", "styles.css", "command.css"):
    ASSETS[name] = (name, "text/css")


class LocalSession(ThreadingHTTPServer):
    """Bind directly to the numeric loopback address without a reverse DNS lookup."""

    request_queue_size = 64

    def server_bind(self):
        TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address


class Console(BaseHTTPRequestHandler):
    """Serve the operator's console and order-scoped native transfer commands."""

    def log_message(self, *args):
        """Keep bootstrap links and credentials out of access logs."""

    def reply(self, status, body=b"", mime="application/json", headers=()):
        """Send a non-cacheable response with an explicit size and content policy."""
        self.send_response(status)
        self.send_header("Content-Type", mime + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'self'; img-src 'self' data:; object-src 'none'; frame-ancestors 'none'; base-uri 'none'")
        for name, value in headers:
            self.send_header(name, value)
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            # 切换页面时客户端会主动取消已过时的读取，不能再向断开的连接发送第二个响应。
            self.close_connection = True

    def error_json(self, status, message):
        """Return a message the order page can display."""
        self.reply(status, json.dumps({"error": message}).encode())

    def signed_in(self):
        """Require this session's host and an unguessable operator cookie."""
        cookies = SimpleCookie()
        cookies.load(self.headers.get("Cookie", ""))
        value = cookies.get(self.server.cookie_name)
        return (self.headers.get("Host") == self.server.host and value and
                hmac.compare_digest(value.value.encode(), self.server.cookie.encode()))

    def journal(self, body=None):
        """复用登录和同源保护，只有参与演练的订单会话能登记采购答复。"""
        if self.server.order not in ("BR14-A","BR14-B","BR14-C"):
            return self.error_json(403, "Order outside rehearsal.")
        try:
            data=ledger(ROOT/".local"/("supplier-%s.sqlite" % urlsplit(self.server.data_url).port),self.server.actor,body)
            return self.reply(200,json.dumps(data).encode())
        except ValueError:
            return self.error_json(409,"Verify reference, version and quantities.")
        except (OSError, sqlite3.Error):
            return self.error_json(503,"Journal unavailable.")

    def do_GET(self):
        """Exchange the single-use start link for a cookie or read the workspace."""
        path = urlsplit(self.path).path
        if self.headers.get("Host") != self.server.host:
            return self.error_json(403, "Use the local session address.")
        if path.startswith("/start/"):
            with self.server.start_lock:
                if not self.server.first_link or not hmac.compare_digest(path[7:].encode(), self.server.first_link.encode()):
                    return self.error_json(403, "Start link expired.")
                self.server.first_link = None
            target = "/basket-rescue/#/orders/" + quote(self.server.order, safe="")
            if self.server.coverage:
                target = "/basket-rescue/#/rescue?view=coverage"
            if self.server.decision:
                target += "?decision=" + self.server.decision
            return self.reply(303, headers=[("Location", target), ("Set-Cookie",
                self.server.cookie_name + "=" + self.server.cookie + "; HttpOnly; SameSite=Strict; Path=/basket-rescue/")])
        # Native BI and issue links use the SCO gateway rather than the temporary operator port.
        dashboard = "/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen"
        if path == dashboard or re.fullmatch(r"/api/SC/scdata/v1/issues/[A-Za-z0-9_-]{1,120}", path):
            gateway = urlsplit(self.server.data_url)
            target = path
            if path == dashboard:
                # Redirect only to the two installed warehouse dashboards and preserve the selected language.
                choices = parse_qs(urlsplit(self.path).query).get("DASHBOARD")
                view = "Warehouse-zh-CN" if choices == ["Basket Rescue/Warehouse-zh-CN.dashboard"] else "Warehouse"
                target = dashboard + "?DASHBOARD=Basket%20Rescue/" + view + ".dashboard"
            return self.reply(303, headers=[("Location", f"{gateway.scheme}://{gateway.netloc}{target}")])
        if not self.signed_in():
            return self.error_json(403, "Open the start link printed by the operator session.")
        base = "/basket-rescue/"
        if not path.startswith(base):
            return self.error_json(404, "Unknown page.")
        name = path[len(base):]
        if name == "coverage-review" and self.server.coverage:
            return self.run_iris(["docker", "compose", "exec", "-T"], LIST_COMMAND)
        if name=="supplier-journal":
            return self.journal()
        if name in ASSETS:
            filename, mime = ASSETS[name]
            return self.reply(200, (ROOT / "web" / filename).read_bytes(), mime)
        if (name in {"allocation", "lots/next", "suppliers", "lifecycle", "forecast-data", "rescue"}
                or re.fullmatch(r"rescue-decisions/[a-f0-9]{64}(?:/check)?", name)):
            # Forward only these read-only projections to the fixed local gateway.
            query = urlsplit(self.path).query
            url = self.server.data_url.removesuffix("data") + name + ("?" + query if query else "")
            try:
                with self.server.reader.open(url, timeout=15) as response:
                    return self.reply(200, response.read())
            except HTTPError as failure:
                return self.reply(failure.code, failure.read())
            except (URLError, OSError):
                return self.error_json(503, "SCO data is unavailable.")
        if name == "data":
            try:
                with self.server.reader.open(self.server.data_url + "?" + urlsplit(self.path).query, timeout=15) as response:
                    data = json.load(response)
                data.update(operatorOrder=self.server.order, operatorActor=self.server.actor,
                            allowWriteoff=self.server.allow_writeoff, coverageReview=self.server.coverage,
                            coverageSupervisor=self.server.supervisor)
                return self.reply(200, json.dumps(data).encode())
            except (URLError, ValueError, OSError):
                return self.error_json(503, "SCO data is unavailable.")
        self.error_json(404, "Unknown page.")

    def do_POST(self):
        """Bind each command to the operator's order, origin and stored plan."""
        if (not self.signed_in() or self.headers.get("Origin") != "http://" + self.server.host
                or self.headers.get("X-Basket-Rescue") != "dispatch"):
            return self.error_json(403, "Open the local operator session.")
        # Use the order-scoped session identity and its write-off permission for lifecycle changes.
        command = ["docker", "compose", "exec", "-T", "-e", "BR_ORDER=" + self.server.order,
                   "-e", "BR_ACTOR=" + self.server.actor]
        script = IRIS_COMMAND
        save_decision = self.path == "/basket-rescue/rescue-decisions"
        journal = self.path == "/basket-rescue/supplier-journal"
        review = self.path == "/basket-rescue/coverage-review"
        if review != self.server.coverage:
            return self.error_json(403, "Wrong session scope.")
        if review or journal or save_decision or self.path == "/basket-rescue/actions/" + self.server.order + "/lifecycle":
            if self.headers.get_content_type() != "application/json":
                return self.error_json(415, "Send a JSON object.")
            try:
                size = int(self.headers.get("Content-Length", "0"))
                if not 0 < size <= 8192:
                    return self.error_json(400, "Invalid action body size.")
                body = json.loads(self.rfile.read(size))
                if not isinstance(body, dict):
                    raise ValueError
            except (ValueError, UnicodeError):
                return self.error_json(400, "Invalid action body.")
            if journal:
                return self.journal(body)
            command.extend(["-e", "BR_BODY=" + json.dumps(body, ensure_ascii=True),
                            "-e", "BR_WRITE_OFF=" + str(int(self.server.allow_writeoff))])
            script = SAVE_COMMAND if save_decision else LIFECYCLE_COMMAND
            if review:
                command.extend(["-e", "BR_SUPERVISOR=" + str(int(self.server.supervisor))])
                script = REVIEW_COMMAND
        else:
            match = re.fullmatch(r"/basket-rescue/actions/([^/]+)/(quote|confirm|ship|receive|assemble|dispatch)(?:/([1-9][0-9]{0,17}))?", self.path)
            if not match or match[1] != self.server.order or (match[2] != "quote") != bool(match[3]):
                return self.error_json(404, "Unknown order or action.")
            decision = self.headers.get("X-Basket-Decision", self.server.decision or "")
            if self.server.decision and decision != self.server.decision:
                return self.error_json(403, "Use the decision authorized for this session.")
            if decision and not re.fullmatch(r"[a-f0-9]{64}", decision):
                return self.error_json(400, "Invalid decision identifier.")
            command.extend(["-e", "BR_DECISION=" + decision])
            command.extend(["-e", "BR_ACTION=" + match[2], "-e", "BR_PLAN=" + (match[3] or "")])
        return self.run_iris(command, script)

    def run_iris(self, command, script):
        """仅执行内置的 IRIS 入口，解析固定响应前缀。"""
        command.extend(["sco", "iris", "session", "IRIS", "-U", "SC"])
        try:
            run = subprocess.run(command, cwd=ROOT, input=script, capture_output=True,
                                 text=True, timeout=30, check=True)
            result = next(json.loads(line[10:]) for line in run.stdout.splitlines() if line.startswith("BR_RESULT "))
        except (OSError, subprocess.SubprocessError, StopIteration, ValueError):
            return self.error_json(503, "SCO did not return a result. Retry the same action.")
        self.reply(409 if "error" in result else HTTPStatus.OK, json.dumps(result).encode())


def main():
    """Authorize a single order for the lifetime of this foreground process."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("order", nargs="?", default="")
    parser.add_argument("--coverage-review", action="store_true", help="Open the isolated kit review session")
    parser.add_argument("--supervisor", action="store_true", help="Allow final confirmation in this review session")
    parser.add_argument("--port", type=int, default=52874)
    parser.add_argument("--actor", default="Local operator", help="Display name recorded in the order history")
    parser.add_argument("--allow-writeoff", action="store_true", help="Allow this operator to resolve a recorded shortage by write-off")
    parser.add_argument("--decision", help="Open the order quote from a saved multi-order decision")
    args = parser.parse_args()
    if args.decision and not re.fullmatch(r"[a-f0-9]{64}", args.decision):
        parser.error("Supply a valid decision identifier.")
    if not args.actor.strip() or len(args.actor) > 60 or not args.actor.isprintable():
        parser.error("Supply a printable actor name up to 60 characters.")
    if args.coverage_review and (args.order or args.decision or args.allow_writeoff):
        parser.error("Use a separate coverage session.")
    if args.supervisor and not args.coverage_review:
        parser.error("Supervisor approval requires --coverage-review.")
    if not args.coverage_review and not re.fullmatch(r"[A-Za-z0-9_-]{1,60}", args.order):
        parser.error("Use an order ID containing letters, digits, underscores or hyphens.")
    gateway = int(os.getenv("BASKET_RESCUE_WEB_PORT", "52873"))
    with LocalSession(("127.0.0.1", args.port), Console) as server:
        server.host = f"127.0.0.1:{server.server_port}"
        server.data_url = f"http://127.0.0.1:{gateway}/basket-rescue/data"
        server.reader = build_opener(ProxyHandler({}))
        server.decision = args.decision
        server.order = args.order
        server.actor = args.actor.strip()
        server.allow_writeoff = args.allow_writeoff
        server.first_link = secrets.token_urlsafe(32)
        server.coverage = args.coverage_review
        server.supervisor = args.supervisor
        server.cookie_name = "br_dispatch_" + str(server.server_port)
        server.cookie = secrets.token_urlsafe(32)
        server.start_lock = Lock()
        print(f"http://{server.host}/start/{server.first_link}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
