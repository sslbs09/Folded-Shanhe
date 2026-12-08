#!/usr/bin/env node
/*
 * 《折叠的山河》教师教学会话服务（V16/V17）
 *
 * 职责：
 *   - 教师 2D/2.5D 战役地图页面（/）
 *   - 历史/地理数据（/api/data，读取仓库内 V09 JSON 与 hillshade manifest）
 *   - 教学语义状态（/api/state）+ WebSocket 广播给 Godot 学生端
 *   - 学生状态回传（/api/student）与教师页面展示
 *
 * 用法：
 *   node tools/teacher/server.js [--port 8765] [--lan]
 *
 * 安全边界：
 *   - 默认只监听 127.0.0.1；--lan 必须显式开启。
 *   - 本机回环请求免配对；非回环请求必须携带本次启动生成的随机 token。
 *   - 不写死默认 token；token 只存在于进程内存与本机启动输出中。
 *   - 服务关闭不影响学生端（Godot 本地继续可用）。
 */
const http = require("http");
const fs = require("fs");
const path = require("path");
const os = require("os");
const crypto = require("crypto");

const args = process.argv.slice(2);
function arg(name, def) {
  const i = args.indexOf(name);
  return i >= 0 && args[i + 1] ? args[i + 1] : def;
}
const PORT = parseInt(arg("--port", "8765"), 10);
const LAN = args.includes("--lan");
// 每次启动生成随机配对码；也可由环境变量提供（不写入源码）
const TOKEN = process.env.SHANHE_TEACHER_TOKEN || arg("--token", "") || crypto.randomBytes(12).toString("base64url");
const ROOT = path.resolve(__dirname, "../..");

// 固定文件字面量（不接受请求路径拼接）
const P_LOC = path.join(ROOT, "data", "prototype", "locations_v09.json");
const P_OPS = path.join(ROOT, "data", "prototype", "ops_v09.json");
const P_NODES = path.join(ROOT, "data", "experience", "timeline_nodes.json");
const P_SOURCES = path.join(ROOT, "data", "history", "sources.json");
const P_VIEW = path.join(ROOT, "data", "experience", "map_view.json");
const P_RIVER = path.join(ROOT, "data", "terrain_real", "chishui_river_layer.json");
const P_CAMPAIGN = path.join(ROOT, "data", "prototype", "campaign_routes_1935.json");
const P_RELIEF = path.join(ROOT, "data", "terrain_real", "hillshade", "manifest.json");
const P_GLOBAL_IMG = path.join(ROOT, "data", "terrain_real", "hillshade", "global_relief.jpg");
const P_ZG_IMG = path.join(ROOT, "data", "terrain_real", "hillshade", "zg_relief.jpg");
const P_INDEX = path.join(__dirname, "index.html");
const P_ANNIV = path.join(__dirname, "anniversary.html");

// 数据文件路径全部是编译期常量；不接受请求参数拼路径。
const locRoot = JSON.parse(fs.readFileSync(P_LOC, "utf8"));
const locations = locRoot.locations || [];
const ops = JSON.parse(fs.readFileSync(P_OPS, "utf8"));
const nodes = JSON.parse(fs.readFileSync(P_NODES, "utf8")).nodes || [];
let sources = [];
try { sources = JSON.parse(fs.readFileSync(P_SOURCES, "utf8")).sources || []; } catch (e) { /* 来源表可选 */ }
const mapView = JSON.parse(fs.readFileSync(P_VIEW, "utf8"));
let riverRoot = { segments: [] };
try { riverRoot = JSON.parse(fs.readFileSync(P_RIVER, "utf8")); } catch (e) { /* 河道层可选 */ }
const relief = JSON.parse(fs.readFileSync(P_RELIEF, "utf8"));
const campaignData = JSON.parse(fs.readFileSync(P_CAMPAIGN, "utf8"));
const campaign = campaignData.routes || [];

const nodeTimes = {};
for (const n of nodes) nodeTimes[n.id] = Number(n.sandbox_time == null ? 10.0 : n.sandbox_time);

const initialNode = nodes.find(n => n.id === mapView.default_chapter) || nodes[0];
let state = {
  chapter_id: initialNode.id,
  time_key: mapView.chapter_cutoffs[initialNode.id],
  historical_cutoff: mapView.chapter_cutoffs[initialNode.id],
  time_sort: nodeTimes[initialNode.id],
  focus_location: initialNode.location_id,
  map_scope: "global",
  map_mode: "paper_2d",
  scene_mode: "research_room",
  learning_mode: "course",
  stage_revealed: false,
  campaign_review: false,
  course_completed: false,
  layers: ["terrain"],
  revision: 1,
};

const clients = new Set();
let studentStatus = null;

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
  try { ws.write(frame(JSON.stringify({ type: "state", state }))); } catch (e) {}
}

function isLoopback(req) {
  const ip = req.socket.remoteAddress || "";
  return ip === "127.0.0.1" || ip === "::1" || ip === "::ffff:127.0.0.1";
}
function authorized(req, url) {
  if (isLoopback(req)) return true;
  return url.searchParams.get("token") === TOKEN;
}

