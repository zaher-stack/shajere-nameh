#!/usr/bin/env python3
"""Network probe for the three app hosts (baseline/after-change measurements).

For every candidate host this measures, separately:
  DNS resolve, TCP connect, TLS handshake, GET /health, GET /appmeta/version.json
and finally a real WebSocket upgrade handshake on /ws.

Usage:
  python3 scripts/net-probe.py [--timeout 8] [--json-out FILE] [--host H ...]

Exit code 0 when at least one host answers /health with 200, else 1.
Stdlib only. For the IP-literal host SNI is omitted first (like browsers);
on TLS failure it retries with SNI set to the IP.
"""
import argparse
import base64
import json
import socket
import ssl
import sys
import time

DEFAULT_HOSTS = [
    "shajare.payeshschool.ir",
    "bagzadeh.payeshschool.ir",
    "85.133.145.228",
]


def is_ip_literal(host):
    try:
        socket.inet_aton(host)
        return True
    except OSError:
        return False


class _Buffered:
    """Tiny buffered reader over a TLS socket with an overall deadline."""

    def __init__(self, sock, deadline):
        self.sock = sock
        self.deadline = deadline
        self.buf = bytearray()

    def _fill(self):
        if time.monotonic() > self.deadline:
            raise TimeoutError("read deadline exceeded")
        self.sock.settimeout(max(0.1, self.deadline - time.monotonic()))
        chunk = self.sock.recv(65536)
        if not chunk:
            raise EOFError("connection closed")
        self.buf += chunk

    def read_until(self, marker):
        while marker not in self.buf:
            self._fill()
        idx = self.buf.index(marker)
        out = bytes(self.buf[: idx + len(marker)])
        del self.buf[: idx + len(marker)]
        return out

    def read_exact(self, n):
        while len(self.buf) < n:
            self._fill()
        out = bytes(self.buf[:n])
        del self.buf[:n]
        return out

    def read_line(self):
        return self.read_until(b"\r\n")[:-2]


def read_http_response(sock, deadline):
    """Read one HTTP/1.1 response; return (status, headers dict, body bytes)."""
    r = _Buffered(sock, deadline)
    head = r.read_until(b"\r\n\r\n")[:-4].decode("iso-8859-1", "replace")
    lines = head.split("\r\n")
    parts = lines[0].split()
    status = int(parts[1]) if len(parts) > 1 else 0
    headers = {}
    for line in lines[1:]:
        if ":" in line:
            k, v = line.split(":", 1)
            headers[k.strip().lower()] = v.strip()
    if headers.get("transfer-encoding", "").lower() == "chunked":
        body = bytearray()
        while True:
            size = int(r.read_line().split(b";")[0].strip(), 16)
            if size == 0:
                # consume trailers up to blank line (best effort)
                try:
                    while r.read_line() != b"":
                        pass
                except Exception:
                    pass
                break
            body += r.read_exact(size)
            r.read_exact(2)  # CRLF after chunk
        return status, headers, bytes(body)
    if "content-length" in headers:
        return status, headers, r.read_exact(int(headers["content-length"]))
    # no length: read whatever arrives until close/deadline
    body = bytearray(r.buf)
    r.buf.clear()
    try:
        while time.monotonic() <= deadline:
            body += r.read_exact(1)
    except (EOFError, TimeoutError):
        pass
    return status, headers, bytes(body)


def tls_connect(host, port, timeout, sni_host):
    raw = socket.create_connection((host, port), timeout=timeout)
    ctx = ssl.create_default_context()
    kwargs = {}
    if sni_host is not None:
        kwargs["server_hostname"] = sni_host
    return ctx.wrap_socket(raw, **kwargs)


