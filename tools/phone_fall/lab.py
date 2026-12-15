"""Offline phone IMU lab. Network access is needed only for explicit data fetch / Gradle."""

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import threading
from urllib.parse import urlsplit
import webbrowser

import evaluate as ev
from records import HERE, HOME, prepare, save, parse_upload, uma
from scenarios import synthetic

WEB = HERE / "web"


def catalog():
    items = []
    for name in ("UMAFall", "IPqM", "Synthetic", "Local"):
        path = HOME / (name + ".json")
        if path.exists():
            items.extend(json.loads(path.read_text()))
    return items


def evaluate(refresh=False):
    old = HOME / "reports/results.json"
    items = catalog()
    if (
        not refresh
        and old.exists()
        and all((old.parent / name).exists() for name in ("metrics.csv", "trials.csv", "delta.csv"))
    ):
        cache = json.loads(old.read_text())
        if cache["code"] == ev.hashes() and len(items) == len(cache["records"]):
            if all(
                all(record[k] == v for k, v in meta.items())
                for meta, record in zip(items, cache["records"])
            ):
                return cache["records"]
    print(f"Replaying {len(items)} recordings...", flush=True)
    rows = ev.replay(items)
    ev.report(rows)
    return rows


class Handler(BaseHTTPRequestHandler):
    def send(self, body, kind="application/json", status=200):
        data = body.encode() if isinstance(body, str) else body
        self.send_response(status)
        self.send_header("Content-Type", kind + "; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header(
            "Content-Security-Policy",
            "default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'",
        )
        self.end_headers()
        self.wfile.write(data)

    def local(self):
        return self.headers.get("Host") == self.server.host

    def do_GET(self):
        if not self.local():
            return self.send_error(403)
        path = urlsplit(self.path).path
        if path in ("/", "/lab.css", "/lab.js", "/words.js"):
            file = WEB / (path[1:] or "index.html")
            kind = {".html": "text/html", ".js": "text/javascript", ".css": "text/css"}
            return self.send(file.read_bytes(), kind[file.suffix])
        if path == "/records":
            return self.send(json.dumps(self.server.rows))
        if path in ("/metrics.csv", "/trials.csv", "/results.json", "/delta.csv"):
            with self.server.lock:
                return self.send(
                    (HOME / "reports" / path[1:]).read_bytes(),
                    "text/csv" if path.endswith(".csv") else "application/json",
                )
        if path.startswith("/trace/"):
            item = next((r for r in self.server.rows if r["id"] == path[7:]), None)
            if item:
                with self.server.lock:
                    detail = ev.replay([item], trace=True)[0]
                return self.send(json.dumps(detail))
        self.send_error(404)

    def do_POST(self):
        if (
            not self.local()
            or self.headers.get("Origin") != "http://" + self.server.host
            or self.headers.get_content_type() != "application/json"
        ):
            return self.send_error(403)
        size = int(self.headers.get("Content-Length", 0))
        if not 0 < size <= 24 * 1024**2:
            return self.send_error(413)
        try:
            body = json.loads(self.rfile.read(size))
            if self.path == "/batch":
                ids = set(body["ids"])
                rows = [r for r in self.server.rows if r["id"] in ids]
                if not rows:
                    return self.send_error(400)
                return self.send(json.dumps(list(ev.groups(rows))))
            if self.path == "/import":
                key, meta, samples = parse_upload(**body)
                with self.server.lock:
                    if not any(r["id"] == key for r in self.server.rows):
                        item = save(key, meta, samples)
                        result = ev.replay([item])[0]
                        path = HOME / "Local.json"
                        items = json.loads(path.read_text()) if path.exists() else []
                        tmp = path.with_suffix(".tmp")
                        tmp.write_text(json.dumps(items + [item]))
                        tmp.replace(path)
                        self.server.rows = self.server.rows + [result]
                        ev.report(self.server.rows)
                return self.send(json.dumps(key))
        except (ValueError, KeyError, TypeError, OverflowError, IndexError, AttributeError):
            return self.send_error(400)
        self.send_error(404)


def serve(rows, port, launch):
    with ThreadingHTTPServer(("127.0.0.1", port), Handler) as server:
        server.rows = rows
        server.lock = threading.Lock()
        server.host = f"127.0.0.1:{server.server_port}"
        url = "http://" + server.host
        print(url, flush=True)
        if launch:
            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fetch", action="store_true", help="Prepare both licensed public sources")
    parser.add_argument("--batch", action="store_true", help="Recompute reports and exit")
    parser.add_argument("--no-open", action="store_true")
    parser.add_argument("--port", type=int, default=0)
    args = parser.parse_args()
    ev.build()
    if args.fetch:
        from records import chest

        prepare("UMAFall", uma())
        prepare("IPqM", chest())
    if args.fetch or args.batch or not (HOME / "Synthetic.json").exists():
        prepare("Synthetic", synthetic())
    rows = evaluate(args.batch or args.fetch)
    if not args.batch:
        serve(rows, args.port, not args.no_open)


if __name__ == "__main__":
    main()
