// LAST MILE relay server: presence, private rooms, invites, ready-up, and a relay between the
// host phone (the authority of a session) and the other players. It never runs the game itself.
//
// Deploy on Render (free): root dir `server`, build `npm install`, start `npm start`.
'use strict';
const http = require('http');
const { WebSocketServer } = require('ws');

const PORT = process.env.PORT || 8080;
const MAX_ROOM = 4;
const GRACE_MS = 120000;          // a disconnected member keeps their seat this long

const clients = new Map();        // name -> { ws, name, room }
const rooms = new Map();          // id -> { id, host, state, seed, members: [{name, char, ready, conn, left}] }
let nextRoom = 1;

const server = http.createServer((req, res) => {
  res.writeHead(200, { 'content-type': 'text/plain' });
  res.end('LAST MILE relay OK\n');
});
const wss = new WebSocketServer({ server, maxPayload: 256 * 1024 });

function send(ws, obj) {
  if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj));
}
function sendTo(name, obj) {
  const c = clients.get(name);
  if (c) send(c.ws, obj);
}
function roomView(r) {
  return { id: r.id, host: r.host, state: r.state, seed: r.seed,
    members: r.members.map(m => ({ name: m.name, char: m.char, ready: m.ready, conn: m.conn })) };
}
function pushRoom(r) {
  const v = roomView(r);
  for (const m of r.members) if (m.conn) sendTo(m.name, { t: 'room', room: v });
}
function cleanName(s) {
  s = String(s || '').trim().replace(/[\u0000-\u001f<>]/g, '').slice(0, 20);
  return s;
}
function leaveRoom(name, silent) {
  const c = clients.get(name);
  const rid = c ? c.room : null;
  if (!rid) return;
  const r = rooms.get(rid);
  if (c) c.room = null;
  if (!r) return;
  r.members = r.members.filter(m => m.name !== name);
  if (r.members.length === 0) { rooms.delete(rid); return; }
  if (!silent) for (const m of r.members) sendTo(m.name, { t: 'left', name });
  if (r.host === name) migrate(r);
  pushRoom(r);
}
function migrate(r) {
  const next = r.members.find(m => m.conn);
  if (!next) return;
  r.host = next.name;
  for (const m of r.members) if (m.conn) sendTo(m.name, { t: 'host', name: next.name });
}
function presence(names) {
  const out = {};
  for (const n of names || []) {
    const c = clients.get(n);
    if (!c) continue;
    const r = c.room ? rooms.get(c.room) : null;
    out[n] = { room: r ? r.id : null, host: r ? r.host : null, state: r ? r.state : null, size: r ? r.members.length : 0 };
  }
  return out;
}