def probe_host(host, port, timeout):
    result = {"host": host, "ok": False}
    t0 = time.monotonic()
    try:
        infos = socket.getaddrinfo(host, port, proto=socket.IPPROTO_TCP)
        result["dns_ms"] = round((time.monotonic() - t0) * 1000)
        result["resolved"] = sorted({inf[4][0] for inf in infos})
    except Exception as e:  # noqa: BLE001
        result["dns_error"] = f"{type(e).__name__}: {e}"
        return result

    ip_literal = is_ip_literal(host)
    tls = None
    last_err = None
    for sni in ((None, host) if ip_literal else (host,)):
        t_conn = time.monotonic()
        try:
            sock = tls_connect(host, port, timeout, sni)
            tls_ms = (time.monotonic() - t_conn) * 1000
            # split connect vs tls roughly: connect measured inside create_connection
            result["connect_tls_ms"] = round(tls_ms)
            result["sni"] = sni or "(none)"
            tls = sock
            break
        except Exception as e:  # noqa: BLE001
            last_err = e
    if tls is None:
        result["tls_error"] = f"{type(last_err).__name__}: {last_err}"
        return result

    def fetch_once(path):
        start = time.monotonic()
        req = (
            f"GET {path} HTTP/1.1\r\nHost: {host}\r\n"
            "User-Agent: net-probe\r\nAccept-Encoding: identity\r\n"
            "Connection: close\r\n\r\n"
        )
        tls.sendall(req.encode())
        status, headers, body = read_http_response(tls, time.monotonic() + timeout)
        return status, headers, body, round((time.monotonic() - start) * 1000)

    try:
        status, _, body, ms = fetch_once("/health")
        result["health_status"] = status
        result["health_ms"] = ms
        result["health_ok"] = status == 200
        try:
            result["health_body_ok"] = json.loads(body).get("ok") is True
        except Exception:  # noqa: BLE001
            result["health_body_ok"] = False
    except Exception as e:  # noqa: BLE001
        result["health_error"] = f"{type(e).__name__}: {e}"
        tls.close()
        return result

    # /appmeta/version.json on a fresh connection (cold, like the real updater)
    try:
        tls2 = tls_connect(host, port, timeout, host if ip_literal else host)
        old = tls
        tls = tls2
        old.close()
        status, _, body, ms = fetch_once("/appmeta/version.json")
        result["version_status"] = status
        result["version_ms"] = ms
        try:
            j = json.loads(body)
            result["apkVersion"] = j.get("apkVersion")
            result["dataVersion"] = j.get("dataVersion")
        except Exception:  # noqa: BLE001
            result["version_parse_error"] = "not json"
    except Exception as e:  # noqa: BLE001
        result["version_error"] = f"{type(e).__name__}: {e}"

    # WebSocket upgrade handshake on a fresh connection
    try:
        tls.close()
    except Exception:  # noqa: BLE001
        pass
    try:
        tls = tls_connect(host, port, timeout, host)
        start = time.monotonic()
        key = base64.b64encode(b"0123456789abcdef").decode()
        req = (
            "GET /ws?uid=PROBE HTTP/1.1\r\n"
            f"Host: {host}\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n"
            "Sec-WebSocket-Version: 13\r\n"
            f"Sec-WebSocket-Key: {key}\r\n\r\n"
        )
        tls.sendall(req.encode())
        tls.settimeout(timeout)
        buf = b""
        while b"\r\n\r\n" not in buf and len(buf) < 65536:
            chunk = tls.recv(4096)
            if not chunk:
                break
            buf += chunk
        first = buf.decode("iso-8859-1", "replace").split("\r\n", 1)[0]
        result["ws_handshake"] = first
        result["ws_ms"] = round((time.monotonic() - start) * 1000)
    except Exception as e:  # noqa: BLE001
        result["ws_error"] = f"{type(e).__name__}: {e}"
    finally:
        try:
            tls.close()
        except Exception:  # noqa: BLE001
            pass

    result["ok"] = bool(result.get("health_ok"))
    result["total_ms"] = round((time.monotonic() - t0) * 1000)
    return result


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--host", action="append", dest="hosts", help="host (repeatable)")
    ap.add_argument("--port", type=int, default=443)
    ap.add_argument("--timeout", type=float, default=8.0)
    ap.add_argument("--json-out", help="also write results JSON to this path")
    args = ap.parse_args()

    hosts = args.hosts or DEFAULT_HOSTS
    results = [probe_host(h, args.port, args.timeout) for h in hosts]

    for r in results:
        bits = [f"host={r['host']}"]
        if "resolved" in r:
            bits.append(f"dns={r['resolved']} ({r.get('dns_ms')}ms)")
        if "dns_error" in r:
            bits.append(f"DNS_ERROR={r['dns_error']}")
        if "connect_tls_ms" in r:
            bits.append(f"conn+tls={r['connect_tls_ms']}ms sni={r.get('sni')}")
        if "tls_error" in r:
            bits.append(f"TLS_ERROR={r['tls_error']}")
        if "health_status" in r:
            bits.append(f"/health={r['health_status']} ({r.get('health_ms')}ms ok={r.get('health_body_ok')})")
        if "health_error" in r:
            bits.append(f"HEALTH_ERROR={r['health_error']}")
        if "version_status" in r:
            bits.append(f"version={r['version_status']} ({r.get('version_ms')}ms apk={r.get('apkVersion')} data={r.get('dataVersion')})")
        if "ws_handshake" in r:
            bits.append(f"ws={r['ws_handshake']!r} ({r.get('ws_ms')}ms)")
        if "ws_error" in r:
            bits.append(f"WS_ERROR={r['ws_error']}")
        print(" | ".join(bits))

    ok_count = sum(1 for r in results if r.get("ok"))
    print(f"healthy_hosts={ok_count}/{len(results)}")
    if args.json_out:
        with open(args.json_out, "w", encoding="utf-8") as f:
            json.dump(results, f, indent=2, ensure_ascii=False)
    return 0 if ok_count else 1


if __name__ == "__main__":
    sys.exit(main())
