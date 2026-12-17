// TWINVERSE room relay. A plain JSON-over-WebSocket room server: it keeps the
// room's seed and block edits, relays player state, and lets a player rejoin the
// same room and get the current world back. The host is a configurable endpoint
// on the client side; this file is that endpoint for local testing.
import { WebSocketServer } from 'ws';

const PORT = Number(process.env.PORT || 9080);
const rooms = new Map(); // code -> { seed, edits: Map("x,y,z" -> type), members: Map(id -> ws) }

function roomFor(code, seed) {
  if (!rooms.has(code)) {
    rooms.set(code, { seed: seed ?? Math.floor(Math.random() * 1e9), edits: new Map(), members: new Map() });
  }
  return rooms.get(code);
}

function send(ws, obj) {
  if (ws.readyState === 1) ws.send(JSON.stringify(obj));
}

function broadcast(room, exceptId, obj) {
  for (const [id, ws] of room.members) {
    if (id !== exceptId) send(ws, obj);
  }
}

const wss = new WebSocketServer({ port: PORT });
console.log(`relay listening on ws://127.0.0.1:${PORT}`);

wss.on('connection', (ws) => {
  let room = null;
  let id = null;

  ws.on('message', (raw) => {
    let msg;
    try { msg = JSON.parse(String(raw)); } catch { return; }
    if (msg.t === 'join') {
      room = roomFor(String(msg.room || 'default'), Number.isFinite(msg.seed) ? msg.seed : undefined);
      const secret = String(msg.k || '');
      if (room.secret === null || room.secret === undefined) {
        room.secret = secret;
      } else if (room.secret !== secret) {
        send(ws, { t: 'rejected', reason: 'This room is private. Use the full invite link.' });
        // Give the refusal time to travel before the socket goes: closing in the
        // same tick loses the reason and the player only sees a dead link.
        setTimeout(() => { try { ws.close(); } catch {} }, 500);
        return;
      }
      id = String(msg.id || `peer-${Math.random().toString(36).slice(2, 8)}`);
      room.members.set(id, ws);
      const edits = [];
      for (const [key, type] of room.edits) {
        const [x, y, z] = key.split(',').map(Number);
        edits.push([x, y, z, type]);
      }
      send(ws, { t: 'joined', id, room: msg.room, seed: room.seed, edits, peers: [...room.members.keys()] });
      console.log(`join room=${msg.room} id=${id} members=${room.members.size} seed=${room.seed}`);
      broadcast(room, id, { t: 'peer_joined', id });
      return;
    }
    if (!room || !id) return;
    if (msg.t === 'state') {
      broadcast(room, id, { t: 'peer', id, pos: msg.pos, yaw: msg.yaw });
      return;
    }
    if (msg.t === 'chat') {
      // In-game chat: short, plain text, relayed to the other players in the room.
      const text = String(msg.text || '').slice(0, 200);
      if (!text.trim()) return;
      console.log(`chat room=${[...rooms.keys()].find((k) => rooms.get(k) === room)} from=${id} len=${text.length}`);
      broadcast(room, id, { t: 'chat', id, text });
      return;
    }
    if (msg.t === 'edit') {
      const [x, y, z] = msg.pos;
      const key = `${x},${y},${z}`;
      if (msg.type) room.edits.set(key, String(msg.type)); else room.edits.delete(key);
      console.log(`edit room=${[...rooms.keys()].find((k) => rooms.get(k) === room)} from=${id} pos=${key} type=${msg.type}`);
      broadcast(room, id, { t: 'edit', pos: msg.pos, type: msg.type, from: id });
      return;
    }
  });

  ws.on('close', () => {
    if (!room || !id) return;
    room.members.delete(id);
    broadcast(room, id, { t: 'peer_left', id });
    if (room.members.size === 0) {
      // Keep the room (and its world) for a while so a player can rejoin.
      setTimeout(() => {
        const r = rooms.get([...rooms.keys()].find((k) => rooms.get(k) === room));
        if (r && r.members.size === 0) rooms.delete([...rooms.keys()].find((k) => rooms.get(k) === r));
      }, 10 * 60 * 1000).unref?.();
    }
  });
});
