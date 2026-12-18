#!/usr/bin/env python3
"""Pretend to be the phone: connect to the running Mac app, send a card, and check it answers with notifications.
Run: python3 mac/selftest.py  (needs AR Desk.app running; it reads ~/.config/deskcast/token)"""
import socket, struct, subprocess, base64, os, time
port = int(subprocess.run("lsof -nP -a -p $(pgrep -f MacOS/ARDesk | head -1) -iTCP -sTCP:LISTEN | awk 'NR==2{split($9,a,\":\"); print a[length(a)]}'",
                          shell=True, capture_output=True, text=True).stdout.strip())
token = open(os.path.expanduser("~/.config/deskcast/token")).read().strip()
s = socket.create_connection(("127.0.0.1", port), timeout=40)
s.sendall(token.encode())
s.sendall(b"panels Live chart|Mac screen|Calendar|Notifications\n")
s.sendall(b"card 9 2 " + base64.b64encode(b"\xff\xd8not-a-real-jpeg") + b"\n")   # bad image must be ignored, not crash
got = set(); t0 = time.time()
while time.time() - t0 < 35 and 0xF0 not in got:
    head = s.recv(5, socket.MSG_WAITALL); assert len(head) == 5, "Mac app closed the connection"
    sid, n = head[0], struct.unpack(">I", head[1:])[0]
    s.recv(n, socket.MSG_WAITALL) if n else b""; got.add(sid)
assert 0xF0 in got, f"no notifications packet (got {sorted(got)})"
assert subprocess.run(["pgrep", "-f", "MacOS/ARDesk"], capture_output=True).returncode == 0, "Mac app died"
print("ok: token accepted, card line handled, notifications arrived, packets", sorted(got))