function parseFrames(sock, chunk) {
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
    else if (op === 9) { /* ping */ }
    else if (op === 1) {
      try {
        const msg = JSON.parse(data.toString("utf8"));
        if (msg && msg.type === "hello") sendState(sock);
        if (msg && msg.type === "student" && msg.status) {
          studentStatus = msg.status;
          broadcast({ type: "student", status: studentStatus });
        }
      } catch (e) {}
    }
  }
  sock._rest = buf;
}

function bboxForState(s) {
  const bb = mapView.node_span_km || {};
  const scope = s.map_scope || (s.focus_location ? "event" : "global");
  if (scope === "global") {
    const r = mapView.global_bbox || (locRoot.regions && locRoot.regions.global && locRoot.regions.global.bbox) || [104.6, 26.8, 107.3, 29.0];
    return { bbox: r, span_km: null, layer: "global" };
  }
  let lid = s.focus_location;
  if (!lid) {
    const n = nodes.find((x) => x.id === s.chapter_id);
    lid = n ? n.location_id : "gouba";
  }
  const loc = locations.find((x) => x.location_id === lid);
  if (!loc) return null;
  const span = Number(bb[s.chapter_id] || mapView.default_span_km || 70);
  const aspect = Number(mapView.aspect || 1.42);
  const lat = loc.latitude;
  const halfW = span / 2;
  const halfH = halfW / aspect;
  const kmLon = 111.320 * Math.cos((lat * Math.PI) / 180);
  const dLon = halfW / kmLon;
  const dLat = halfH / 111.133;
  return {
    bbox: [loc.longitude - dLon, lat - dLat, loc.longitude + dLon, lat + dLat],
    span_km: span,
    layer: "global",
  };
}

// Teacher review is local UI state. This endpoint only accepts course states.
function studentRevealed(chapter) {
  return !!studentStatus && ((Array.isArray(studentStatus.revealed_stages) && studentStatus.revealed_stages.includes(chapter)) ||
    (studentStatus.course_stage === chapter && studentStatus.stage_revealed === true) ||
    (chapter === mapView.meeting_chapter && studentStatus.gouba_revealed === true));
}
function teachingState(patch) {
  const next = { ...state, ...patch };
  // 90 周年切片是独立 8 章线，不复用 N1–N7 的章节/地点/图层门禁。
  if (next.scene_mode === "anniversary") {
    if (!/^A0[1-8]$/.test(String(next.chapter_id || ""))) throw new Error("unknown anniversary chapter");
    return { ...next,
      learning_mode: "course", campaign_review: false, course_completed: false,
      stage_revealed: false, historical_cutoff: "", time_key: "", time_sort: 0,
      map_scope: "global", map_mode: "paper_2d", layers: ["terrain"],
      focus_location: next.focus_location || "gouba" };
  }
  const chapter = nodes.find(n => n.id === next.chapter_id);
  if (!chapter) throw new Error("unknown chapter");
  if (!locations.some(l => l.location_id === next.focus_location)) throw new Error("unknown location");
  if (!["paper_2d", "terrain_3d"].includes(next.map_mode) || !["global", "event"].includes(next.map_scope) ||
      !["research_room", "meeting"].includes(next.scene_mode)) throw new Error("invalid view");
  if (next.scene_mode === "meeting" && next.chapter_id !== mapView.meeting_chapter) throw new Error("meeting chapter only");
  if (!Array.isArray(next.layers) || next.layers.some(x => !mapView.default_layers.includes(x))) throw new Error("invalid layers");
  if (typeof next.time_sort !== "number" || !Number.isFinite(next.time_sort)) throw new Error("invalid time");
  if (chapter.order > 4 && !studentRevealed(mapView.meeting_chapter)) {
    const error = new Error("请先在学生端完成苟坝判断并揭示，再发布后续阶段。"); error.status = 409; throw error;
  }
  const revealed = studentRevealed(chapter.id);
  const ceiling = revealed ? mapView.node_end_time[chapter.id] : nodeTimes[chapter.id];
  const cutoff = (revealed ? mapView.chapter_revealed_cutoffs : mapView.chapter_cutoffs)[chapter.id];
  return { ...next,
    learning_mode: "course", campaign_review: false, course_completed: false,
    stage_revealed: revealed, historical_cutoff: cutoff, time_key: cutoff,
    time_sort: Math.max(mapView.time_min, Math.min(next.time_sort, ceiling)),
    layers: mapView.early_chapters.includes(chapter.id) ? ["terrain"] : next.layers,
  };
}

