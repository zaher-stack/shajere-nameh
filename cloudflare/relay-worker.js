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
// NOTE: socket bookkeeping deliberately avoids hibernatable-websocket tags
// (unreliable in this account/runtime combo); sockets are held in instance
// state (the DO stays as long as sockets are open; the agent auto-reconnects
// with a ping watchdog if the DO is ever evicted/redeployed).
//
// Deployed via Cloudflare API (see cf_deploy_worker.py in workspace history).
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
    this.agentWs = null;         // WebSocket to VPS agent (server side)
    this.pending = new Map();    // jobId -> { resolve }
    this.userWs = new Map();     // streamId -> WebSocket to user (server side)
    this.seq = 0;
  }

  async diagPut(key, val) {
    try { await this.ctx.storage.put(key, val); } catch {}
  }

  agentOnline() {
    return !!(this.agentWs && this.agentWs.readyState === 1);
  }

  sendToAgent(obj) {
    if (!this.agentOnline()) return false;
    try {
      this.agentWs.send(JSON.stringify(obj));
      return true;
    } catch (e) {
      this.diagPut('lastSendError', String(e && e.stack || e) + ' at ' + new Date().toISOString());
      return false;
    }
  }

  async fetch(request) {
    const url = new URL(request.url);
    const upgrade = (request.headers.get('Upgrade') || '').toLowerCase() === 'websocket';

    if (url.pathname === '/_agent/debug') {
      const out = { now: Date.now(), pending: this.pending.size, agentOnline: this.agentOnline(), userStreams: this.userWs.size };
      try {
        await this.ctx.storage.put('probe', out.now);
        out.probeGet = await this.ctx.storage.get('probe');
      } catch (e) { out.storageErr = String(e); }
      try { out.lastMsg = await this.ctx.storage.get('lastMsg'); } catch {}
      try { out.lastSendError = await this.ctx.storage.get('lastSendError'); } catch {}
      try { out.lastJob = await this.ctx.storage.get('lastJob'); } catch {}
      return Response.json(out);
    }

    if (url.pathname === AGENT_PATH) {
      const [client, server] = Object.values(new WebSocketPair());
      if (this.agentWs && this.agentWs !== server) {
        try { this.agentWs.close(1001); } catch {}
      }
      server.accept();
      this.agentWs = server;
      server.addEventListener('message', (event) => {
        this.onAgentMessage(event.data);
      });
      server.addEventListener('close', () => {
        if (this.agentWs === server) {
          this.agentWs = null;
          for (const [, p] of this.pending) {
            p.resolve({ status: 502, headers: {}, body_b64: '' });
          }
          this.pending.clear();
        }
      });
      return new Response(null, { status: 101, webSocket: client });
    }

    if (upgrade) {
      if (url.pathname !== '/ws') return new Response('not found', { status: 404 });
      const [client, server] = Object.values(new WebSocketPair());
      const streamId = 's' + (++this.seq) + '-' + Date.now().toString(36);
      server.accept();
      this.userWs.set(streamId, server);
      server.addEventListener('message', (event) => {
        const data = event.data;
        let text = false;
        let bytes;
        if (typeof data === 'string') {
          text = true;
          bytes = new TextEncoder().encode(data);
        } else if (data instanceof ArrayBuffer) {
          bytes = new Uint8Array(data);
        } else {
          bytes = new Uint8Array(data || []);
        }
        this.sendToAgent({ type: 'wsdata', streamId, text, data_b64: b64encode(bytes) });
      });
      server.addEventListener('close', () => {
        this.userWs.delete(streamId);
        this.sendToAgent({ type: 'wsclose', streamId });
      });
      this.sendToAgent({ type: 'wsopen', streamId, path: url.pathname + url.search });
      return new Response(null, { status: 101, webSocket: client });
    }

    // Plain HTTP job forwarded to the VPS agent.
    if (!this.agentOnline()) {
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
    const sent = this.sendToAgent({
      type: 'job',
      id,
      method: request.method,
      path: url.pathname + url.search,
      headers,
      body_b64: b64encode(bodyBuf),
    });
    this.diagPut('lastJob', { id, path: url.pathname, sent, at: new Date().toISOString() });
    if (!sent) {
      this.pending.delete(id);
      return Response.json({ error: 'relay_agent_down' }, { status: 502 });
    }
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

  async onAgentMessage(message) {
    let obj;
    try { obj = JSON.parse(message); } catch { return; }
    if (obj.type !== 'wsdata') {
      await this.diagPut('lastMsg', {
        type: typeof message,
        preview: String(message).slice(0, 80),
        at: new Date().toISOString(),
      });
    }
    if (obj.type === 'ping') {
      this.sendToAgent({ type: 'pong' });
    } else if (obj.type === 'result') {
      const p = this.pending.get(obj.id);
      if (p) { this.pending.delete(obj.id); p.resolve(obj); }
    } else if (obj.type === 'wsdata') {
      const user = this.userWs.get(obj.streamId);
      if (user) {
        try {
          const bytes = b64decode(obj.data_b64 || '');
          if (obj.text) user.send(new TextDecoder().decode(bytes));
          else user.send(bytes);
        } catch {}
      }
    } else if (obj.type === 'wsclose') {
      const user = this.userWs.get(obj.streamId);
      if (user) {
        this.userWs.delete(obj.streamId);
        try { user.close(1001); } catch {}
      }
    }
  }
}
