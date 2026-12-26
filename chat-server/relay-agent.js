// relay-agent: keeps one long-lived WSS to the Cloudflare Worker relay
// (cf.payeshschool.ir/_agent) and forwards HTTP jobs + WebSocket streams to the
// local chat server (http://chat:8080). Runs as the `relay` docker service.
//
// Why: direct Cloudflare Tunnel connections from this VPS to the argotunnel
// edge range (198.41.192.0/18) are killed by the upstream after ~60s. The WSS
// to the normal Cloudflare anycast edge (104.16.x) survives indefinitely.

'use strict';

const http = require('http');
const WebSocket = require('ws');

const RELAY_URL = process.env.RELAY_URL || 'wss://cf.payeshschool.ir/_agent';
const TOKEN = process.env.RELAY_TOKEN || '';
const ORIGIN = process.env.RELAY_ORIGIN || 'http://chat:8080';
const MAX_BODY = 16 * 1024 * 1024;

const originUrl = new URL(ORIGIN);
const originHost = originUrl.hostname;
const originPort = Number(originUrl.port || 8080);

let ws = null;
let backoffMs = 1000;
let reconnectTimer = null;
const streams = new Map(); // streamId -> WebSocket to origin /ws
let lastAppPong = Date.now();

function log(...args) {
  console.log(new Date().toISOString(), '[relay]', ...args);
}

function send(obj) {
  if (ws && ws.readyState === WebSocket.OPEN) {
    try { ws.send(JSON.stringify(obj)); } catch {}
  }
}

function closeAllStreams() {
  for (const [, s] of streams) {
    try { s.close(); } catch {}
  }
  streams.clear();
}

function scheduleReconnect() {
  if (reconnectTimer) return;
  const wait = backoffMs;
  backoffMs = Math.min(backoffMs * 2, 15000);
  reconnectTimer = setTimeout(() => {
    reconnectTimer = null;
    connect();
  }, wait);
}

function connect() {
  if (!TOKEN) {
    log('RELAY_TOKEN missing, retrying in 10s');
    setTimeout(connect, 10000);
    return;
  }
  log('connecting to', RELAY_URL);
  ws = new WebSocket(RELAY_URL, {
    headers: { Authorization: 'Bearer ' + TOKEN },
  });

  const appPingTimer = setInterval(() => {
    if (!ws || ws.readyState !== WebSocket.OPEN) return;
    if (Date.now() - lastAppPong > 45000) {
      log('app pong timeout, terminating');
      try { ws.terminate(); } catch {}
      return;
    }
    send({ type: 'ping' });
  }, 15000);

  ws.on('open', () => {
    backoffMs = 1000;
    lastAppPong = Date.now();
    log('connected');
    send({ type: 'hello' });
  });

  ws.on('message', (data) => {
    let msg;
    try { msg = JSON.parse(data.toString()); } catch { return; }
    handle(msg);
  });

  let gotPong = true;
  ws.on('pong', () => { gotPong = true; });
  const pingTimer = setInterval(() => {
    if (!ws || ws.readyState !== WebSocket.OPEN) return;
    if (!gotPong) {
      log('pong timeout, terminating');
      try { ws.terminate(); } catch {}
      return;
    }
    gotPong = false;
    try { ws.ping(); } catch {}
  }, 20000);

  ws.on('close', (code) => {
    clearInterval(pingTimer);
    clearInterval(appPingTimer);
    log('relay ws closed code=' + code);
    closeAllStreams();
    scheduleReconnect();
  });

  ws.on('error', (err) => {
    log('relay ws error', String(err && err.message || err));
    clearInterval(pingTimer);
    clearInterval(appPingTimer);
    try { ws.terminate(); } catch {}
  });
}

function handle(m) {
  log('msg', m.type, m.id || m.streamId || '');
  if (m.type === 'pong') { lastAppPong = Date.now(); return; }
  if (m.type === 'job') doJob(m);
  else if (m.type === 'wsopen') doWsOpen(m);
  else if (m.type === 'wsdata') {
    const s = streams.get(m.streamId);
    if (s && s.readyState === WebSocket.OPEN) {
      const buf = Buffer.from(m.data_b64 || '', 'base64');
      try { s.send(m.text ? buf.toString('utf8') : buf); } catch {}
    }
  } else if (m.type === 'wsclose') {
    const s = streams.get(m.streamId);
    if (s) {
      streams.delete(m.streamId);
      try { s.close(); } catch {}
    }
  }
}

function doJob(m) {
  const body = Buffer.from(m.body_b64 || '', 'base64');
  const headers = {};
  for (const [k, v] of Object.entries(m.headers || {})) {
    const lk = k.toLowerCase();
    if (lk === 'host' || lk === 'connection' || lk === 'content-length') continue;
    headers[lk] = v;
  }
  const req = http.request(
    { hostname: originHost, port: originPort, path: m.path, method: m.method, headers },
    (res) => {
      const chunks = [];
      let size = 0;
      res.on('data', (c) => {
        size += c.length;
        if (size <= MAX_BODY) chunks.push(c);
      });
      res.on('end', () => {
        log('job done', m.id, res.statusCode);
        send({
          type: 'result',
          id: m.id,
          status: res.statusCode,
          headers: res.headers,
          body_b64: Buffer.concat(chunks).toString('base64'),
        });
      });
    }
  );
  req.on('error', () => {
    send({
      type: 'result',
      id: m.id,
      status: 502,
      headers: { 'content-type': 'application/json' },
      body_b64: Buffer.from(JSON.stringify({ error: 'relay_origin_error' })).toString('base64'),
    });
  });
  req.setTimeout(20000, () => { try { req.destroy(); } catch {} });
  if (body.length) req.write(body);
  req.end();
}

function doWsOpen(m) {
  const path = m.path && m.path.startsWith('/ws') ? m.path : '/ws';
  const target = 'ws://' + originHost + ':' + originPort + path;
  const s = new WebSocket(target);
  streams.set(m.streamId, s);

  s.on('open', () => send({ type: 'wsready', streamId: m.streamId }));
  s.on('message', (data, isBinary) => {
    const buf = Buffer.isBuffer(data) ? data : Buffer.from(data);
    send({ type: 'wsdata', streamId: m.streamId, text: !isBinary, data_b64: buf.toString('base64') });
  });
  const done = () => {
    if (streams.get(m.streamId) === s) streams.delete(m.streamId);
    send({ type: 'wsclose', streamId: m.streamId });
  };
  s.on('close', done);
  s.on('error', done);
}

log('starting v3, origin=' + ORIGIN);
connect();