const server = http.createServer((req, res) => {
  const u = new URL(req.url, "http://127.0.0.1");
  if (u.pathname === "/api/data") {
    res.writeHead(200, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
    res.end(JSON.stringify({
      locations,
      actions: ops.actions || [],
      routes: ops.schematic_routes || [],
      nodes,
      sources,
      node_times: nodeTimes,
      rivers: riverRoot.segments || [],
      campaign,
      campaign_data: campaignData,
      map_view: mapView,
      relief,
      bbox: bboxForState(state),
      state,
      student: studentStatus,
    }));
    return;
  }
  if (u.pathname === "/api/state" && req.method === "GET") {
    res.writeHead(200, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
    res.end(JSON.stringify(state));
    return;
  }
  if (u.pathname === "/api/state" && req.method === "POST") {
    if (!authorized(req, u)) {
      res.writeHead(403, { "content-type": "application/json" });
      res.end(JSON.stringify({ ok: false, error: "pairing" }));
      return;
    }
    let body = "";
    req.on("data", (c) => (body += c));
    req.on("end", () => {
      try {
        const patch = JSON.parse(body || "{}");
        const allowed = ["chapter_id", "time_sort", "focus_location", "map_scope", "map_mode", "scene_mode", "layers"];
        const filtered = {};
        for (const k of allowed) if (k in patch) filtered[k] = patch[k];
        state = teachingState(filtered);
        state.revision++;
        broadcast({ type: "state", state });
        res.writeHead(200, { "content-type": "application/json" });
        res.end(JSON.stringify({ ok: true, state }));
      } catch (e) {
        res.writeHead(e.status || 400, { "content-type": "application/json" }); res.end(JSON.stringify({ok:false,error:e.message}));
      }
    });
    return;
  }
  if (u.pathname === "/api/student" && req.method === "POST") {
    if (!authorized(req, u)) { res.writeHead(403); res.end("pairing"); return; }
    let body = "";
    req.on("data", (c) => (body += c));
    req.on("end", () => {
      try {
        studentStatus = JSON.parse(body || "{}");
        broadcast({ type: "student", status: studentStatus });
        res.writeHead(200, { "content-type": "application/json" });
        res.end(JSON.stringify({ ok: true }));
      } catch (e) { res.writeHead(400); res.end("bad json"); }
    });
    return;
  }
  if (u.pathname === "/api/student" && req.method === "GET") {
    res.writeHead(200, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
    res.end(JSON.stringify({ status: studentStatus }));
    return;
  }
  if (u.pathname === "/assets/global_relief.jpg") {
    try {
      res.writeHead(200, { "content-type": "image/jpeg", "cache-control": "max-age=3600" });
      res.end(fs.readFileSync(P_GLOBAL_IMG));
    } catch (e) { res.writeHead(404); res.end("missing image"); }
    return;
  }
  if (u.pathname === "/assets/zg_relief.jpg") {
    try {
      res.writeHead(200, { "content-type": "image/jpeg", "cache-control": "max-age=3600" });
      res.end(fs.readFileSync(P_ZG_IMG));
    } catch (e) { res.writeHead(404); res.end("missing image"); }
    return;
  }
  if (u.pathname === "/" || u.pathname === "/index.html") {
    const html = fs.readFileSync(P_INDEX);
    res.writeHead(200, { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" });
    res.end(html);
    return;
  }
  if (u.pathname === "/anniversary" || u.pathname === "/anniversary.html") {
    const html = fs.readFileSync(P_ANNIV);
    res.writeHead(200, { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" });
    res.end(html);
    return;
  }
  res.writeHead(404); res.end("not found");
});

server.on("upgrade", (req, socket) => {
  const u = new URL(req.url, "http://127.0.0.1");
  if (u.pathname !== "/ws" || !authorized(req, u)) {
    socket.write("HTTP/1.1 403 Forbidden\r\n\r\n"); socket.destroy(); return;
  }
  const key = req.headers["sec-websocket-key"];
  // RFC 6455 规定 Sec-WebSocket-Accept 是固定 GUID 拼接后的 SHA-1 摘要。
  // 这是协议握手校验，不是安全凭据；访问控制由回环判定/随机配对码承担。
  const accept = rfc6455Accept(key);
  socket.write(
    "HTTP/1.1 101 Switching Protocols\r\n" +
    "Upgrade: websocket\r\nConnection: Upgrade\r\n" +
    "Sec-WebSocket-Accept: " + accept + "\r\n\r\n");
  clients.add(socket);
  console.log("[teacher] ws client connected", clients.size);
  sendState(socket);
  if (studentStatus) {
    try { socket.write(frame(JSON.stringify({ type: "student", status: studentStatus }))); } catch (e) {}
  }
  socket.on("data", (c) => parseFrames(socket, c));
  socket.on("close", () => clients.delete(socket));
  socket.on("error", () => clients.delete(socket));
});

/* RFC 6455 握手摘要（协议固定算法，不是安全凭据） */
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
  const base = `http://127.0.0.1:${PORT}/?token=${encodeURIComponent(TOKEN)}`;
  console.log("[teacher] 教师控制台：", base);
  console.log("[teacher] 本次配对码（随机生成，仅本次运行有效）：", TOKEN);
  if (LAN) {
    console.log("[teacher] 局域网已开启；其他设备必须携带配对码：");
    for (const ip of lanIps()) console.log(`          http://${ip}:${PORT}/?token=${encodeURIComponent(TOKEN)}`);
  } else {
    console.log("[teacher] 仅本机访问（加 --lan 开启局域网）");
  }
  console.log("[teacher] 本机 Godot 学生端：ws://127.0.0.1:%d/ws（回环免配对）", PORT);
});