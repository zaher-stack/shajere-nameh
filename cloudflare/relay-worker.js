// shajare-relay: Cloudflare Worker + Durable Object relay for cf.payeshschool.ir
//
// Why: the Iran VPS cannot keep Cloudflare Tunnel (argotunnel edge 198.41.192.0/18)
// connections alive (upstream kills flows to that range after ~60s). This relay
// uses a single long-lived WSS from the VPS agent to the normal Cloudflare anycast
// edge (104.16.x), which is not filtered. The Worker fronts cf.payeshschool.ir and
// forwards HTTP + WebSocket traffic to the VPS chat server via the agent.
//
// Flow:
//   user -> cf.payeshschool.ir (Worker route) -> AgentHub Durable Object
//        -> agent WebSocket -> relay-agent.js on VPS -> http://chat:8080
//
// Deployed via Cloudflare API (see deploy notes in repo history / ops workflow).
// Bindings: HUB (Durable Object "AgentHub"), RELAY_TOKEN (secret_text).

const AGENT_PATH = '/_agent';
const MAX_BODY = 16 * 1024 * 1024;
const JOB_TIMEOUT_MS = 25000;

function isAllowedPath(p) {
  return p === '/health' || p === '/call' || p === '/ws' ||
    p.startsWith('/api/') || p.startsWith('/appmeta/');
}

function timingSafeEq(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

function b64encode(bytes) {
  let s = '';
  const CH = 0x8000;
  for (let i = 0; i < bytes.length; i += CH) {
    s += String.fromCharCode.apply(null, bytes.subarray(i, i + CH));
  }
  return btoa(s);
}

function b64decode(b64) {
  const bin = atob(b64 || '');
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const hub = env.HUB.get(env.HUB.idFromName('main'));

    if (url.pathname === AGENT_PATH || url.pathname.startsWith('/_agent/')) {
      const auth = request.headers.get('Authorization') || '';
      const token = auth.startsWith('Bearer ') ? auth.slice(7) : '';
      if (!timingSafeEq(token, env.RELAY_TOKEN || '')) {
        return new Response('unauthorized', { status: 401 });
      }
      if (url.pathname === AGENT_PATH &&
          (request.headers.get('Upgrade') || '').toLowerCase() !== 'websocket') {
        return new Response('websocket required', { status: 426 });
      }
      return hub.fetch(request);
    }

    if (!isAllowedPath(url.pathname)) {
      return new Response('not found', { status: 404 });
    }
    return hub.fetch(request);
  }
};

