#!/usr/bin/env node
// Stateless WebSocket Relay for Flip & Burn browser & desktop cross-play hosting.
// Zero external dependencies (pure Node.js RFC 6455 binary WebSocket server).
// Wire-compatible with P2D's Slopporium relay protocol.
//
// Usage: node tools/relay.mjs [port]   (default: 24682, or env PORT)
//   Host connects:  ws://<host>:24682/host
//   Guest connects: ws://<host>:24682/join/<ROOM_CODE>
//
// Binary framing:
//   Relay -> Host:  [0x01, ...utf8_code]                 HOST_READY
//   Relay -> Host:  [0x02, u32be(guest_id)]              GUEST_JOIN
//   Relay -> Host:  [0x03, u32be(guest_id)]              GUEST_LEFT
//   Relay -> Host:  [0x04, u32be(guest_id), ...payload]  DATA from guest
//   Host  -> Relay: [0x04, u32be(guest_id), ...payload]  DATA to guest
//   Host  -> Relay: [0x06, u32be(guest_id)]              KICK guest
//   Relay -> Guest: [0x05]                               JOIN_OK
//   Relay <-> Guest: raw game packet bytes

import http from "node:http";
import crypto from "node:crypto";

const PORT = Number(process.env.PORT || process.argv[2] || 24682);
const HOST_BIND = process.env.BIND || "0.0.0.0";
const ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ";
const MAX_FRAME = 1024 * 1024; // 1 MiB safety cap

const OP_HOST_READY = 1;
const OP_GUEST_JOIN = 2;
const OP_GUEST_LEFT = 3;
const OP_DATA = 4;
const OP_JOIN_OK = 5;
const OP_KICK = 6;

const rooms = new Map(); // code -> { code, host, nextId, guests: Map<id, ws> }

function makeCode() {
  for (let tries = 0; tries < 64; tries++) {
    let code = "";
    const bytes = crypto.randomBytes(6);
    for (let i = 0; i < 6; i++) code += ALPHABET[bytes[i] % ALPHABET.length];
    if (!rooms.has(code)) return code;
  }
  return crypto.randomBytes(4).toString("hex").toUpperCase();
}

function makeFrame(opcode, payload) {
  const len = payload.length;
  let header;
  if (len < 126) {
    header = Buffer.allocUnsafe(2);
    header[0] = 0x80 | opcode;
    header[1] = len;
  } else if (len < 65536) {
    header = Buffer.allocUnsafe(4);
    header[0] = 0x80 | opcode;
    header[1] = 126;
    header.writeUInt16BE(len, 2);
  } else {
    header = Buffer.allocUnsafe(10);
    header[0] = 0x80 | opcode;
    header[1] = 127;
    header.writeBigUInt64BE(BigInt(len), 2);
  }
  return Buffer.concat([header, payload]);
}

class WsConn {
  constructor(socket) {
    this.socket = socket;
    this.closed = false;
    this.buf = Buffer.alloc(0);
    this.fragOp = 0;
    this.fragParts = [];
    this.onMessage = null;
    this.onClose = null;
    socket.setNoDelay(true);
    socket.on("data", (chunk) => this._onData(chunk));
    socket.on("close", () => this._finish());
    socket.on("error", () => this._finish());
  }

  sendBinary(buf) {
    if (this.closed || this.socket.destroyed) return;
    try {
      this.socket.write(makeFrame(0x02, buf));
    } catch {
      this._finish();
    }
  }

  close(code = 1000) {
    if (this.closed) return;
    this.closed = true;
    try {
      const b = Buffer.allocUnsafe(2);
      b.writeUInt16BE(code, 0);
      this.socket.end(makeFrame(0x08, b));
    } catch {}
    this.socket.destroy();
    if (this.onClose) this.onClose();
  }

  _finish() {
    if (this.closed) return;
    this.closed = true;
    if (this.onClose) this.onClose();
  }

  _onData(chunk) {
    this.buf = this.buf.length ? Buffer.concat([this.buf, chunk]) : chunk;
    while (this.buf.length >= 2) {
      const b0 = this.buf[0];
      const b1 = this.buf[1];
      const fin = (b0 & 0x80) !== 0;
      const opcode = b0 & 0x0f;
      const masked = (b1 & 0x80) !== 0;
      let len = b1 & 0x7f;
      let off = 2;
      if (len === 126) {
        if (this.buf.length < 4) return;
        len = this.buf.readUInt16BE(2);
        off = 4;
      } else if (len === 127) {
        if (this.buf.length < 10) return;
        const big = this.buf.readBigUInt64BE(2);
        if (big > BigInt(MAX_FRAME)) {
          this.close(1009);
          return;
        }
        len = Number(big);
        off = 10;
      }
      if (len > MAX_FRAME) {
        this.close(1009);
        return;
      }
      const maskLen = masked ? 4 : 0;
      if (this.buf.length < off + maskLen + len) return;
      let payload = this.buf.subarray(off + maskLen, off + maskLen + len);
      if (masked) {
        const mask = this.buf.subarray(off, off + 4);
        const out = Buffer.allocUnsafe(len);
        for (let i = 0; i < len; i++) out[i] = payload[i] ^ mask[i & 3];
        payload = out;
      } else {
        payload = Buffer.from(payload);
      }
      this.buf = this.buf.subarray(off + maskLen + len);

      if (opcode === 0x08) {
        this.close(1000);
        return;
      }
      if (opcode === 0x09) {
        if (!this.closed && !this.socket.destroyed) this.socket.write(makeFrame(0x0a, payload));
        continue;
      }
      if (opcode === 0x0a) continue;

      if (opcode === 0x00) {
        this.fragParts.push(payload);
        if (fin) {
          const full = Buffer.concat(this.fragParts);
          this.fragParts = [];
          this.fragOp = 0;
          if (this.onMessage) this.onMessage(full);
        }
      } else if (opcode === 0x01 || opcode === 0x02) {
        if (fin) {
          if (this.onMessage) this.onMessage(payload);
        } else {
          this.fragOp = opcode;
          this.fragParts = [payload];
        }
      }
    }
  }
}

