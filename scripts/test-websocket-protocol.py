#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""WebSocket / HTTP protocol-robustness probe for websdr.bin (mongoose 7.24).

Complements scripts/test-websocket-frames.py (server->client frame integrity)
by driving the paths fixed by upstream 7.18 and 7.24 on the *client->server*
side: WebSocket continuation sequencing, control frames interleaved between
fragments, client masking / length validation, and HTTP header-table bounds.

Every case uses a fresh TCP connection and afterwards checks that the server
still answers GET /status with 200, so a crash/regression fails the run.

Usage: test-websocket-protocol.py [host [port]]
Exit code 0 = every case behaved and the server stayed up, 1 = failure.
"""
import base64
import os
import socket
import struct
import sys
import time

HOST = sys.argv[1] if len(sys.argv) > 1 else "web888.local"
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8073
TIMEOUT = 8

failures = []


def log(msg):
    print(msg, flush=True)


def fail(name, why):
    failures.append((name, why))
    log("FAIL %-32s %s" % (name, why))


def ok(name, detail=""):
    log("ok   %-32s %s" % (name, detail))


def connect():
    s = socket.create_connection((HOST, PORT), timeout=TIMEOUT)
    s.settimeout(TIMEOUT)
    return s


def http_get(path="/status", extra_headers=b""):
    s = connect()
    try:
        s.sendall(b"GET %s HTTP/1.1\r\nHost: %s:%d\r\n%s\r\n" %
                  (path.encode(), HOST.encode(), PORT, extra_headers))
        data = b""
        while b"\r\n\r\n" not in data:
            chunk = s.recv(4096)
            if not chunk:
                break
            data += chunk
        return data
    finally:
        s.close()


def server_alive(wait=6):
    deadline = time.time() + wait
    while time.time() < deadline:
        try:
            head = http_get()
            if head.startswith(b"HTTP/1.") and b" 200 " in head.split(b"\r\n")[0]:
                return True
        except OSError:
            pass
        time.sleep(0.5)
    return False


def ws_handshake(path):
    s = connect()
    key = base64.b64encode(os.urandom(16)).decode()
    s.sendall(("GET %s HTTP/1.1\r\nHost: %s:%d\r\nUpgrade: websocket\r\n"
               "Connection: Upgrade\r\nSec-WebSocket-Key: %s\r\n"
               "Sec-WebSocket-Version: 13\r\nOrigin: http://%s:%d\r\n\r\n"
               % (path, HOST, PORT, key, HOST, PORT)).encode())
    resp = b""
    while b"\r\n\r\n" not in resp:
        chunk = s.recv(4096)
        if not chunk:
            raise IOError("handshake closed: %r" % resp[:80])
        resp += chunk
    head, rest = resp.split(b"\r\n\r\n", 1)
    if b" 101 " not in head.split(b"\r\n", 1)[0]:
        raise IOError("no 101: %r" % head[:80])
    return s, rest


def ws_frame(opcode, payload=b"", fin=True, mask=True):
    b0 = (0x80 if fin else 0) | opcode
    n = len(payload)
    if n < 126:
        hdr = bytearray([b0, (0x80 if mask else 0) | n])
    elif n < 65536:
        hdr = bytearray([b0, (0x80 if mask else 0) | 126]) + struct.pack(">H", n)
    else:
        hdr = bytearray([b0, (0x80 if mask else 0) | 127]) + struct.pack(">Q", n)
    if mask:
        key = os.urandom(4)
        hdr += key
        payload = bytes(c ^ key[i % 4] for i, c in enumerate(payload))
    return bytes(hdr) + payload


def ws_auth(s, rest=b""):
    s.sendall(ws_frame(0x1, b"SET auth t=admin p="))
    # Drain whatever the server sends for a moment; we only need it alive.
    s.settimeout(2)
    buf = rest
    deadline = time.time() + 2
    while time.time() < deadline:
        try:
            chunk = s.recv(65536)
            if not chunk:
                break
            buf += chunk
        except socket.timeout:
            break
    s.settimeout(TIMEOUT)
    return buf


def expect_closed_or_reply(name, s, send_after=None):
    """Server must either close the connection cleanly or keep talking."""
    try:
        if send_after:
            s.sendall(send_after)
        s.settimeout(3)
        while True:
            chunk = s.recv(65536)
            if not chunk:
                ok(name, "peer closed cleanly")
                return True
    except socket.timeout:
        ok(name, "connection stayed open (no protocol error)")
        return True
    except OSError as e:
        ok(name, "peer closed (%s)" % e)
        return True


def ws_case(name, frames, expect_reply=False):
    """Send raw frames on an admin websocket and require the server to survive."""
    s = None
    try:
        s, rest = ws_handshake("/kiwi/%d/admin" % (time.time() * 1000))
        ws_auth(s, rest)
        s.sendall(b"".join(frames))
        if expect_reply:
            s.settimeout(4)
            got = False
            try:
                while True:
                    if not s.recv(65536):
                        break
                    got = True
            except socket.timeout:
                pass
            if not got:
                fail(name, "expected a reply/pong, got silence")
                return
        expect_closed_or_reply(name, s)
    except Exception as e:  # noqa: BLE001 - report protocol failures, don't abort
        fail(name, "exception %s" % e)
    finally:
        if s is not None:
            try:
                s.close()
            except OSError:
                pass
    if not server_alive():
        fail(name, "server no longer answers /status")
    else:
        ok(name + " [alive]")


def test_ws():
    # 1. Normal fragmented text command (FIN=0, opcode=1; FIN=1, opcode=0).
    ws_case("ws fragmented command",
            [ws_frame(0x1, b"SET ", fin=False),
             ws_frame(0x0, b"xfer_stats", fin=True)])

    # 2. Continuation frame with no message in progress (7.24 sequencing fix).
    ws_case("ws orphan continuation", [ws_frame(0x0, b"junk", fin=True)])

    # 3. New data frame while a fragmented message is in progress.
    ws_case("ws data frame mid-fragment",
            [ws_frame(0x1, b"SET ", fin=False),
             ws_frame(0x1, b"xfer_stats", fin=True)])

    # 4. Ping interleaved between fragments (control frames are allowed).
    ws_case("ws ping between fragments",
            [ws_frame(0x1, b"SET ", fin=False),
             ws_frame(0x9, b"probe"),
             ws_frame(0x0, b"xfer_stats", fin=True)], expect_reply=True)

    # 5. Client frames must be masked (7.24 masking validation).
    ws_case("ws unmasked client frame",
            [ws_frame(0x1, b"SET xfer_stats", mask=False)])

    # 6. 64-bit length field with fewer than 8 length bytes, then close.
    s = None
    try:
        s, rest = ws_handshake("/kiwi/%d/admin" % (time.time() * 1000))
        ws_auth(s, rest)
        s.sendall(bytes([0x82, 0x80 | 127, 0, 0, 0, 0]))
        expect_closed_or_reply("ws truncated 64-bit length", s)
    except Exception as e:  # noqa: BLE001
        fail("ws truncated 64-bit length", "exception %s" % e)
    finally:
        if s is not None:
            s.close()
    if not server_alive():
        fail("ws truncated 64-bit length", "server no longer answers /status")

    # 7. RSV bits set (no extension negotiated).
    ws_case("ws RSV bits set", [bytes([0xC1, 0x80]) + os.urandom(4)])

    # 8. Invalid UTF-8 in a text message (must not take the server down).
    ws_case("ws invalid utf-8 text", [ws_frame(0x1, b"\xff\xfe\x80")])


def test_http():
    # 1. Many small headers (MG_MAX_HTTP_HEADERS is 30): mongoose rejects the
    #    request; a clean close without a response line is the expected result.
    many = b"".join(b"X-Pad-%d: %d\r\n" % (i, i) for i in range(300))
    try:
        head = http_get(extra_headers=many)
        if b"HTTP/1." in head:
            ok("http 300 headers", head.split(b"\r\n", 1)[0].decode("latin-1", "replace"))
        else:
            ok("http 300 headers", "closed without reply (header table limit)")
    except OSError as e:
        ok("http 300 headers", "closed (%s)" % e)

    # 2. One oversized header value (64 KiB) — must be rejected, not crash.
    try:
        head = http_get(extra_headers=b"X-Big: " + b"A" * 65536 + b"\r\n")
        ok("http 64 KiB header", head.split(b"\r\n", 1)[0].decode("latin-1", "replace"))
    except OSError as e:
        ok("http 64 KiB header", "closed (%s)" % e)

    # 3. Duplicate, conflicting Content-Length headers.
    try:
        s = connect()
        s.sendall(b"POST /status HTTP/1.1\r\nHost: x\r\nContent-Length: 3\r\n"
                  b"Content-Length: 5\r\n\r\nabcde")
        data = s.recv(4096)
        s.close()
        if data:
            ok("http duplicate Content-Length",
               data.split(b"\r\n", 1)[0].decode("latin-1", "replace"))
        else:
            ok("http duplicate Content-Length", "closed")
    except OSError as e:
        ok("http duplicate Content-Length", "closed (%s)" % e)

    # 4. Chunked request body.
    try:
        s = connect()
        s.sendall(b"POST /status HTTP/1.1\r\nHost: x\r\n"
                  b"Transfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n0\r\n\r\n")
        data = s.recv(4096)
        s.close()
        ok("http chunked body", data.split(b"\r\n", 1)[0].decode("latin-1", "replace")
           if data else "closed")
    except OSError as e:
        ok("http chunked body", "closed (%s)" % e)

    # 5. Multipart upload without auth (admin path).
    try:
        s = connect()
        s.sendall(b"POST /admin/upload HTTP/1.1\r\nHost: x\r\n"
                  b"Content-Type: multipart/form-data; boundary=--x\r\n"
                  b"Content-Length: 42\r\n\r\n------x\r\nContent-Disposition: form-data"
                  b"\r\n\r\nZ\r\n------x--\r\n")
        data = s.recv(4096)
        s.close()
        ok("http unauth multipart", data.split(b"\r\n", 1)[0].decode("latin-1", "replace")
           if data else "closed")
    except OSError as e:
        ok("http unauth multipart", "closed (%s)" % e)

    # 6. Header section never terminated, then close (slowloris-ish).
    try:
        s = connect()
        s.sendall(b"GET /status HTTP/1.1\r\nHost: x\r\nX-Slow: ")
        s.close()
        ok("http unterminated headers", "closed locally")
    except OSError as e:
        fail("http unterminated headers", str(e))

    if not server_alive():
        fail("http suite", "server no longer answers /status")
    else:
        ok("http suite [alive]")


def main():
    if not server_alive():
        log("FATAL: %s:%d is not answering GET /status" % (HOST, PORT))
        return 1
    test_ws()
    test_http()
    if failures:
        log("\n%d case(s) failed" % len(failures))
        for name, why in failures:
            log("  - %s: %s" % (name, why))
        return 1
    log("\nall protocol-robustness cases passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
