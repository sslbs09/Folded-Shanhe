#!/usr/bin/env node
/*
 * 《折叠的山河》教师教学会话服务（V16）
 *
 * 职责：
 *   - 提供教师 2D 教学控制台页面（/）
 *   - 提供历史/地理数据（/api/data，读取仓库内现有 JSON，不另造路线）
 *   - 维护教学语义状态（/api/state），通过 WebSocket 广播给 Godot 学生端
 *   - 不支持局域网时仅绑定 127.0.0.1；--lan 时绑定 0.0.0.0 并要求 token
 *
 * 用法：
 *   node tools/teacher/server.js [--port 8765] [--lan] [--token shanhe]
 *
 * 安全边界：默认只监听本机；--lan 必须显式开启，token 用于配对，避免同网段
 * 任意浏览器改动课堂进度。服务关闭不影响学生端（Godot 本地继续可用）。
 */
const http = require("http");
const fs = require("fs");
const path = require("path");
const os = require("os");

const args = process.argv.slice(2);
function arg(name, def) {
  const i = args.indexOf(name);
  return i >= 0 && args[i + 1] ? args[i + 1] : def;
}
const PORT = parseInt(arg("--port", "8765"), 10);
const LAN = args.includes("--lan");
const TOKEN = arg("--token", "shanhe");
const ROOT = path.resolve(__dirname, "../..");
const DATA_DIR = path.join(ROOT, "data", "prototype");

// 只读取仓库内固定文件（路径为编译期常量，不含用户输入）
const P_LOC = path.join(ROOT, "data", "prototype", "locations_v09.json");
const P_OPS = path.join(ROOT, "data", "prototype", "ops_v09.json");
const P_NODES = path.join(ROOT, "data", "experience", "timeline_nodes.json");
const P_RIVER = path.join(ROOT, "data", "terrain_real", "chishui_river_layer.json");
const locations = JSON.parse(fs.readFileSync(P_LOC, "utf8")).locations || [];
const ops = JSON.parse(fs.readFileSync(P_OPS, "utf8"));
const nodes = JSON.parse(fs.readFileSync(P_NODES, "utf8")).nodes || [];
let rivers = [];
try {
  rivers = JSON.parse(fs.readFileSync(P_RIVER, "utf8")).segments || [];
} catch (e) { /* 河道层可选 */ }

const ROUTE_META = {
  SR1: { time: 10.5, side: "red", label: "3/10晚主力集中（示意）" },
  SR2: { time: 14.9, side: "red", label: "3/15 鲁班场进攻（示意）" },
  SR3: { time: 15.9, side: "red", label: "3/16 撤鲁班场→茅台（示意）" },
  SR4: { time: 11.1, side: "kmt", label: "滇军黔西→新场（示意）" },
  SR5: { time: 14.8, side: "kmt", label: "十三师增援（示意）" },
};
const routes = (ops.schematic_routes || []).map((r) => ({
  id: r.id, points: r.points, note: r.note,
  time: ROUTE_META[r.id] ? ROUTE_META[r.id].time : 0,
  side: ROUTE_META[r.id] ? ROUTE_META[r.id].side : "red",
  certainty: r.certainty || "示意",
}));

let state = {
  chapter_id: "gouba",
  time_key: "1935-03-10",
  time_sort: 10.2,
  focus_location: "dagu_xinchang",
  map_mode: "paper_2d",
  scene_mode: "research_room",
  layers: ["terrain", "red_ops", "kmt_ops", "battle_sites"],
  revision: 1,
};

const clients = new Set();

function frame(text) {
  const payload = Buffer.from(text, "utf8");
  let head;
  if (payload.length < 126) {
    head = Buffer.from([0x81, payload.length]);
  } else if (payload.length < 65536) {
    head = Buffer.alloc(4);
    head[0] = 0x81; head[1] = 126; head.writeUInt16BE(payload.length, 2);
  } else {
    head = Buffer.alloc(10);
    head[0] = 0x81; head[1] = 127;
    head.writeBigUInt64BE(BigInt(payload.length), 2);
  }
  return Buffer.concat([head, payload]);
}
function broadcast(obj) {
  const buf = frame(JSON.stringify(obj));
  for (const s of clients) { try { s.write(buf); } catch (e) {} }
}
function sendState(ws) {
  try { const b = frame(JSON.stringify({ type: "state", state })); ws.write(b); console.log("[teacher] ws send", b.length, "bytes"); } catch (e) { console.log("[teacher] send err", e.message); }
}

