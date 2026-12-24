"""Plays the backend and an Android phone for one test, so the iPhone app's sync is used for real.
It speaks the same protocol as the backend in the Android project, only without a database."""
import http.server, json, ssl, sys, time

rows, seq, clock = {}, 0, lambda: int(time.time() * 1000)

def change(uid, kind, at, fields=None, deleted=False):
    global seq
    r = rows.setdefault(uid, dict(uid=uid, kind=kind, fields={}, stamps={}, gone=0, seq=0))
    if deleted: r["gone"] = max(r["gone"], at)
    else:
        for k, v in fields.items():
            if at > r["stamps"].get(k, 0): r["fields"][k], r["stamps"][k] = v, at
    seq += 1; r["seq"] = seq

def shape(r):
    gone = r["gone"] > 0 and r["gone"] >= max([0, *r["stamps"].values()])
    return dict(uid=r["uid"], kind=r["kind"], deleted=gone, fields={} if gone else r["fields"])

def android():
    """What the other phone does once it sees the iPhone's work."""
    for r in list(rows.values()):
        f = r["fields"]
        if (f.get("title") or "").lower() == "typed on iphone": change(r["uid"], "task", clock(), dict(title="Renamed on Android"))
        if f.get("title") == "Waits on Android" and f.get("completed") and not r["gone"]: change(r["uid"], "task", clock() + 1, deleted=True)

class Server(http.server.BaseHTTPRequestHandler):
    def answer(self, code, o):
        d = json.dumps(o).encode(); self.send_response(code); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(d))); self.end_headers(); self.wfile.write(d)
    def handle_any(self):
        b = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or "{}"); token = self.headers.get("Authorization", "")
        print(self.command, self.path, json.dumps(b), flush=True)
        if self.path == "/v1/auth/register": return self.answer(200, dict(token="aura_test", recoveryKey="TEST-RECOVERY-KEY")) if token == "Bearer owner-token" else self.answer(401, dict(error="Wrong access token."))
        if token != "Bearer aura_test": return self.answer(401, dict(error="Sign in again."))
        if self.path == "/v1/auth/devices": return self.answer(200, dict(devices=[dict(id="1", name="iPhone", addedAt=clock(), lastSeen=clock(), current=True), dict(id="2", name="OnePlus", addedAt=clock(), lastSeen=clock(), current=False)]))
        if self.path == "/v1/account": rows.clear(); return self.answer(200, dict(ok=True))
        if self.path != "/v1/sync": return self.answer(404, dict(error="Not found."))
        for c in b["changes"]: change(c["uid"], c["kind"], c["at"], c.get("fields"), c.get("deleted", False))
        sent = {c["uid"] for c in b["changes"]}
        page = [shape(r) for r in rows.values() if r["seq"] > b["cursor"] or r["uid"] in sent]
        self.answer(200, dict(records=page, cursor=seq, more=False)); android()
    do_GET = do_POST = do_DELETE = handle_any
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass

change("android-task-1", "task", clock(), dict(title="Waits on Android", description="", date=time.strftime("%Y-%m-%d"), startTime=None, durationMinutes=None, deadline=None, priority="HIGH", category="Study", reminders="", completed=False,
    completedAt=None, recurrence=None, doneThrough=None, excludedDates="", notes="", isEvent=False, syncToCalendar=False, remindersActiveFrom=None))
class Secure(http.server.ThreadingHTTPServer):
    # The TLS greeting happens in each connection's own thread, so one slow connection can't hold up the rest.
    def finish_request(self, request, address):
        try: c = tls.wrap_socket(request, server_side=True)
        except OSError as e: return print("greeting failed:", e, flush=True)
        print("connected", time.strftime("%H:%M:%S"), flush=True)
        try: self.RequestHandlerClass(c, address, self)
        except OSError as e: print("dropped:", e, flush=True)
        finally:
            try: c.close()
            except OSError: pass
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); tls.load_cert_chain(sys.argv[1], sys.argv[2]); Secure(("127.0.0.1", 8787), Server).serve_forever()