export class AgentHub {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
    this.pending = new Map(); // jobId -> { resolve }
    this.seq = 0;
  }

  async fetch(request) {
    const url = new URL(request.url);
    const upgrade = (request.headers.get('Upgrade') || '').toLowerCase() === 'websocket';

    if (url.pathname === '/_agent/debug') {
      const out = { now: Date.now(), pending: this.pending.size };
      try { out.agentSockets = this.agentSockets().length; out.agentList = this.agentSockets().map(a => a.ts); } catch (e) { out.agentErr = String(e); }
      try {
        await this.ctx.storage.put('probe', out.now);
        out.probeGet = await this.ctx.storage.get('probe');
      } catch (e) { out.storageErr = String(e); }
      out.sends = [];
      try {
        let i = 0;
        for (const { s } of this.agentSockets()) {
          try { s.send(JSON.stringify({ type: 'ping', i })); out.sends.push(i + ':OK'); }
          catch (e) { out.sends.push(i + ':ERR ' + String(e).slice(0, 160)); }
          i++;
        }
      } catch (e) { out.sendsErr = String(e); }
      try { out.lastMsg = await this.ctx.storage.get('lastMsg'); } catch {}
      try { out.lastSendError = await this.ctx.storage.get('lastSendError'); } catch {}
      try { out.lastJob = await this.ctx.storage.get('lastJob'); } catch {}
      return Response.json(out);
    }

    if (url.pathname === AGENT_PATH) {
      const pair = new WebSocketPair();
      const client = pair[0];
      const server = pair[1];
      this.ctx.acceptWebSocket(server, ['agent:' + Date.now()]);
      return new Response(null, { status: 101, webSocket: client });
    }

    if (upgrade) {
      if (url.pathname !== '/ws') return new Response('not found', { status: 404 });
      const pair = new WebSocketPair();
      const client = pair[0];
      const server = pair[1];
      const streamId = 's' + (++this.seq) + '-' + Date.now().toString(36);
      this.ctx.acceptWebSocket(server, ['user:' + streamId]);
      this.sendToAgent({ type: 'wsopen', streamId, path: url.pathname + url.search });
      return new Response(null, { status: 101, webSocket: client });
    }

    // Plain HTTP job forwarded to the VPS agent.
    if (!this.hasAgent()) {
      return Response.json({ error: 'relay_agent_down' }, { status: 502 });
    }
    const bodyBuf = request.body ? new Uint8Array(await request.arrayBuffer()) : new Uint8Array(0);
    if (bodyBuf.length > MAX_BODY) {
      return new Response('payload too large', { status: 413 });
    }
    const headers = {};
    for (const [k, v] of request.headers.entries()) {
      const lk = k.toLowerCase();
      if (lk === 'host' || lk === 'connection' || lk === 'content-length') continue;
      headers[lk] = v;
    }
    const id = 'j' + Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 10);
    const result = new Promise((resolve) => {
      this.pending.set(id, { resolve });
      setTimeout(() => {
        if (this.pending.delete(id)) {
          resolve({ status: 504, headers: {}, body_b64: '' });
        }
      }, JOB_TIMEOUT_MS);
    });
    this.sendToAgent({
      type: 'job',
      id,
      method: request.method,
      path: url.pathname + url.search,
      headers,
      body_b64: b64encode(bodyBuf),
    });
    const res = await result;

    const respHeaders = new Headers();
    for (const [k, v] of Object.entries(res.headers || {})) {
      const lk = k.toLowerCase();
      if (lk === 'connection' || lk === 'content-length' || lk === 'transfer-encoding') continue;
      if (Array.isArray(v)) {
        for (const item of v) respHeaders.append(k, String(item));
      } else if (v !== undefined && v !== null) {
        respHeaders.set(k, String(v));
      }
    }
    return new Response(b64decode(res.body_b64 || ''), {
      status: res.status || 502,
      headers: respHeaders,
    });
  }

  agentSockets() {
    const out = [];
    try {
      for (const s of this.ctx.getWebSockets()) {
        const tags = s.getTags ? s.getTags() : [];
        const t = tags[0] || '';
        if (t === 'agent' || t.startsWith('agent:')) {
          out.push({ s, ts: Number(t.slice(6)) || 0 });
        }
      }
    } catch {}
    return out.sort((a, b) => b.ts - a.ts);
  }

  hasAgent() {
    return this.agentSockets().length > 0;
  }

  async diagPut(key, val) {
    try { await this.ctx.storage.put(key, val); } catch {}
  }

  sendToAgent(obj) {
    try {
      const socks = this.agentSockets();
      if (!socks.length) {
        this.diagPut('lastSendError', 'no agent sockets at ' + new Date().toISOString());
        return;
      }
      socks[0].s.send(JSON.stringify(obj));
      if (obj.type === 'job') {
        this.diagPut('lastJob', {
          id: obj.id,
          path: obj.path,
          at: new Date().toISOString(),
          sockets: socks.length,
          newestTs: socks[0].ts,
        });
      }
    } catch (e) {
      this.diagPut('lastSendError', String(e && e.stack || e) + ' at ' + new Date().toISOString());
    }
  }

  sendToUser(streamId, text, bytes) {
    try {
      const socks = this.ctx.getWebSockets('user:' + streamId);
      if (!socks.length) return;
      if (text) socks[0].send(new TextDecoder().decode(bytes));
      else socks[0].send(bytes);
    } catch {}
  }

  async webSocketMessage(ws, message) {
    const tags = ws.getTags ? ws.getTags() : [];
    const tag = tags[0] || '';
    await this.diagPut('lastMsg', {
      tag,
      type: typeof message,
      preview: String(message).slice(0, 80),
      at: new Date().toISOString(),
    });

    if (tag === 'agent' || tag.startsWith('agent:')) {
      let obj;
      try { obj = JSON.parse(message); } catch { return; }
      if (obj.type === 'hello') {
        // Keep only the newest agent connection.
        const myTs = Number(tag.slice(6)) || 0;
        try {
          for (const { s, ts } of this.agentSockets()) {
            if (s !== ws && ts < myTs) { try { s.close(1001); } catch {} }
          }
        } catch {}
      } else if (obj.type === 'result') {
        const p = this.pending.get(obj.id);
        if (p) { this.pending.delete(obj.id); p.resolve(obj); }
      } else if (obj.type === 'wsdata') {
        this.sendToUser(obj.streamId, !!obj.text, b64decode(obj.data_b64 || ''));
      } else if (obj.type === 'wsclose') {
        try {
          const socks = this.ctx.getWebSockets('user:' + obj.streamId);
          if (socks.length) socks[0].close(1001);
        } catch {}
      }
      return;
    }

    if (tag.startsWith('user:')) {
      const streamId = tag.slice(5);
      let text = false;
      let bytes;
      if (typeof message === 'string') {
        text = true;
        bytes = new TextEncoder().encode(message);
      } else if (message instanceof ArrayBuffer) {
        bytes = new Uint8Array(message);
      } else if (Array.isArray(message)) {
        bytes = new Uint8Array(message);
      } else {
        text = true;
        bytes = new TextEncoder().encode(String(message));
      }
      this.sendToAgent({ type: 'wsdata', streamId, text, data_b64: b64encode(bytes) });
    }
  }

  async webSocketClose(ws) {
    const tags = ws.getTags ? ws.getTags() : [];
    const tag = tags[0] || '';
    if (tag === 'agent' || tag.startsWith('agent:')) {
      for (const [, p] of this.pending) {
        p.resolve({ status: 502, headers: {}, body_b64: '' });
      }
      this.pending.clear();
      return;
    }
    if (tag.startsWith('user:')) {
      this.sendToAgent({ type: 'wsclose', streamId: tag.slice(5) });
    }
  }
}