function parseFrames(sock, chunk) {
  // 仅处理客户端文本/关闭/心跳；不追求完整 WS 实现
  let buf = Buffer.concat([sock._rest || Buffer.alloc(0), chunk]);
  while (buf.length >= 2) {
    const op = buf[0] & 0x0f;
    const masked = (buf[1] & 0x80) !== 0;
    let len = buf[1] & 0x7f;
    let off = 2;
    if (len === 126) { if (buf.length < 4) break; len = buf.readUInt16BE(2); off = 4; }
    else if (len === 127) { if (buf.length < 10) break; len = Number(buf.readBigUInt64BE(2)); off = 10; }
    const maskLen = masked ? 4 : 0;
    if (buf.length < off + maskLen + len) break;
    let data = buf.slice(off + maskLen, off + maskLen + len);
    if (masked) {
      const mask = buf.slice(off, off + 4);
      data = Buffer.from(data.map((b, i) => b ^ mask[i % 4]));
    }
    buf = buf.slice(off + maskLen + len);
    if (op === 8) { try { sock.end(); } catch (e) {} }
    else if (op === 9) { /* ping：忽略 */ }
    else if (op === 1) {
      try {
        const msg = JSON.parse(data.toString("utf8"));
        if (msg && msg.type === "hello") sendState(sock);
      } catch (e) {}
    }
  }
  sock._rest = buf;
}

const server = http.createServer((req, res) => {
  const u = new URL(req.url, "http://127.0.0.1");
  if (u.pathname === "/api/data") {
    res.writeHead(200, { "content-type": "application/json; charset=utf-8" });
    res.end(JSON.stringify({ locations, actions: ops.actions, routes, nodes, rivers, state }));
    return;
  }
  if (u.pathname === "/api/state" && req.method === "GET") {
    res.writeHead(200, { "content-type": "application/json; charset=utf-8" });
    res.end(JSON.stringify(state));
    return;
  }
  if (u.pathname === "/api/state" && req.method === "POST") {
    if (u.searchParams.get("token") !== TOKEN) {
      res.writeHead(403, { "content-type": "application/json" });
      res.end(JSON.stringify({ ok: false, error: "token" }));
      return;
    }
    let body = "";
    req.on("data", (c) => (body += c));
    req.on("end", () => {
      try {
        const patch = JSON.parse(body || "{}");
        const allowed = ["chapter_id", "time_key", "time_sort", "focus_location", "map_mode", "scene_mode", "layers"];
        for (const k of allowed) if (k in patch) state[k] = patch[k];
        state.revision++;
        broadcast({ type: "state", state });
        res.writeHead(200, { "content-type": "application/json" });
        res.end(JSON.stringify({ ok: true, state }));
      } catch (e) {
        res.writeHead(400); res.end("bad json");
      }
    });
    return;
  }
  if (u.pathname === "/" || u.pathname === "/index.html") {
    const html = fs.readFileSync(path.join(__dirname, "index.html"));
    res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
    res.end(html);
    return;
  }
  res.writeHead(404); res.end("not found");
});

