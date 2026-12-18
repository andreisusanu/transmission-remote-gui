#!/usr/bin/env python3
"""Double-clicking a torrent opens its details window: Info / Peers / Files, on its own data.

Runs against a loopback mock server, so every value shown is known.
"""
import json
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, os.path.dirname(__file__))
import trgui_uitest as ui

APP = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ui.ROOT, "dist", "Transmission Remote GUI.app")
T = "table 1 of scroll area 1 of group 1 of splitter group 1 of group 2 of splitter group 1 of group 1 of window 1"
failed = []
now = int(time.time())
rows = [
    {"id": i, "name": f"details-{i}", "hashString": str(i) * 40, "addedDate": now - i * 1000, "status": 4,
     "startDate": now - 7200, "activityDate": now - 1020, "totalSize": 1 << 30, "sizeWhenDone": 1 << 30,
     "leftUntilDone": 1 << 29, "desiredAvailable": 1 << 28, "percentDone": 0.5, "uploadRatio": 0.2,
     "uploadedEver": 1 << 27, "downloadedEver": 1 << 29, "downloadDir": "/test", "labels": ["TV"],
     "pieceCount": 128, "pieceSize": 8 << 20, "isPrivate": False, "magnetLink": "magnet:?xt=urn:btih:" + str(i) * 40,
     "files": [{"name": f"file-{i}.bin", "length": 1 << 30, "bytesCompleted": 1 << 29}],
     "fileStats": [{"bytesCompleted": 1 << 29, "wanted": True, "priority": 0}],
     "peers": [{"address": f"192.0.2.{i}", "clientName": "Mock", "progress": 1, "rateToClient": 0, "rateToPeer": 0}],
     "trackers": [], "trackerStats": []}
    for i in (1, 2)
]
mutations = []


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        args, method, response = request.get("arguments", {}), request["method"], {}
        if method == "torrent-get":
            picked = [r for r in rows if "ids" not in args or r["id"] in args["ids"] or r["hashString"] in args["ids"]]
            response = {"torrents": [{k: v for k, v in r.items() if k in args["fields"]} for r in picked]}
        elif method == "session-get":
            response = {"version": "4.0.5", "rpc-version": 17, "download-dir": "/test"}
        elif method == "session-stats":
            response = {"torrentCount": len(rows), "activeTorrentCount": 0, "pausedTorrentCount": 0,
                        "downloadSpeed": 0, "uploadSpeed": 0}
        elif method == "free-space":
            response = {"size-bytes": 1000000}
        elif method == "torrent-set":
            mutations.append(args)
        payload = json.dumps({"result": "success", "arguments": response}).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def check(name, ok, detail=""):
    print(f"  {'✓' if ok else '✗'} {name}{'' if ok else ' → ' + str(detail)}", flush=True)
    if not ok:
        failed.append(name)


def double_click(x, y):
    ui.jxa(f'''ObjC.import("CoreGraphics"); ObjC.import("Foundation");
function ev(t, n) {{ var e = $.CGEventCreateMouseEvent($(), t, $.CGPointMake({x}, {y}), 0);
  if (n) $.CGEventSetIntegerValueField(e, 1, n); $.CGEventPost(0, e); $.NSThread.sleepForTimeInterval(0.05); }}
ev(5, 0); ev(1, 1); ev(2, 1); ev(1, 2); ev(2, 2);''')


def titles():
    return ui.ax("set AppleScript's text item delimiters to linefeed\nreturn (name of every window) as text").splitlines()


def choose_tab(name):
    ui.ax(f'perform action "AXPress" of (first radio button of tab group 1 of group 1 of window "details-2" whose description is "{name}")')


mock = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
threading.Thread(target=mock.serve_forever, daemon=True).start()
ui.PORT = mock.server_port
ui.RPC = f"http://127.0.0.1:{ui.PORT}/transmission/rpc"
ui.ensure_daemon = lambda: None
try:
    ui.setup(APP)
    ui.defaults("appLanguage", "english")
    ui.launch(); ui.assert_isolated(); ui.activate()
    ui.wait_for(lambda: ui.ax(f"count rows of {T}") == "2", what="fixture torrents")
    double_click(*ui.position(f"UI element 1 of row 2 of {T}"))   # newest first: row 2 is details-2
    ui.wait_for(lambda: "details-2" in titles(), what="details window")
    check("double-click opens a window named after the torrent", len(titles()) == 2, titles())
    ui.wait_for(lambda: ui.id_exists("details.info"), what="Info tab")
    ui.wait_for(lambda: "128 pieces" in ui.dump(), what="extended fields in Info")
    check("Info shows the torrent's data", True)
    if os.environ.get("UITEST_SHOT"):
        ui.screenshot(os.environ["UITEST_SHOT"])
    for expected in ("Peers", "Files", "Info"):
        ui.ax("key code 48")
        ui.wait_for(lambda: ui.ax('value of (first radio button of tab group 1 of group 1 of window "details-2" '
                                  f'whose description is "{expected}")') == "1", what=f"Tab key selecting {expected}")
    check("the Tab key cycles Info / Peers / Files", True)
    choose_tab("Files")
    ui.wait_for(lambda: ui.id_exists("files.row.file-2.bin"), what="file row")
    ui.id_click("files.wanted.file-2.bin")
    ui.wait_for(lambda: mutations, what="torrent-set from the window")
    check("the file checkbox changes this torrent's file",
          mutations[0].get("files-unwanted") == [0] and mutations[0]["ids"] == [2], mutations)
    choose_tab("Peers")
    ui.wait_for(lambda: "192.0.2.2" in ui.dump(), what="peer row")
    check("Peers lists the torrent's peer", True)
    del rows[1]
    ui.wait_for(lambda: ui.id_exists("details.unavailable"), timeout=30, what="removed torrent message")
    check("a removed torrent is reported instead of stale data", True)
    ui.ax("key code 53")
    ui.wait_for(lambda: len(titles()) == 1, what="details window closed by Escape")
    check("Escape closes the details window", True)
finally:
    ui.teardown()
    mock.shutdown()
print(f"\n{len(failed)} failed", flush=True)
sys.exit(bool(failed))