wss.on('connection', (ws) => {
  let me = null;
  ws.isAlive = true;
  ws.on('pong', () => { ws.isAlive = true; });
  ws.on('message', (raw) => {
    let m;
    try { m = JSON.parse(raw); } catch (e) { return; }
    if (!m || typeof m.t !== 'string') return;
    if (m.t === 'hello') {
      const name = cleanName(m.name);
      if (!name) return send(ws, { t: 'err', text: 'اكتب اسمك في الإعدادات أول' });
      const old = clients.get(name);
      if (old && old.ws !== ws) { try { old.ws.close(4000, 'replaced'); } catch (e) {} }
      me = name;
      const prevRoom = old ? old.room : null;
      clients.set(name, { ws, name, room: prevRoom });
      send(ws, { t: 'welcome', name });
      // coming back to a room we dropped out of
      for (const r of rooms.values()) {
        const mem = r.members.find(x => x.name === name);
        if (!mem) continue;
        mem.conn = true;
        mem.left = 0;
        clients.get(name).room = r.id;
        send(ws, { t: 'rejoin', room: roomView(r) });
        for (const o of r.members) if (o.name !== name && o.conn) sendTo(o.name, { t: 'back', name });
        pushRoom(r);
        break;
      }
      return;
    }
    if (!me) return;
    const c = clients.get(me);
    if (!c || c.ws !== ws) return;
    const r = c.room ? rooms.get(c.room) : null;
    switch (m.t) {
      case 'friends':
        send(ws, { t: 'presence', online: presence(m.list) });
        break;
      case 'create': {
        leaveRoom(me);
        const id = 'r' + (nextRoom++);
        const room = { id, host: me, state: 'lobby', seed: 0, members: [{ name: me, char: String(m.char || 'survivor2'), ready: false, conn: true, left: 0 }] };
        rooms.set(id, room);
        c.room = id;
        pushRoom(room);
        break;
      }
      case 'invite': {
        if (!r) break;
        const to = cleanName(m.to);
        if (!clients.has(to)) { send(ws, { t: 'err', text: to + ' مو متصل الحين' }); break; }
        sendTo(to, { t: 'invited', from: me, room: r.id });
        send(ws, { t: 'note', text: 'انرسلت الدعوة لـ ' + to });
        break;
      }
      case 'join': {
        let target = rooms.get(String(m.room || ''));
        if (!target && m.host) {
          const hc = clients.get(cleanName(m.host));
          if (hc && hc.room) target = rooms.get(hc.room);
        }
        if (!target) { send(ws, { t: 'err', text: 'الغرفة ما عادت موجودة' }); break; }
        if (target.members.find(x => x.name === me)) { pushRoom(target); break; }
        if (target.members.length >= MAX_ROOM) { send(ws, { t: 'err', text: 'الغرفة مليانة' }); break; }
        if (target.state !== 'lobby') { send(ws, { t: 'err', text: 'اللعبة بدت' }); break; }
        leaveRoom(me);
        target.members.push({ name: me, char: String(m.char || 'survivor1'), ready: false, conn: true, left: 0 });
        c.room = target.id;
        pushRoom(target);
        break;
      }
      case 'leave':
        leaveRoom(me);
        send(ws, { t: 'room', room: null });
        break;
      case 'ready': {
        if (!r) break;
        const mem = r.members.find(x => x.name === me);
        if (mem) mem.ready = !!m.on;
        pushRoom(r);
        break;
      }
      case 'char': {
        if (!r) break;
        const mem = r.members.find(x => x.name === me);
        if (mem) mem.char = String(m.c || mem.char).slice(0, 20);
        pushRoom(r);
        break;
      }
      case 'start': {
        if (!r || r.host !== me || r.state !== 'lobby') break;
        const notReady = r.members.filter(x => x.name !== me && !x.ready);
        if (notReady.length) { send(ws, { t: 'err', text: 'باقي لاعبين ما جهزوا' }); break; }
        r.state = 'game';
        r.seed = 1 + Math.floor(Math.random() * 2000000000);
        const roster = r.members.map(x => ({ name: x.name, char: x.char }));
        for (const x of r.members) sendTo(x.name, { t: 'start', seed: r.seed, host: r.host, roster });
        pushRoom(r);
        break;
      }
      case 'end': {
        if (!r || r.host !== me) break;
        r.state = 'lobby';
        for (const x of r.members) x.ready = false;
        pushRoom(r);
        break;
      }
      case 'to_host':
        if (r) sendTo(r.host, { t: 'msg', from: me, d: m.d });
        break;
      case 'bcast':
        if (r && r.host === me) for (const x of r.members) if (x.name !== me && x.conn) sendTo(x.name, { t: 'msg', from: me, d: m.d });
        break;
      case 'to':
        if (r && r.host === me) sendTo(cleanName(m.n), { t: 'msg', from: me, d: m.d });
        break;
      case 'v':
        if (r) for (const x of r.members) if (x.name !== me && x.conn) sendTo(x.name, { t: 'v', from: me, d: m.d, r: !!m.r, l: m.l || 0, sr: m.sr || 11025, mc: !!m.mc });
        break;
      case 'ping':
        send(ws, { t: 'pong', at: m.at });
        break;
    }
  });
  ws.on('close', () => {
    if (!me) return;
    const c = clients.get(me);
    if (!c || c.ws !== ws) return;
    const r = c.room ? rooms.get(c.room) : null;
    clients.delete(me);
    if (!r) return;
    if (r.state === 'lobby') {
      clients.set(me, { ws: null, name: me, room: r.id });
      leaveRoom(me);
      clients.delete(me);
      return;
    }
    const mem = r.members.find(x => x.name === me);
    if (mem) { mem.conn = false; mem.left = Date.now(); }
    for (const x of r.members) if (x.conn) sendTo(x.name, { t: 'left', name: me });
    if (r.host === me) migrate(r);
    pushRoom(r);
  });
});

// drop members who never came back, and dead sockets
setInterval(() => {
  const now = Date.now();
  for (const r of rooms.values()) {
    r.members = r.members.filter(m => m.conn || now - m.left < GRACE_MS);
    if (!r.members.some(m => m.conn)) rooms.delete(r.id);
  }
  for (const ws of wss.clients) {
    if (!ws.isAlive) { ws.terminate(); continue; }
    ws.isAlive = false;
    try { ws.ping(); } catch (e) {}
  }
}, 15000);

server.listen(PORT, () => console.log('LAST MILE relay on ' + PORT));
module.exports = { server };
