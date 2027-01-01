#!/usr/bin/env python3
"""Frozen connection-config guard (see chat-server/CONNECTION-FREEZE.md).

Fails (exit 1) if any frozen connection invariant drifts. Stdlib only.
Run from repo root:  python3 scripts/check-connection-config.py
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FAILURES = []


def check(name, ok, detail=""):
    status = "PASS" if ok else "FAIL"
    print(f"[{status}] {name}" + (f" — {detail}" if detail and not ok else ""))
    if not ok:
        FAILURES.append(name)


def read(rel):
    p = ROOT / rel
    return p.read_text(encoding="utf-8") if p.exists() else ""


# ---------- Caddyfile ----------
cf = read("chat-server/Caddyfile")
check("Caddyfile exists", bool(cf))
first_line = cf.splitlines()[0] if cf else ""
for host in ("shajare.payeshschool.ir", "bagzadeh.payeshschool.ir", "85.133.145.228"):
    check(f"Caddyfile site address contains {host}", host in first_line, first_line[:120])
check("Caddyfile uses public ACME issuer", "issuer acme" in cf)
check("Caddyfile uses LE prod directory",
      "dir https://acme-v02.api.letsencrypt.org/directory" in cf)
check("Caddyfile LE profile is exactly 'shortlived'",
      re.search(r"profile\s+shortlived\b", cf) is not None)
check("Caddyfile must NOT contain 'profile short-lived'",
      "profile short-lived" not in cf)
check("Caddyfile must NOT use internal issuer",
      "issuer internal" not in cf and "tls internal" not in cf)
n_loop = cf.count("reverse_proxy 127.0.0.1:8080")
check("Caddyfile loopback upstreams count == 5", n_loop == 5, f"found {n_loop}")
check("Caddyfile must NOT proxy to chat:8080", "reverse_proxy chat:8080" not in cf)
check("static assets send CORS headers (SW cross-origin chunks)",
      "Access-Control-Allow-Origin" in cf and "Access-Control-Expose-Headers" in cf)
check("static asset OPTIONS preflight answered 204", "method OPTIONS" in cf and "respond" in cf and "204" in cf)

# ---------- docker-compose.yml ----------
dc = read("chat-server/docker-compose.yml")
check("compose exists", bool(dc))
check("Caddy pinned to tested image caddy:2.11.9-alpine",
      "image: caddy:2.11.9-alpine" in dc)
check("Caddy uses network_mode: host", "network_mode: host" in dc)
check("Caddy must NOT publish 80/443 ports (host mode)",
      '"80:80"' not in dc and '"443:443"' not in dc)
check("chat published on loopback only",
      '"127.0.0.1:8080:8080"' in dc)

# ---------- chat_transport.dart ----------
ct = read("flutter-app/lib/chat_transport.dart")
m = re.search(r"candidateHosts\s*=\s*\[(.*?)\];", ct, re.S)
hosts = re.findall(r"'([^']+)'", m.group(1)) if m else []
check("candidateHosts order = IP, domain, mirror (direct-IP first)",
      hosts == ["85.133.145.228",
                "shajare.payeshschool.ir",
                "bagzadeh.payeshschool.ir"], f"found {hosts}")
check("probe uses /health", "https://$host/health" in ct)
check("chosen host pref key api_host_chosen_v1", "api_host_chosen_v1" in ct)
nr = read("flutter-app/lib/net_resilience.dart")
check("host probe races (first success wins, rest abandoned)",
      "raceProbeWinner(ordered, _probeHostMs)" in ct
      and "Future.wait(ordered" not in ct
      and "raceProbeWinner" in nr and "pickProbeWinner" in nr)
check("probe timeout 4s", ".timeout(const Duration(seconds: 4))" in ct)
check("probe TTL success 300s / failure 5s",
      "Duration(seconds: 300)" in ct and "Duration(seconds: 5)" in ct)
check("ws reconnect exponential backoff with jitter", "reconnectBackoff" in ct)

# ---------- updater.dart ----------
up = read("flutter-app/lib/updater.dart")
check("updater checks version via IP too",
      "https://85.133.145.228/appmeta/version.json" in up and "kIpVersionUrl" in up)

# ---------- family_echo.dart (parallel chunk download) ----------
fe = read("flutter-app/lib/family_echo.dart")
check("chunk size constant 32768", "_chunkLen = 32768" in fe)
check("parallel window (Future.wait)", "Future.wait" in fe)
check("parallel window size 4", "chunksLeft < 4" in fe)

# ---------- session cookie layer (iPhone login persistence) ----------
srv = read("chat-server/server.js")
check("server sets session cookie bzb_session", "bzb_session" in srv)
check("server reads token from cookie fallback", "sessionTokenFromCookie" in srv)
check("server clears cookie on logout", "clearSessionCookie" in srv)
sess_dart = read("flutter-app/lib/session.dart")
check("client restores session from cookie", "parseSessionCookie" in sess_dart)
check("server issues short-lived single-use ws tickets",
      "/api/ws-ticket" in srv and "consumeWsTicket" in srv and "wsTickets" in srv)
check("client prefers ws ticket over session token in ws url",
      "_fetchWsTicket" in ct and "ws-ticket" in ct)
check("client refreshes persisted token before ws connect",
      "refreshTokenFromPrefs" in ct and "refreshTokenFromPrefs" in sess_dart)
check("boot self-heals a missing server session token",
      "session_refresh" in read("flutter-app/lib/main.dart"))
check("server counts legacy no-credential accepts in health",
      "noteLegacyAuth" in srv and "legacy_auth_accepts" in srv)
check("client requests persistent storage",
      "requestPersistentStorage" in sess_dart)
sw = read("flutter-app/web/sw.js")
check("SW asset fetch has stall timeout+retry", "fetchAssetSmart" in sw)
check("SW asset fetch uses chunked Range download",
      "fetchChunked" in sw and "content-range" in sw)
check("SW decodes encoded chunked responses", "DecompressionStream" in sw)
check("SW install does not precache duplicates", "fetchForPrecache" not in sw)
check("web boot waits for SW control",
      "serviceWorker.controller" in read("flutter-app/web/index.html"))
check("server blocks deceased persons from login paths",
      "personDeceasedServer" in srv and "person_deceased" in srv)
check("invite issue+auth session gated by deceased check",
      "loginBlockedReasonServer(personId)" in srv
      and "loginBlockedReasonServer(uid)" in srv)
check("client refuses deceased profile entry",
      "deceased" in read("flutter-app/lib/screens/identity_screen.dart"))

# ---------- deploy without downtime (invariant 11) ----------
check("compose gives chat stop_grace_period", "stop_grace_period" in dc)
check("compose mounts pwa volume at /srv/pwa", "pwa:/srv/pwa" in dc)
check("server has graceful SIGTERM shutdown", "process.on('SIGTERM'" in srv)
dsy = read(".github/workflows/deploy-server.yml")
check("deploy-server never force-recreates caddy", "--force-recreate caddy" not in dsy)
check("deploy-server never restarts chat separately", "docker compose restart chat" not in dsy)
check("deploy-server passes changed-area flags into remote shell",
      "SERVER_CHANGED='" in dsy and "COMPOSE_CHANGED='" in dsy)
check("deploy copies Caddyfile in place (bind-mount inode preserved)",
      "cat /tmp/Caddyfile.new > Caddyfile" in dsy and "mv /tmp/Caddyfile.new" not in dsy)
dw = read(".github/workflows/deploy-web.yml")
check("Caddy serves the atomically-activated release (root current)",
      "root * /srv/pwa/current" in cf)
check("web deploy activates versioned release atomically + smoke rollback",
      "mv -Tf" in dw and "SHA256SUMS" in dw and "WEB_DEPLOY_ATOMIC_OK" in dw
      and "activation smoke failed; rolling back" in dw)
check("SW fails over chunks across known hosts like Android",
      "bagzadeh.payeshschool.ir" in sw and "85.133.145.228" in sw and "stickyOrigin" in sw)
check("SW races alternate hosts when preferred host stalls", "firstSuccess" in sw)
_idx = read("flutter-app/web/index.html")
check("web boot watchdog falls back to alternate bootstrap hosts",
      "bagzadeh.payeshschool.ir" in _idx and "nextBootstrap" in _idx)
check("SW uses one shared per-asset time budget (chunked+streamed)",
      "hardCap" in sw and "budgetLeft" in sw and "asset budget exhausted" in sw)
check("boot assets get the tighter budget tier (90s/600s) vs runtime (150s/900s)",
      "_boot" in sw and "600000" in sw and "900000" in sw)
check("SW reports real byte progress to the splash", "bgb-progress" in sw and "notifyProgress" in sw)
check("boot watchdog keys on real render, not _flutter presence",
      "bootstrapExecuted" in _idx and "function rendered()" in _idx)
_pub = read("flutter-app/pubspec.yaml")
_pm = re.search(r"^version:\s*(\d+\.\d+\.\d+)\+(\d+)", _pub, re.M)
_pub_tok = f"{_pm.group(1)}-{_pm.group(2)}" if _pm else ""
_pub_short = _pm.group(1) if _pm else ""
check("SW v2 uses the deploy asset manifest with sha256",
      "asset-manifest.json" in sw and "sha256Hex" in sw and "migrateAssets" in sw)
check("SW v2 caches are version-namespaced and legacy caches purged",
      "bgb-v-" in sw and "bgb-meta" in sw and "bgb-sw-updated" in sw)
check("SW v2 never intercepts API/control paths",
      "isPassthroughPath" in sw and "/appmeta/" in sw and "/version.json" in sw)
check("web registers versioned SW and requests persistent storage",
      "updateViaCache" in _idx and "serviceWorker.register('/sw.js'" in _idx and "storage.persist" in _idx)
check("deploy stamps SW version and generates asset manifest",
      "__BGB_SW_VERSION__" in dw and "asset-manifest.json" in dw)
check("web version placeholders match pubspec (repo == live)",
      bool(_pm) and _pub_tok in _idx and ("v" + _pub_short + "<") in _idx)
check("app listens to connectivity changes and kicks recovery",
      "onConnectivityChanged" in read("flutter-app/lib/chat_transport.dart")
      and "decideConnRecovery" in read("flutter-app/lib/net_resilience.dart")
      and "connectivity_plus" in read("flutter-app/lib/main.dart")
      and "connectivity_plus" in read("flutter-app/pubspec.yaml"))
check("server sends CORS preflight cache max-age", "Access-Control-Max-Age" in srv)
nr = read("flutter-app/lib/net_resilience.dart")
check("ws reconnect backoff capped at 20s", "min(20," in nr)
nd = read("flutter-app/lib/notif.dart")
check("read-state sync floors (force 60s / normal 120s)",
      "force ? 60 * 1000 : 120 * 1000" in nd)
check("ws backoff resets only after stable connection",
      "_connectedAtMs" in ct and "_retryAttempt = 0" in ct)
check("ws connect is mutex-guarded with socket close on timeout",
      "_connecting" in ct and "ws.sink.close()" in ct)
_fr = sw.split("async function fetchRangeOnce", 1)
_fr_body = _fr[1].split("async function fetchChunked", 1)[0] if len(_fr) > 1 else ""
check("SW range fetches ask for identity encoding (in fetchRangeOnce)",
      "'Accept-Encoding': 'identity'" in _fr_body)
check("SW chunked download early-exits when format undecodable", "canDecodeFormat" in sw)

print()
if FAILURES:
    print(f"CONNECTION GUARD FAILED: {len(FAILURES)} invariant(s) broken:")
    for f in FAILURES:
        print(f"  - {f}")
    print("See chat-server/CONNECTION-FREEZE.md — revert the change or update")
    print("the freeze doc + this guard in the same commit after full testing.")
    sys.exit(1)
print("CONNECTION GUARD PASSED: all frozen invariants intact.")
