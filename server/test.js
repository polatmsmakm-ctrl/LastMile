// node test.js — rooms, invites, ready-up, start, relay, voice relay, host migration, rejoin.
'use strict';
process.env.PORT = process.env.PORT || '8199';
const { server } = require('./server.js');
const WebSocket = require('ws');
const URL = 'ws://127.0.0.1:' + process.env.PORT;

function client(name) {
  return new Promise((resolve) => {
    const ws = new WebSocket(URL);
    const c = { name, ws, inbox: [], waiters: [] };
    ws.on('message', (raw) => {
      const m = JSON.parse(raw);
      c.inbox.push(m);
      c.waiters = c.waiters.filter(w => { if (w.f(m)) { w.res(m); return false; } return true; });
    });
    ws.on('open', () => { c.send({ t: 'hello', name }); resolve(c); });
    c.send = (o) => ws.send(JSON.stringify(o));
    c.wait = (f, ms = 3000) => new Promise((res, rej) => {
      const hit = c.inbox.find(f);
      if (hit) { c.inbox.splice(c.inbox.indexOf(hit), 1); return res(hit); }
      const w = { f, res };
      c.waiters.push(w);
      setTimeout(() => rej(new Error(name + ' timed out')), ms);
    });
  });
}
let fails = 0;
function ok(cond, what) { console.log((cond ? 'PASS ' : 'FAIL ') + what); if (!cond) fails++; }

(async () => {
  try {
    const a = await client('Rashid');
    const b = await client('Fahad');
    const c = await client('Sara');
    await a.wait(m => m.t === 'welcome');
    a.send({ t: 'friends', list: ['Fahad', 'Nobody'] });
    const pres = await a.wait(m => m.t === 'presence');
    ok(pres.online.Fahad && !pres.online.Nobody, 'presence shows online friends only');
    a.send({ t: 'create', char: 'survivor2' });
    const r1 = await a.wait(m => m.t === 'room' && m.room);
    ok(r1.room.host === 'Rashid' && r1.room.members.length === 1, 'room created');
    a.send({ t: 'invite', to: 'Fahad' });
    const inv = await b.wait(m => m.t === 'invited');
    ok(inv.from === 'Rashid', 'invite delivered');
    b.send({ t: 'join', room: inv.room, char: 'survivor1' });
    c.send({ t: 'join', host: 'Rashid', char: 'survivor8' });
    await a.wait(m => m.t === 'room' && m.room && m.room.members.length === 3);
    ok(true, 'two friends joined (by invite and by host name)');
    a.send({ t: 'start' });
    const e1 = await a.wait(m => m.t === 'err');
    ok(/جهزوا/.test(e1.text), 'cannot start before everyone is ready');
    b.send({ t: 'ready', on: true });
    c.send({ t: 'ready', on: true });
    await a.wait(m => m.t === 'room' && m.room && m.room.members.filter(x => x.ready).length === 2);
    a.send({ t: 'start' });
    const s1 = await b.wait(m => m.t === 'start');
    ok(s1.host === 'Rashid' && s1.roster.length === 3 && s1.seed > 0, 'game starts for everyone with one seed');
    b.send({ t: 'to_host', d: { k: 'hi' } });
    const toHost = await a.wait(m => m.t === 'msg' && m.from === 'Fahad');
    ok(toHost.d.k === 'hi', 'client -> host relay');
    a.send({ t: 'bcast', d: { k: 'snap' } });
    const bc = await c.wait(m => m.t === 'msg' && m.d.k === 'snap');
    ok(bc.from === 'Rashid', 'host broadcast');
    b.send({ t: 'v', d: 'AAAA', r: true, l: 0.2, sr: 11025, mc: true });
    const v = await c.wait(m => m.t === 'v');
    ok(v.from === 'Fahad' && v.r === true && v.mc === true, 'voice relay with radio and consent flags');
    // the host drops: the next player becomes host
    a.ws.close();
    const h = await b.wait(m => m.t === 'host');
    ok(h.name === 'Fahad', 'host migration to the next player');
    // the old host comes back into the same game
    const a2 = await client('Rashid');
    const rj = await a2.wait(m => m.t === 'rejoin');
    ok(rj.room.state === 'game' && rj.room.host === 'Fahad', 'rejoin the running game');
    const back = await b.wait(m => m.t === 'back');
    ok(back.name === 'Rashid', 'others told the player is back');
    for (const x of [a2, b, c]) x.ws.close();
  } catch (e) {
    console.log('FAIL ' + e.message);
    fails++;
  }
  server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASSED');
  process.exit(fails ? 1 : 0);
})();
