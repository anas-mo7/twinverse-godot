// TWINVERSE relay, Cloudflare Worker + Durable Object shape.
//
// Same JSON protocol as server/relay.mjs, so pointing the game at a deployed
// worker is a URL change and nothing else. Uses the WebSocket Hibernation API:
// an idle room costs no compute time, which is what keeps two players inside the
// free plan. Not deployed and not run against Cloudflare from here: there is no
// account to deploy it to yet.

export class Room {
  constructor(state) {
    this.state = state;
    this.seed = null;
    this.secret = null;
    this.edits = new Map();
  }

  async load() {
    const stored = await this.state.storage.get(['seed', 'secret', 'edits']);
    this.seed = stored.seed ?? null;
    this.secret = stored.secret ?? null;
    this.edits = new Map(stored.edits ? Object.entries(stored.edits) : []);
  }

  async save() {
    await this.state.storage.put({
      seed: this.seed,
      secret: this.secret,
      edits: Object.fromEntries(this.edits),
    });
  }

  async fetch(request) {
    if (request.headers.get('Upgrade') !== 'websocket') {
      return new Response('expected websocket', { status: 426 });
    }
    const url = new URL(request.url);
    const id = url.searchParams.get('id') || `peer-${Math.random().toString(36).slice(2, 8)}`;
    const key = url.searchParams.get('k') || '';
    const seed = Number(url.searchParams.get('seed') || 0);

    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);

    if (this.seed === null) {
      this.seed = seed || Math.floor(Math.random() * 1e9);
    }
    if (this.secret === null) {
      this.secret = key;
    } else if (this.secret !== key) {
      // Same rule as the local relay: answer with the reason, then close, so the
      // player reads why instead of seeing a link that silently died.
      server.accept();
      server.send(JSON.stringify({ t: 'rejected', reason: 'This room is private. Use the full invite link.' }));
      await new Promise((resolve) => setTimeout(resolve, 500));
      try { server.close(); } catch {}
      return new Response(null, { status: 101, webSocket: client });
    }

    this.state.acceptWebSocket(server, [id]);

    const edits = [...this.edits.entries()].map(([pos, type]) => {
      const [x, y, z] = pos.split(',').map(Number);
      return [x, y, z, type];
    });
    server.send(JSON.stringify({
      t: 'joined', id, seed: this.seed, edits,
      peers: this.state.getWebSockets().map((ws) => ws.deserializeAttachment?.()?.id).filter(Boolean),
    }));
    await this.save();
    return new Response(null, { status: 101, webSocket: client });
  }

  broadcast(sender, payload) {
    const text = JSON.stringify(payload);
    for (const ws of this.state.getWebSockets()) {
      if (ws === sender) continue;
      try { ws.send(text); } catch { /* peer went away */ }
    }
  }

  async webSocketMessage(ws, raw) {
    await this.load();
    let msg;
    try { msg = JSON.parse(String(raw)); } catch { return; }
    if (msg.t === 'state') {
      this.broadcast(ws, { t: 'peer', id: msg.id, pos: msg.pos, yaw: msg.yaw });
    } else if (msg.t === 'chat') {
      const text = String(msg.text || '').slice(0, 200);
      if (!text.trim()) return;
      this.broadcast(ws, { t: 'chat', id: msg.id, text });
    } else if (msg.t === 'edit') {
      const [x, y, z] = msg.pos;
      const pos = `${x},${y},${z}`;
      if (msg.type) this.edits.set(pos, String(msg.type)); else this.edits.delete(pos);
      this.broadcast(ws, { t: 'edit', pos: msg.pos, type: msg.type, from: msg.id });
      await this.save();
    }
  }

  async webSocketClose(ws) {
    this.broadcast(ws, { t: 'peer_left', id: '' });
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const room = url.searchParams.get('room') || 'default';
    const id = env.ROOM.idFromName(room);
    return env.ROOM.get(id).fetch(request);
  },
};