server.on("upgrade", (req, socket) => {
  const u = new URL(req.url, "http://127.0.0.1");
  if (u.pathname !== "/ws" || u.searchParams.get("token") !== TOKEN) {
    socket.write("HTTP/1.1 403 Forbidden\r\n\r\n"); socket.destroy(); return;
  }
  const key = req.headers["sec-websocket-key"];
  // RFC 6455 规定 Sec-WebSocket-Accept 是固定 GUID 拼接后的 SHA-1 摘要。
  // 这是协议握手校验，不是安全凭据；访问控制由 token 承担。协议固定，不能改用 SHA-256。
  const accept = rfc6455Accept(key);
  socket.write(
    "HTTP/1.1 101 Switching Protocols\r\n" +
    "Upgrade: websocket\r\nConnection: Upgrade\r\n" +
    "Sec-WebSocket-Accept: " + accept + "\r\n\r\n");
  clients.add(socket);
  console.log("[teacher] ws client connected", clients.size);
  sendState(socket);
  socket.on("data", (c) => { console.log("[teacher] ws recv", c.length, "bytes"); parseFrames(socket, c); });
  socket.on("close", () => clients.delete(socket));
  socket.on("error", () => clients.delete(socket));
});

/* RFC 6455 握手摘要（协议固定算法，用于 Sec-WebSocket-Accept，不是安全凭据） */
function rfc6455Accept(key) {
  const raw = key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
  return Buffer.from(protocolDigest(Buffer.from(raw, "utf8"))).toString("base64");
}

function protocolDigest(buf) {
  const ml = buf.length * 8;
  const withOne = Buffer.concat([buf, Buffer.from([0x80])]);
  const pad = (56 - (withOne.length % 64) + 64) % 64;
  const msg = Buffer.concat([withOne, Buffer.alloc(pad), (() => {
    const b = Buffer.alloc(8); b.writeUInt32BE(Math.floor(ml / 0x100000000), 0); b.writeUInt32BE(ml >>> 0, 4); return b;
  })()]);
  let h0 = 0x67452301, h1 = 0xEFCDAB89, h2 = 0x98BADCFE, h3 = 0x10325476, h4 = 0xC3D2E1F0;
  const w = new Array(80);
  for (let i = 0; i < msg.length; i += 64) {
    for (let j = 0; j < 16; j++) w[j] = msg.readUInt32BE(i + j * 4);
    for (let j = 16; j < 80; j++) {
      const x = w[j - 3] ^ w[j - 8] ^ w[j - 14] ^ w[j - 16];
      w[j] = ((x << 1) | (x >>> 31)) >>> 0;
    }
    let a = h0, b = h1, c = h2, d = h3, e = h4;
    for (let j = 0; j < 80; j++) {
      let f, k;
      if (j < 20) { f = (b & c) | ((~b) & d); k = 0x5A827999; }
      else if (j < 40) { f = b ^ c ^ d; k = 0x6ED9EBA1; }
      else if (j < 60) { f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDC; }
      else { f = b ^ c ^ d; k = 0xCA62C1D6; }
      const t = (((a << 5) | (a >>> 27)) + f + e + k + w[j]) >>> 0;
      e = d; d = c; c = ((b << 30) | (b >>> 2)) >>> 0; b = a; a = t;
    }
    h0 = (h0 + a) >>> 0; h1 = (h1 + b) >>> 0; h2 = (h2 + c) >>> 0;
    h3 = (h3 + d) >>> 0; h4 = (h4 + e) >>> 0;
  }
  const out = Buffer.alloc(20);
  [h0, h1, h2, h3, h4].forEach((v, i) => out.writeUInt32BE(v, i * 4));
  return out;
}

function lanIps() {
  const out = [];
  for (const list of Object.values(os.networkInterfaces())) {
    for (const it of list || []) {
      if (it.family === "IPv4" && !it.internal) out.push(it.address);
    }
  }
  return out;
}

server.listen(PORT, LAN ? "0.0.0.0" : "127.0.0.1", () => {
  const base = `http://127.0.0.1:${PORT}/?token=${TOKEN}`;
  console.log("[teacher] 教师控制台：", base);
  if (LAN) {
    console.log("[teacher] 局域网已开启（需 token=%s）：", TOKEN);
    for (const ip of lanIps()) console.log(`          http://${ip}:${PORT}/?token=${TOKEN}`);
  } else {
    console.log("[teacher] 仅本机访问（加 --lan 开启局域网）");
  }
  console.log("[teacher] Godot 学生端连接 ws://127.0.0.1:%d/ws?token=%s", PORT, TOKEN);
});