function u32Frame(op, id, extra = null) {
  const b = Buffer.allocUnsafe(5 + (extra ? extra.length : 0));
  b[0] = op;
  b.writeUInt32BE(id, 1);
  if (extra) extra.copy(b, 5);
  return b;
}

const server = http.createServer((req, res) => {
  res.setHeader("Access-Control-Allow-Origin", "*");
  if (req.url === "/health") {
    let guests = 0;
    for (const r of rooms.values()) guests += r.guests.size;
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ ok: true, rooms: rooms.size, guests }));
    return;
  }
  res.writeHead(200, { "Content-Type": "text/plain" });
  res.end("Flip & Burn WebSocket Relay\n");
});

server.on("upgrade", (req, socket) => {
  const key = req.headers["sec-websocket-key"];
  if (!key) {
    socket.destroy();
    return;
  }
  const urlPath = (req.url || "/").split("?")[0];
  const isHost = urlPath === "/host" || urlPath === "/host/";
  const joinMatch = urlPath.match(/^\/join\/([A-Za-z0-9-]+)\/?$/);

  let targetRoom = null;
  if (!isHost) {
    if (!joinMatch) {
      socket.write("HTTP/1.1 404 Not Found\r\n\r\n");
      socket.destroy();
      return;
    }
    const norm = joinMatch[1].toUpperCase().replace(/[^A-Z0-9]/g, "");
    targetRoom = rooms.get(norm);
    if (!targetRoom) {
      socket.write("HTTP/1.1 404 Room Not Found\r\n\r\n");
      socket.destroy();
      return;
    }
  }

  const accept = crypto
    .createHash("sha1")
    .update(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")
    .digest("base64");
  const subproto = req.headers["sec-websocket-protocol"];
  let headers =
    "HTTP/1.1 101 Switching Protocols\r\n" +
    "Upgrade: websocket\r\n" +
    "Connection: Upgrade\r\n" +
    `Sec-WebSocket-Accept: ${accept}\r\n`;
  if (subproto) {
    headers += `Sec-WebSocket-Protocol: ${subproto.split(",")[0].trim()}\r\n`;
  }
  headers += "\r\n";
  socket.write(headers);

  const ws = new WsConn(socket);

  if (isHost) {
    const code = makeCode();
    const room = { code, host: ws, nextId: 1, guests: new Map() };
    rooms.set(code, room);
    console.log(`[relay] Room ${code} opened (active rooms: ${rooms.size})`);
    const codeBuf = Buffer.from(code, "utf8");
    const ready = Buffer.allocUnsafe(1 + codeBuf.length);
    ready[0] = OP_HOST_READY;
    codeBuf.copy(ready, 1);
    ws.sendBinary(ready);

    ws.onMessage = (msg) => {
      if (msg.length < 5) return;
      const op = msg[0];
      const gid = msg.readUInt32BE(1);
      const guest = room.guests.get(gid);
      if (!guest) return;
      if (op === OP_DATA) {
        guest.sendBinary(msg.subarray(5));
      } else if (op === OP_KICK) {
        room.guests.delete(gid);
        guest.close(1000);
      }
    };
    ws.onClose = () => {
      rooms.delete(code);
      for (const g of room.guests.values()) g.close(1001);
      room.guests.clear();
      console.log(`[relay] Room ${code} closed (active rooms: ${rooms.size})`);
    };
  } else {
    const room = targetRoom;
    const gid = room.nextId++;
    room.guests.set(gid, ws);
    console.log(`[relay] Guest #${gid} joined room ${room.code} (${room.guests.size} guests)`);
    room.host.sendBinary(u32Frame(OP_GUEST_JOIN, gid));
    ws.sendBinary(Buffer.from([OP_JOIN_OK]));

    ws.onMessage = (msg) => {
      if (msg.length === 0) return;
      room.host.sendBinary(u32Frame(OP_DATA, gid, msg));
    };
    ws.onClose = () => {
      if (room.guests.delete(gid)) {
        room.host.sendBinary(u32Frame(OP_GUEST_LEFT, gid));
        console.log(`[relay] Guest #${gid} left room ${room.code}`);
      }
    };
  }
});

server.listen(PORT, HOST_BIND, () => {
  console.log(`[relay] Listening on ws://${HOST_BIND}:${PORT} (/host, /join/<CODE>, /health)`);
});
