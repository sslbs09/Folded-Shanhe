#!/usr/bin/env node
/*
 * 《折叠的山河》教师教学会话服务（V16/V17 + 多主机 + 学生浏览器端）
 *
 * 职责：
 *   - 教师 2D/2.5D 战役地图页面（/）
 *   - 历史/地理数据（/api/data，读取包内 V09 JSON 与 hillshade manifest）
 *   - 教学语义状态（/api/state）+ WebSocket 广播给 Godot 学生端
 *   - 学生状态回传（/api/student）与教师页面展示
 *   - 多主机：Godot 本体用 hello{app,host,version} 登记，状态各记各的
 *   - 学生浏览器端（/s）：只读课堂内容 + 提交苟坝判断
 *
 * 用法：
 *   node tools/teacher/server.js [--port 8765] [--lan]
 *
 * 安全边界：
 *   - 默认只监听 127.0.0.1；--lan 必须显式开启。
 *   - 本机回环请求免配对；非回环请求必须携带本次启动生成的随机 token。
 *   - 不写死默认 token；token 只存在于进程内存与本机启动输出中。
 *   - 服务关闭不影响学生端（Godot 本地继续可用）。
 *
 * 2026-12-20 修复：
 *   - 苟坝门禁改为汇总全体学生端（Godot 主机 + 浏览器学生），不再只看“最后一个回传的学生”；
 *     纯 Godot 多主机课堂发布第 5—7 段不再固定 409。
 *   - 畸形请求行 / JSON null 请求体不再让服务进程退出（统一回 400）。
 *   - 端口被占用时给出明确提示，不再一闪而过。
 *   - 非回环访问教师控制台需带配对码，否则转到学生页；/api/data 同样受配对保护。
 *   - 二维码只在本次启动重画成功后才提供，避免投出过期二维码。
 *   - WebSocket 心跳与空闲超时，掉线主机不再长期显示“在线”。
 *   - 浏览器学生的苟坝判断与 Godot 主机任务 04 用同一提交门槛。
 */
const http = require("http");
const fs = require("fs");
const path = require("path");
const os = require("os");
const crypto = require("crypto");

const args = process.argv.slice(2);
function parseCliArgs(argv) {
  const out = { port: 8765, lan: false, edition: null, token: "", help: false };
  const validEditions = ["lecture", "maoxuan"];
  const requireVal = (flag, val) => {
    if (val === undefined || val === "" || val.startsWith("-")) {
      console.error("[X] 参数错误：" + flag + " 缺少取值。");
      process.exit(2);
    }
    return val;
  };
  for (let i = 0; i < argv.length; i++) {
    const a = String(argv[i] || "");
    if (a === "--help" || a === "-h") { out.help = true; continue; }
    if (a === "--lan") { out.lan = true; continue; }
    let key = a, val, hasEq = false;
    const eq = a.indexOf("=");
    if (a.startsWith("--") && eq > 2) { key = a.slice(0, eq); val = a.slice(eq + 1); hasEq = true; }
    if (key === "--port") {
      const raw = hasEq ? requireVal("--port", val) : requireVal("--port", argv[++i]);
      if (!/^\d+$/.test(raw)) {
        console.error("[X] 参数错误：--port 必须是 1—65535 之间的整数，收到：" + raw);
        process.exit(2);
      }
      const n = parseInt(raw, 10);
      if (n < 1 || n > 65535) {
        console.error("[X] 参数错误：--port 必须在 1—65535 之间，收到：" + raw);
        process.exit(2);
      }
      out.port = n;
      continue;
    }
    if (key === "--edition") {
      const raw = (hasEq ? requireVal("--edition", val) : requireVal("--edition", argv[++i])).trim().toLowerCase();
      if (!validEditions.includes(raw)) {
        console.error("[X] 参数错误：--edition 只支持 lecture（正常讲座版）或 maoxuan（毛选讲课版），收到：" + raw);
        process.exit(2);
      }
      out.edition = raw;
      continue;
    }
    if (key === "--token") {
      out.token = hasEq ? requireVal("--token", val) : requireVal("--token", argv[++i]);
      continue;
    }
    console.error("[X] 未知参数：" + a);
    console.error("    用法：node tools/teacher/server.js [--edition lecture|maoxuan] [--port 8765] [--lan] [--token 配对码]");
    process.exit(2);
  }
  return out;
}
const CLI = parseCliArgs(args);
if (CLI.help) {
  console.log("用法：node tools/teacher/server.js [--edition lecture|maoxuan] [--port 8765] [--lan] [--token 配对码]");
  process.exit(0);
}
const PORT = CLI.port;
const LAN = CLI.lan;
// 双版本：lecture=正常讲座版（默认）；maoxuan=毛选讲课版。可由启动参数、环境变量或页面 ?edition= 预览覆盖。
function normalizeEdition(v) {
  return String(v || "").trim().toLowerCase() === "maoxuan" ? "maoxuan" : "lecture";
}
function parseEditionParam(v) {
  const s = String(v || "").trim().toLowerCase();
  return (s === "lecture" || s === "maoxuan") ? s : null;
}
const ENV_EDITION = parseEditionParam(process.env.SHANHE_EDITION);
const EDITION = CLI.edition || ENV_EDITION || "lecture";
function resolveEdition(u, body) {
  const fromQuery = u && u.searchParams ? parseEditionParam(u.searchParams.get("edition")) : null;
  const fromBody = body && typeof body === "object" ? parseEditionParam(body.edition) : null;
  return fromQuery || fromBody || EDITION;
}
function applyEditionAttr(html, ed) {
  const e = normalizeEdition(ed);
  return html.replace(/<html([^>]*)>/i, function (m, attrs) {
    return '<html' + String(attrs || '').replace(/\sdata-edition="[^"]*"/g, '') + ' data-edition="' + e + '">';
  });
}
// 每次启动生成随机配对码；也可由环境变量提供（不写入源码）
const TOKEN = process.env.SHANHE_TEACHER_TOKEN || CLI.token || crypto.randomBytes(12).toString("base64url");
const ROOT = path.resolve(__dirname, "../..");

// 固定文件字面量（不接受请求路径拼接）
const P_LOC = path.join(ROOT, "data", "prototype", "locations_v09.json");
const P_OPS = path.join(ROOT, "data", "prototype", "ops_v09.json");
const P_NODES = path.join(ROOT, "data", "experience", "timeline_nodes.json");
const P_LECTURE_NODES = path.join(ROOT, "data", "editions", "lecture", "timeline_nodes.json");
const P_SOURCES = path.join(ROOT, "data", "history", "sources.json");
const P_VIEW = path.join(ROOT, "data", "experience", "map_view.json");
const P_RIVER = path.join(ROOT, "data", "terrain_real", "chishui_river_layer.json");
const P_CAMPAIGN = path.join(ROOT, "data", "prototype", "campaign_routes_1935.json");
const P_PROVINCES = path.join(ROOT, "data", "prototype", "provinces_plan.json");
const P_RELIEF = path.join(ROOT, "data", "terrain_real", "hillshade", "manifest.json");
const P_GLOBAL_IMG = path.join(ROOT, "data", "terrain_real", "hillshade", "global_relief.jpg");
const P_ZG_IMG = path.join(ROOT, "data", "terrain_real", "hillshade", "zg_relief.jpg");
const P_INDEX = path.join(__dirname, "index.html");
const P_STUDENT = path.join(__dirname, "student.html");
const P_QR = path.join(__dirname, "student-qr.png");
const P_QR_PY = path.join(__dirname, "make_qr.py");
const P_GUIDE_DIR = path.join(__dirname, "guide");
const P_TERRAIN_GLB = path.join(ROOT, "assets", "terrain", "shanhe_terrain.glb");
const P_LECTURE = path.join(ROOT, "data", "editions", "maoxuan", "lectures.json");
const P_LECTURE_COPY_FILE = path.join(ROOT, "data", "copy_overrides", "maoxuan_lectures.json");
const MAOXUAN = EDITION === "maoxuan";

// 数据文件路径全部是编译期常量；不接受请求参数拼路径。
const locRoot = JSON.parse(fs.readFileSync(P_LOC, "utf8"));
const locations = locRoot.locations || [];
const ops = JSON.parse(fs.readFileSync(P_OPS, "utf8"));
const nodesPath = fs.existsSync(P_LECTURE_NODES) ? P_LECTURE_NODES : P_NODES;
const nodes = JSON.parse(fs.readFileSync(nodesPath, "utf8")).nodes || [];
let sources = [];
try { sources = JSON.parse(fs.readFileSync(P_SOURCES, "utf8")).sources || []; } catch (e) { /* 来源表可选 */ }
const mapView = JSON.parse(fs.readFileSync(P_VIEW, "utf8"));
let riverRoot = { segments: [] };
try { riverRoot = JSON.parse(fs.readFileSync(P_RIVER, "utf8")); } catch (e) { /* 河道层可选 */ }
const relief = JSON.parse(fs.readFileSync(P_RELIEF, "utf8"));
const campaignData = JSON.parse(fs.readFileSync(P_CAMPAIGN, "utf8"));
const campaign = campaignData.routes || [];
let provinces = [];
let provincesBBox = null;
try {
  const pr = JSON.parse(fs.readFileSync(P_PROVINCES, "utf8"));
  provinces = pr.provinces || [];
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
  for (const p of provinces) {
    for (const line of p.polylines || []) {
      for (const pt of line) {
        if (!Array.isArray(pt) || pt.length < 2) continue;
        x0 = Math.min(x0, Number(pt[0])); x1 = Math.max(x1, Number(pt[0]));
        y0 = Math.min(y0, Number(pt[1])); y1 = Math.max(y1, Number(pt[1]));
      }
    }
  }
  if (isFinite(x0) && isFinite(x1) && x1 > x0 && y1 > y0) {
    /* 留一点边距，让省界与省名不贴画布边 */
    const padX = 0.16, padY = 0.16;
    provincesBBox = [x0 - padX, y0 - padY, x1 + padX, y1 + padY];
  }
} catch (e) { /* 省界层可选；缺失时退回地形晕渲范围 */ }

/* ---------- 教师端文案编辑：按版本独立加载并落盘覆盖，不改原始默认稿 ---------- */
const P_COPY_DIR = path.join(ROOT, "data", "copy_overrides");
function copyFileFor(ed) {
  return path.join(P_COPY_DIR, normalizeEdition(ed) + ".json");
}
const COPY_STRING_FIELDS = { title: 80, date_label: 80, summary: 600, question: 400, next_hint: 400, note: 600 };
const COPY_ARRAY_FIELDS = ["background", "known", "unknown", "observe", "later"];
const COPY_ALL_FIELDS = Object.keys(COPY_STRING_FIELDS).concat(COPY_ARRAY_FIELDS);
const copyDefaults = JSON.parse(JSON.stringify(nodes));
const copyOverridesByEd = { lecture: {}, maoxuan: {} };
for (const ed of ["lecture", "maoxuan"]) {
  try {
    const fp = copyFileFor(ed);
    if (fs.existsSync(fp)) {
      const j = JSON.parse(fs.readFileSync(fp, "utf8"));
      if (j && typeof j === "object" && !Array.isArray(j)) copyOverridesByEd[ed] = j;
    }
  } catch (e) { console.log("[teacher] 文案覆盖文件无效（" + ed + "），已忽略:", e.message); }
}

function copyFieldsOf(n) {
  const out = {};
  for (const k of COPY_ALL_FIELDS) {
    const v = n[k];
    out[k] = Array.isArray(v) ? v.slice() : (v == null ? "" : String(v));
  }
  return out;
}
function applyNodeCopy(n, ov) {
  if (!n || !ov) return;
  for (const k of Object.keys(COPY_STRING_FIELDS)) {
    if (typeof ov[k] === "string") n[k] = ov[k];
  }
  for (const k of COPY_ARRAY_FIELDS) {
    if (Array.isArray(ov[k])) n[k] = ov[k].slice();
  }
}
const nodesByEd = {
  lecture: JSON.parse(JSON.stringify(copyDefaults)),
  maoxuan: JSON.parse(JSON.stringify(copyDefaults)),
};
function applyAllCopy(ed) {
  const targetEd = normalizeEdition(ed || EDITION);
  const list = nodesByEd[targetEd];
  const ovMap = copyOverridesByEd[targetEd] || {};
  for (const n of list) {
    const base = copyDefaults.find(x => x.id === n.id);
    if (base) for (const k of COPY_ALL_FIELDS) n[k] = Array.isArray(base[k]) ? base[k].slice() : base[k];
    if (ovMap[n.id]) applyNodeCopy(n, ovMap[n.id]);
  }
  if (targetEd === EDITION) {
    for (let i = 0; i < nodes.length; i++) {
      const src = list[i];
      if (!src) continue;
      for (const k of COPY_ALL_FIELDS) nodes[i][k] = Array.isArray(src[k]) ? src[k].slice() : src[k];
    }
  }
}
function nodesForEdition(ed) {
  return nodesByEd[normalizeEdition(ed || EDITION)];
}
function saveCopyOverrides(ed) {
  const targetEd = normalizeEdition(ed || EDITION);
  const ovMap = copyOverridesByEd[targetEd] || {};
  const fp = copyFileFor(targetEd);
  if (Object.keys(ovMap).length) {
    fs.mkdirSync(P_COPY_DIR, { recursive: true });
    fs.writeFileSync(fp, JSON.stringify(ovMap, null, 2) + "\n", "utf8");
  } else {
    try { fs.unlinkSync(fp); } catch (e) {}
  }
}
function sanitizeCopyPatch(src) {
  const patch = {};
  if (!src || typeof src !== "object") throw new Error("没有可保存的内容");
  for (const k of Object.keys(COPY_STRING_FIELDS)) {
    if (!(k in src)) continue;
    if (typeof src[k] !== "string") throw new Error("字段格式不对：" + k);
    const v = src[k].replace(/\r\n/g, "\n").trim();
    if (v.length > COPY_STRING_FIELDS[k]) throw new Error("内容太长（最多 " + COPY_STRING_FIELDS[k] + " 字）：" + k);
    patch[k] = v;
  }
  if ("title" in patch && !patch.title) throw new Error("阶段标题不能为空");
  for (const k of COPY_ARRAY_FIELDS) {
    if (!(k in src)) continue;
    let arr = src[k];
    if (typeof arr === "string") arr = arr.split(/\r?\n/);
    if (!Array.isArray(arr)) throw new Error("字段格式不对：" + k);
    const clean = arr.map(x => String(x == null ? "" : x).trim()).filter(Boolean);
    if (clean.length > 40) throw new Error("条目太多（最多 40 条）：" + k);
    for (const s of clean) if (s.length > 1200) throw new Error("单条内容太长（最多 1200 字）：" + k);
    patch[k] = clean;
  }
  if (!Object.keys(patch).length) throw new Error("没有可保存的字段");
  return patch;
}
applyAllCopy("lecture");
applyAllCopy("maoxuan");

/* ---------- 毛选讲课版：七讲讲读数据（独立于讲座版；可被教师讲读文案编辑覆盖） ---------- */
let lectureDefaults = [], lectures = [];
try {
  if (fs.existsSync(P_LECTURE)) {
    const j = JSON.parse(fs.readFileSync(P_LECTURE, "utf8"));
    lectureDefaults = Array.isArray(j.lectures) ? JSON.parse(JSON.stringify(j.lectures)) : [];
    lectures = JSON.parse(JSON.stringify(lectureDefaults));
  }
} catch (e) { console.log("[teacher] 七讲数据无效，已忽略:", e.message); }
let lectureOverrides = {};
try {
  if (fs.existsSync(P_LECTURE_COPY_FILE)) {
    const j = JSON.parse(fs.readFileSync(P_LECTURE_COPY_FILE, "utf8"));
    if (j && typeof j === "object" && !Array.isArray(j)) lectureOverrides = j;
  }
} catch (e) { console.log("[teacher] 讲读文案覆盖文件无效，已忽略:", e.message); }
function lectureByNode(nodeId) {
  for (const l of lectures) if (l.node_id === nodeId) return l;
  return null;
}
function lectureFieldsOf(l) {
  if (!l) return null;
  return {
    id: l.id, node_id: l.node_id, order: l.order, title: l.title, short: l.short,
    book: l.book, book_note: l.book_note, excerpt: (l.excerpt || []).slice(),
    questions: (l.questions || []).slice(),
    ann_prompt: (l.annotation && l.annotation.prompt) || "",
    ann_min: (l.annotation && l.annotation.min_len) || 12,
    ann_placeholder: (l.annotation && l.annotation.placeholder) || "",
    points: (l.points || []).slice(), anchors: (l.anchors || []).slice(),
    board_book: (l.board && l.board.book) || "",
    board_outline: ((l.board && l.board.outline) || []).slice(),
    board_keywords: ((l.board && l.board.keywords) || []).slice(),
    board_tip: (l.board && l.board.tip) || "",
  };
}
const LECTURE_STR_FIELDS = { title: 120, short: 40, book: 160, book_note: 600, ann_prompt: 600, ann_placeholder: 200, board_book: 160, board_tip: 600 };
const LECTURE_ARR_FIELDS = { excerpt: 8, questions: 8, points: 8, anchors: 12, board_outline: 10, board_keywords: 16 };
function sanitizeLecturePatch(src) {
  const patch = {};
  if (!src || typeof src !== "object") throw new Error("没有可保存的讲读文案");
  for (const k of Object.keys(LECTURE_STR_FIELDS)) {
    if (!(k in src)) continue;
    const v = String(src[k] == null ? "" : src[k]).replace(/\r\n/g, "\n").trim();
    if (v.length > LECTURE_STR_FIELDS[k]) throw new Error("内容太长（最多 " + LECTURE_STR_FIELDS[k] + " 字）：" + k);
    patch[k] = v;
  }
  if ("title" in patch && !patch.title) throw new Error("讲题不能为空");
  for (const k of Object.keys(LECTURE_ARR_FIELDS)) {
    if (!(k in src)) continue;
    let arr = src[k];
    if (typeof arr === "string") arr = arr.split(/\r?\n/);
    if (!Array.isArray(arr)) throw new Error("字段格式不对：" + k);
    const clean = arr.map(x => String(x == null ? "" : x).trim()).filter(Boolean);
    if (clean.length > LECTURE_ARR_FIELDS[k]) throw new Error("条目太多（最多 " + LECTURE_ARR_FIELDS[k] + " 条）：" + k);
    for (const s of clean) if (s.length > 1600) throw new Error("单条内容太长（最多 1600 字）：" + k);
    patch[k] = clean;
  }
  if ("ann_min" in src) {
    const n = parseInt(src.ann_min, 10);
    if (!isFinite(n) || n < 4 || n > 200) throw new Error("批注最少字数应在 4—200 之间");
    patch.ann_min = n;
  }
  if (!Object.keys(patch).length) throw new Error("没有可保存的字段");
  return patch;
}
function applyLectureFields(l, patch) {
  for (const k of Object.keys(LECTURE_STR_FIELDS)) if (k in patch) l[k] = patch[k];
  for (const k of Object.keys(LECTURE_ARR_FIELDS)) if (k in patch) l[k] = patch[k].slice();
  if ("ann_min" in patch) l.annotation.min_len = patch.ann_min;
  if ("ann_prompt" in patch) l.annotation.prompt = patch.ann_prompt;
  if ("ann_placeholder" in patch) l.annotation.placeholder = patch.ann_placeholder;
  l.board = l.board || {};
  if ("board_book" in patch) l.board.book = patch.board_book;
  if ("board_outline" in patch) l.board.outline = patch.board_outline.slice();
  if ("board_keywords" in patch) l.board.keywords = patch.board_keywords.slice();
  if ("board_tip" in patch) l.board.tip = patch.board_tip;
}
function applyLectureCopy() {
  for (const l of lectures) {
    const base = lectureDefaults.find(x => x.id === l.id);
    if (base) {
      const fresh = JSON.parse(JSON.stringify(base));
      Object.keys(fresh).forEach(k => { l[k] = fresh[k]; });
    }
    const ov = lectureOverrides[l.id];
    if (ov) applyLectureFields(l, ov);
  }
}
function saveLectureOverrides() {
  fs.mkdirSync(P_COPY_DIR, { recursive: true });
  fs.writeFileSync(P_LECTURE_COPY_FILE, JSON.stringify(lectureOverrides, null, 2) + "\n", "utf8");
}
applyLectureCopy();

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
  revealed_lectures: [],
  revision: 1,
};

const clients = new Set();
const studentClients = new Set();
/* 多主机：/ws 上带 hello{app:"shanhe",host} 的 Godot 本体 → {name,ip,since,version,status} */
const hostClients = new Map();
let studentStatus = null;
/* 学生名册：sid -> {sid,name,focus_id,answered:{chapter:true},choice,reason,last} */
const roster = new Map();
/* 二维码：只有本次启动重画成功才提供（包里不留旧码） */
let qrReady = false;
let lastDenyLog = 0;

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
/* WebSocket 控制帧：ping(0x9) / pong(0xA)，空载荷 */
function controlFrame(op) { return Buffer.from([0x80 | op, 0x00]); }
function safeWrite(sock, buf) {
  try { if (sock.writable) sock.write(buf); return true; } catch (e) { return false; }
}
function broadcast(obj) {
  const buf = frame(JSON.stringify(obj));
  const onlyForConsoles = obj && obj.type !== "state"; // Godot 主机只关心 state，其余消息只发给教师控制台
  for (const s of clients) {
    if (onlyForConsoles && hostClients.has(s)) continue;
    safeWrite(s, buf);
  }
  if (obj && obj.type === "state") {
    for (const s of studentClients) safeWrite(s, buf);
  }
}
function sendState(ws) {
  safeWrite(ws, frame(JSON.stringify({ type: "state", state })));
}
/* 在线 Godot 主机（只算还挂在 clients 里的 /ws 连接）；状态各自独立，不互相覆盖 */
function hostList() {
  const out = [];
  for (const [sock, h] of hostClients) {
    if (!clients.has(sock)) continue;
    out.push({ name: h.name, ip: h.ip, since: h.since, version: h.version, status: h.status });
  }
  out.sort((a, b) => a.since - b.since);
  return out;
}
function broadcastHosts() {
  const buf = frame(JSON.stringify({ type: "hosts", hosts: hostList() }));
  for (const s of clients) {
    if (hostClients.has(s)) continue; // 主机不需要主机表
    safeWrite(s, buf);
  }
}
function dropClient(sock) {
  const wasHost = hostClients.delete(sock);
  clients.delete(sock);
  if (wasHost) { broadcastHosts(); broadcastGate(); }
}

function isLoopback(req) {
  const ip = req.socket.remoteAddress || "";
  return ip === "127.0.0.1" || ip === "::1" || ip === "::ffff:127.0.0.1";
}
function authorized(req, url) {
  if (isLoopback(req)) return true;
  return url.searchParams.get("token") === TOKEN;
}
/* 被拒绝的连接只做限速日志：让教师分得清“主机没开”和“配对码不对” */
function logDenied(what) {
  const now = Date.now();
  if (now - lastDenyLog < 5000) return;
  lastDenyLog = now;
  console.log("[teacher] 拒绝了一次未配对的" + what + "（配对码缺失或已更新；服务每次重启配对码都会变）");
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
    else if (op === 9) { safeWrite(sock, controlFrame(0xA)); } // ping → pong
    else if (op === 1) {
      try {
        const msg = JSON.parse(data.toString("utf8"));
        if (msg && msg.type === "hello") {
          if (!studentClients.has(sock) && (msg.app === "shanhe" || msg.host) && !hostClients.has(sock)) {
            const name = String(msg.host || "").trim().slice(0, 40) || "godot-host";
            const ip = sock._ip || "";
            // 同名同 IP 的旧连接（如主机闪断重连、旧半开连接尚未到 75s 超时）：统一替换为新连接，避免主机表重复计数
            for (const [oldSock, old] of hostClients) {
              if (oldSock !== sock && old.name === name && old.ip === ip) {
                hostClients.delete(oldSock);
                clients.delete(oldSock);
                try { oldSock.destroy(); } catch (e) {}
              }
            }
            hostClients.set(sock, {
              name, ip, since: Date.now(),
              version: String(msg.version || "").slice(0, 20), status: null,
            });
            console.log("[teacher] godot host connected:", name, ip, "(online=" + hostList().length + ")");
            broadcastHosts();
            broadcastGate();
          }
          sendState(sock);
        }
        if (msg && msg.type === "student" && msg.status && !studentClients.has(sock)) {
          if (hostClients.has(sock)) {
            /* 多主机：各自记状态，教师端主机表分别显示 */
            hostClients.get(sock).status = msg.status;
            broadcastHosts();
            broadcastGate();
          } else {
            studentStatus = msg.status;
            broadcast({ type: "student", status: studentStatus });
            broadcastGate();
          }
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

/* ============================================================
 * 苟坝门禁：汇总“全体学生端”的揭示情况
 *   - Godot 主机：任一主机回传 gouba_revealed / revealed_stages / 当前章已揭示；
 *   - 浏览器学生：任一学生已提交苟坝判断（沿用“一人作答即解锁”的既有口径）；
 *   - 教师控制台手动回传（/api/student）仍按原逻辑计入。
 * 修复前这里只读一个全局 studentStatus：多主机的主机回传不进这个变量，
 * 纯 Godot 课堂发布第 5—7 段会一直 409；浏览器学生则是“最后一个拉数据的人”说了算。
 * ============================================================ */
function gateInfo() {
  const meeting = mapView.meeting_chapter;
  const revealed = new Set();
  const hosts = hostList();
  let hostsReported = 0;
  let hostsRevealed = 0;
  const pendingHosts = [];
  for (const h of hosts) {
    const s = h.status;
    let hit = false;
    if (s) {
      hostsReported++;
      if (Array.isArray(s.revealed_stages)) {
        for (const c of s.revealed_stages) revealed.add(String(c));
        if (s.revealed_stages.includes(meeting)) hit = true;
      }
      if (s.course_stage && s.stage_revealed === true) revealed.add(String(s.course_stage));
      if (s.gouba_revealed === true) { revealed.add(meeting); hit = true; }
    }
    if (hit) hostsRevealed++;
    else pendingHosts.push(h.name || h.ip || "未命名主机");
  }
  let studentsAnswered = 0;
  let studentsGouba = 0;
  for (const rec of roster.values()) {
    const ans = Object.keys(rec.answered || {});
    if (ans.length) studentsAnswered++;
    if (rec.answered[meeting]) { studentsGouba++; revealed.add(meeting); }
    for (const c of ans) revealed.add(c);
  }
  // 教师控制台手动回传 / 单台回环学生端（/api/student）
  const single = studentStatus;
  if (single) {
    if (Array.isArray(single.revealed_stages)) for (const c of single.revealed_stages) revealed.add(String(c));
    if (single.course_stage && single.stage_revealed === true) revealed.add(String(single.course_stage));
    if (single.gouba_revealed === true) revealed.add(meeting);
  }
  return {
    meeting,
    revealed_stages: Array.from(revealed),
    gouba_revealed: revealed.has(meeting),
    hosts: hosts.length,
    hosts_reported: hostsReported,
    hosts_revealed: hostsRevealed,
    pending_hosts: pendingHosts,
    students: roster.size,
    students_answered: studentsAnswered,
    students_gouba: studentsGouba,
  };
}
let _lastGateSig = "";
/* 门禁/揭示状态变化后，把服务端 state 的派生字段（stage_revealed、cutoff、时间上限）同步到最新，
 * 否则教师端预览的 mapAccess 结果会与 serverState 不一致，被误判成“未发布草稿”而不再跟随课堂发布。 */
function syncStateDerived() {
  let next;
  try { next = teachingState({}); } catch (e) { return false; }
  const a = JSON.stringify([state.stage_revealed, state.historical_cutoff, state.time_key, state.time_sort, state.layers]);
  const b = JSON.stringify([next.stage_revealed, next.historical_cutoff, next.time_key, next.time_sort, next.layers]);
  if (a === b) return false;
  state = next;
  state.revision++;
  broadcast({ type: "state", state });
  return true;
}
function broadcastGate() {
  const gate = gateInfo();
  const sig = JSON.stringify([gate.revealed_stages, gate.hosts, gate.hosts_revealed, gate.students, gate.students_gouba]);
  if (sig === _lastGateSig) return;
  _lastGateSig = sig;
  syncStateDerived();
  broadcast({ type: "gate", gate });
}
function gateSummary(gate) {
  const parts = [];
  if (gate.hosts) {
    let htxt = "Godot 主机已揭示 " + gate.hosts_revealed + "/" + gate.hosts + " 台";
    if (Array.isArray(gate.pending_hosts) && gate.pending_hosts.length) {
      const shown = gate.pending_hosts.slice(0, 6).join("、") + (gate.pending_hosts.length > 6 ? " 等" : "");
      htxt += "；待揭示主机：" + shown;
    }
    parts.push(htxt);
  }
  if (gate.students) parts.push("浏览器学生已提交 " + gate.students_gouba + "/" + gate.students + " 人");
  return parts.length ? "（" + parts.join("，") + "）" : "（还没有学生端回传）";
}
function studentRevealed(chapter) {
  return gateInfo().revealed_stages.includes(chapter);
}
function teachingState(patch) {
  const next = { ...state, ...patch };
  const chapter = nodes.find(n => n.id === next.chapter_id);
  if (!chapter) throw new Error("unknown chapter");
  if (!locations.some(l => l.location_id === next.focus_location)) throw new Error("unknown location");
  if (!["paper_2d", "terrain_3d"].includes(next.map_mode) || !["global", "event"].includes(next.map_scope) ||
      !["research_room", "meeting"].includes(next.scene_mode)) throw new Error("invalid view");
  if (next.scene_mode === "meeting" && next.chapter_id !== mapView.meeting_chapter) throw new Error("meeting chapter only");
  if (!Array.isArray(next.layers) || next.layers.some(x => !mapView.default_layers.includes(x))) throw new Error("invalid layers");
  if (typeof next.time_sort !== "number" || !Number.isFinite(next.time_sort)) throw new Error("invalid time");
  if (chapter.order > 4 && !studentRevealed(mapView.meeting_chapter)) {
    const error = new Error("请先在学生端完成苟坝判断并揭示，再发布后续阶段。" + gateSummary(gateInfo()));
    error.status = 409; throw error;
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

/* ============================================================
 * 学生浏览器端（/s）
 * 只下发“此刻可看”的内容：未解锁的章节没有正文，未揭示的“后来”不下发。
 * 学生端可读 /api/st/data，可提交判断 /api/st/status；教师端接口仍受配对码保护。
 * ============================================================ */
const ASK_MEETING = {
  q: "打鼓新场，打不打？",
  options: ["打", "不打", "说不准"],
  placeholder: "写法提示：理由至少写两点，要提到时间和援军（红军什么时候能到、增援什么时候能到）；可引用 GX 编号。至少 8 个字。",
};
/* 判断提交门槛（与 Godot 主机任务 04 相同）：只写“我觉得能打／不能打”不算完成；
 * 理由至少两条；要提到时间和援军。只看理由文本是否齐备，不判定立场对错。返回空串表示可提交。 */
function judgmentProblem(text) {
  const t = String(text || "").trim();
  if (/^(我)?(觉得|认为|主张|判断)?(能打|不能打|可以打|不可以打|应该打|不应该打|要打|不打|赞成|反对|支持)?(进攻)?(打鼓新场|新场)?[。！!，,、\s]*$/.test(t)) {
    return "只写“我觉得能打”或“我觉得不能打”不算完成：请写出理由。";
  }
  let body = t;
  const stanceWords = ["我觉得", "我认为", "我主张", "我判断", "赞成进攻", "反对进攻", "支持进攻",
    "能打", "不能打", "可以打", "应该打", "要打", "不打", "打鼓新场", "新场"];
  for (const w of stanceWords) body = body.split(w).join("");
  const points = body.split(/[，,。；;！!？?\n①②③④]/).filter((s) => s.trim().length >= 4).length;
  if (points < 2) return "理由只有一条：至少写两条，用“；”或换行分开。";
  if (!/十二|12\s*[日号]|\d{1,2}\s*[日号]|凌晨|深夜|当夜|当晚|次日|第二天|一早|天亮|白天|时间|赶到|先到|才到|来不及|路程|行程|集中/.test(t)) {
    return "还没写到时间：红军主力什么时候能到？滇军鲁旅什么时候能到新场？";
  }
  if (!/援军|增援|支援|跟进|鲁旅|安龚|两旅|孙渡|吴奇伟|周浑元|川军|滇军|中央军|合围|侧击|会合|各路|周围/.test(t)) {
    return "还没写到援军：如滇军鲁旅、安龚两旅，或周围还有哪些敌军。";
  }
  return "";
}

function chapterById(id) { return nodes.find((n) => n.id === id) || null; }
function classNode() { return chapterById(state.chapter_id) || nodes[0]; }
function focusSafe(id, fallback) {
  const n = chapterById(String(id || ""));
  const cur = classNode();
  if (!n) {
    const f = chapterById(String(fallback || ""));
    return f ? f.id : cur.id;
  }
  return n.order <= cur.order ? n.id : cur.id;
}
function recOf(sid) { return roster.get(sid) || null; }

function chapterDoneFor(rec, n) {
  if (!rec) return false;
  if (rec.answered && rec.answered[n.id]) return true;
  if (rec.annotations && rec.annotations[n.id]) return true;
  if (n.order < classNode().order) return true;
  return n.id === state.chapter_id && studentRevealed(n.id);
}

function publicLecture(n, rec, ed) {
  const isMaoxuan = normalizeEdition(ed || EDITION) === "maoxuan";
  const l = isMaoxuan ? lectureByNode(n.id) : null;
  if (!l) return null;
  const revealed = Array.isArray(state.revealed_lectures) && state.revealed_lectures.indexOf(n.id) >= 0;
  const mine = rec && rec.annotations && rec.annotations[n.id];
  const out = {
    id: l.id, order: l.order, title: l.title, short: l.short,
    book: l.book, book_note: l.book_note, excerpt: (l.excerpt || []).slice(),
    questions: (l.questions || []).slice(), annotation: l.annotation || {},
    anchors: (l.anchors || []).slice(),
    judgment: !!l.judgment, revealed: revealed,
    my_note: mine ? (mine.text || "") : "",
  };
  if (revealed) out.points = (l.points || []).slice();
  return out;
}

function studentChapter(n, rec, focusId, ed) {
  const isMaoxuan = normalizeEdition(ed || EDITION) === "maoxuan";
  const cur = classNode();
  const locked = n.order > cur.order;
  const done = chapterDoneFor(rec, n);
  // 未解锁章节只回序号与“已解锁/已完成”，标题、日期、正文都不下发，避免提前看到
  const base = {
    id: n.id, order: n.order, locked, done,
  };
  if (locked) return base;
  const lec = isMaoxuan ? lectureByNode(n.id) : null;
  const out = Object.assign({}, base, {
    title: lec ? lec.title : n.title, date_label: n.date_label,
    location_id: n.location_id,
    mode: n.mode, summary: n.summary, background: n.background || [],
    question: isMaoxuan ? "" : (n.question || ""), known: n.known || [], unknown: n.unknown || [],
    observe: n.observe || [], refs: n.refs || [], next_hint: n.next_hint || "",
    source_quotes: n.source_quotes || [],
  });
  if (lec) {
    out.stage_title = n.title;
    out.lecture = publicLecture(n, rec, ed);
    out.lecture_submitted = !!(rec && ((rec.annotations && rec.annotations[n.id]) || (rec.answered && rec.answered[n.id])));
    out.lecture_revealed = !!(out.lecture && out.lecture.revealed);
  }
  if (done) {
    out.later = n.later || [];
    out.later_quotes = n.later_quotes || [];
  }
  const answered = !!(rec && rec.answered && rec.answered[n.id]);
  if (n.id === focusId && n.id === state.chapter_id && n.id === mapView.meeting_chapter && !answered) {
    out.ask = ASK_MEETING;
  }
  return out;
}

function buildStudentPayload(focusId, sid, ed) {
  const effectiveEd = normalizeEdition(ed || EDITION);
  const edNodes = nodesForEdition(effectiveEd);
  const cur = edNodes.find((n) => n.id === state.chapter_id) || edNodes[0];
  let focus = edNodes.find((n) => n.id === focusId) || cur;
  if (focus.order > cur.order) focus = cur;
  const rec = recOf(sid);
  const cutoff = (focus.order < cur.order ? mapView.chapter_cutoffs[focus.id] : state.historical_cutoff);
  // 所有章节常显全部四渡路线（包含 C2 分段 segments），不按阶段隐藏
  const routes = campaign.map((r) => ({
    id: r.id, order: r.order, title: r.title, date_label: r.date_label,
    direction_label: r.direction_label || "",
    crossings: Array.isArray(r.crossings) ? r.crossings.slice() : [],
    points: Array.isArray(r.points) ? r.points : [],
    segments: Array.isArray(r.segments) ? r.segments : [],
  }));
  const done = chapterDoneFor(rec, focus);
  return {
    edition: effectiveEd,
    state: {
      chapter_id: state.chapter_id, revision: state.revision,
      historical_cutoff: cutoff, map_scope: state.map_scope,
      stage_revealed: done, scene_mode: state.scene_mode,
    },
    focus_id: focus.id,
    revealed: done,
    chapters: edNodes.map((n) => studentChapter(n, rec, focus.id, effectiveEd)),
    locations: locations.map((l) => ({
      location_id: l.location_id, historical_name: l.historical_name,
      modern_name: l.modern_name, longitude: l.longitude, latitude: l.latitude,
    })),
    rivers: riverRoot.segments || [],
    provinces,
    provinces_bbox: provincesBBox,
    routes,
    relief: { layers: (relief.layers || []).map((l) => ({ id: l.id, bbox: l.bbox })) },
    view: {
      aspect: mapView.aspect, global_bbox: mapView.global_bbox,
      node_span_km: mapView.node_span_km, default_span_km: mapView.default_span_km,
    },
  };
}

/* announce=false：只是拉数据/翻看，登记名册但不改写“学生状态”卡，也不触发门禁变化 */
function upsertStudent(sid, patch, announce) {
  const rec = roster.get(sid) || { sid, name: "", answered: {}, annotations: {}, focus_id: null, last: 0 };
  if (!rec.annotations) rec.annotations = {};
  if (patch && patch.name && String(patch.name).trim()) rec.name = String(patch.name).trim().slice(0, 24);
  if (patch && patch.focus_id && chapterById(patch.focus_id)) rec.focus_id = patch.focus_id;
  if (patch && patch.answer) {
    rec.answered[patch.answer.chapter] = true;
    rec.choice = patch.answer.choice;
    rec.reason = patch.answer.reason;
    rec.annotations[patch.answer.chapter] = {
      text: "【判断】" + patch.answer.choice + "｜" + patch.answer.reason,
      kind: "judgment", at: Date.now(),
    };
  }
  if (patch && patch.annotation) {
    rec.annotations[patch.annotation.chapter] = {
      text: patch.annotation.text, kind: "note", at: Date.now(),
    };
  }
  rec.last = Date.now();
  roster.set(sid, rec);
  if (announce === false) return rec;
  const answeredChapters = Object.keys(rec.answered);
  studentStatus = {
    student_id: sid,
    name: rec.name || "",
    course_stage: state.chapter_id,
    stage_revealed: answeredChapters.indexOf(state.chapter_id) >= 0,
    revealed_stages: answeredChapters,
    gouba_revealed: !!rec.answered[mapView.meeting_chapter],
    choice: rec.choice || "",
    updated_at: new Date().toISOString(),
  };
  return rec;
}

function studentOverview(ed) {
  const isMaoxuan = normalizeEdition(ed || EDITION) === "maoxuan";
  const list = [];
  for (const rec of roster.values()) {
    list.push({
      sid: rec.sid, name: rec.name || "", choice: rec.choice || "", reason: rec.reason || "",
      answered: Object.keys(rec.answered), last: rec.last,
    });
  }
  list.sort((a, b) => b.last - a.last);
  const lecSummary = {};
  if (isMaoxuan) {
    for (const l of lectures) {
      lecSummary[l.node_id] = {
        id: l.id, order: l.order, title: l.title, short: l.short,
        revealed: Array.isArray(state.revealed_lectures) && state.revealed_lectures.indexOf(l.node_id) >= 0,
        keywords: ((l.board && l.board.keywords) || []).slice(),
        items: [],
      };
    }
    for (const rec of roster.values()) {
      for (const cid of Object.keys(rec.annotations || {})) {
        const s = lecSummary[cid]; if (!s) continue;
        const a = rec.annotations[cid] || {};
        s.items.push({ name: rec.name || "匿名同学", text: a.text || "", kind: a.kind || "note", at: a.at || 0 });
      }
    }
    for (const cid of Object.keys(lecSummary)) {
      lecSummary[cid].items.sort((a, b) => (b.at || 0) - (a.at || 0));
      lecSummary[cid].count = lecSummary[cid].items.length;
    }
  }
  const gate = gateInfo();
  return {
    online: studentClients.size,
    joined: roster.size,
    answered: list.filter((s) => s.answered.length > 0).length,
    gouba: gate.students_gouba,
    hosts_revealed: gate.hosts_revealed,
    hosts_total: gate.hosts,
    gate_revealed: gate.gouba_revealed,
    students: list.slice(0, 80),
    lectures: lecSummary,
    hostList: hostList(),
    urls: lanIps().map((ip) => `http://${ip}:${PORT}/s`),
    qr: qrReady && fs.existsSync(P_QR),
  };
}

function readBody(req, cb) {
  let body = "";
  let over = false;
  req.on("data", (c) => { body += c; if (body.length > 64 * 1024) { over = true; req.destroy(); } });
  req.on("end", () => { if (over) return; try { cb(body); } catch (e) { json(resOf(req), 400, { ok: false, error: "bad request" }); } });
}
/* 请求 → 响应的临时对应：readBody 的兜底 try/catch 用 */
const resOf = (req) => req._res;
function json(res, code, obj) {
  if (!res || res.headersSent) { try { res.end(); } catch (e) {} return; }
  res.writeHead(code, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
  res.end(JSON.stringify(obj));
}
function parseJsonBody(body) {
  const v = JSON.parse(body || "{}");
  return (v && typeof v === "object" && !Array.isArray(v)) ? v : {};
}

const server = http.createServer((req, res) => {
  req._res = res;
  let u;
  try { u = new URL(req.url, "http://127.0.0.1"); } catch (e) { res.writeHead(400); res.end("bad request"); return; }
  try {
    handle(req, res, u);
  } catch (e) {
    console.log("[teacher] 请求处理异常（已忽略，服务继续）:", req.method, u.pathname, e && e.message);
    json(res, 400, { ok: false, error: "bad request" });
  }
});

function handle(req, res, u) {
  if (u.pathname === "/favicon.ico") {
    res.writeHead(204, { "cache-control": "public, max-age=86400" });
    res.end();
    return;
  }
  /* ---------- 使用说明图解（静态图片，教师端弹层引用） ---------- */
  if (u.pathname.startsWith("/guide/")) {
    const name = decodeURIComponent(u.pathname.slice(7));
    if (!/^[A-Za-z0-9._-]+\.(png|jpg|jpeg|webp|svg)$/.test(name)) { res.writeHead(404); res.end("not found"); return; }
    const fp = path.join(P_GUIDE_DIR, name);
    if (!fp.startsWith(P_GUIDE_DIR) || !fs.existsSync(fp) || !fs.statSync(fp).isFile()) { res.writeHead(404); res.end("not found"); return; }
    const mime = { ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp", ".svg": "image/svg+xml" }[path.extname(name).toLowerCase()] || "application/octet-stream";
    res.writeHead(200, { "content-type": mime, "cache-control": "public, max-age=300", "x-content-type-options": "nosniff" });
    fs.createReadStream(fp).on("error", () => { try { res.destroy(); } catch (e) {} }).pipe(res);
    return;
  }
  const studentPage = u.pathname === "/s" || u.pathname === "/s/" || u.pathname === "/student" || u.pathname === "/student/";
  /* ---------- 学生端（公开只读 + 提交判断） ---------- */
  if (studentPage) {
    // student.html 没随包（比如只导出了源码仓库里的旧教师端目录）：给一句明确提示，不回裸 500
    if (!fs.existsSync(P_STUDENT)) {
      res.writeHead(503, { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" });
      res.end('<!doctype html><meta charset="utf-8"><title>折叠的山河</title><p style="font:18px sans-serif;padding:24px">这个包里没有学生浏览器页（student.html）。请使用带 Start-Classroom.cmd 的完整课堂包，或改用 Godot 主机（Start-Host.cmd）。</p>');
      return;
    }
    try {
      const html = fs.readFileSync(P_STUDENT, "utf8");
      const ed = u.searchParams.get("edition") || EDITION;
      res.writeHead(200, { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" });
      res.end(applyEditionAttr(html, ed));
    } catch (e) { res.writeHead(500); res.end("student.html missing"); }
    return;
  }
  if (u.pathname === "/student-qr.png") {
    // 只有本次启动重画成功的二维码才发；包里残留的旧码一律不投
    if (!qrReady) { res.writeHead(404); res.end("no qr"); return; }
    try {
      res.writeHead(200, { "content-type": "image/png", "cache-control": "no-store" });
      res.end(fs.readFileSync(P_QR));
    } catch (e) { res.writeHead(404); res.end("no qr"); }
    return;
  }
  if (u.pathname === "/api/st/data") {
    const ed = resolveEdition(u);
    const sid = String(u.searchParams.get("sid") || "").slice(0, 40);
    const focus = String(u.searchParams.get("chapter") || "");
    if (sid) upsertStudent(sid, { focus_id: focus || null }, false);
    json(res, 200, buildStudentPayload(focus, sid, ed));
    return;
  }
  if (u.pathname === "/api/st/status" && req.method === "POST") {
    readBody(req, (body) => {
      try {
        const p = parseJsonBody(body);
        const ed = resolveEdition(u, p);
        const sid = String(p.sid || "").slice(0, 40);
        if (!sid) throw new Error("no sid");
        const chapter = chapterById(String(p.chapter_id || ""));
        if (!chapter) throw new Error("unknown chapter");
        if (chapter.id !== mapView.meeting_chapter) throw new Error("this chapter takes no answer");
        const choice = String(p.choice || "").slice(0, 20);
        if (ASK_MEETING.options.indexOf(choice) < 0) throw new Error("invalid choice");
        const reason = String(p.reason || "").trim().slice(0, 500);
        if (reason.length < 8) throw new Error("理由太短：至少写 8 个字。");
        const problem = judgmentProblem(reason);
        if (problem) throw new Error(problem);
        const rec = upsertStudent(sid, { name: p.name, answer: { chapter: chapter.id, choice, reason } });
        rec.focus_id = focusSafe(p.focus_id, chapter.id);
        broadcast({ type: "student", status: studentStatus });
        broadcastGate();
        json(res, 200, buildStudentPayload(rec.focus_id || chapter.id, sid, ed));
      } catch (e) {
        json(res, 400, { ok: false, error: e.message });
      }
    });
    return;
  }
  if (u.pathname === "/api/st/lecture" && req.method === "POST") {
    readBody(req, (body) => {
      try {
        const p = parseJsonBody(body);
        const ed = resolveEdition(u, p);
        if (ed !== "maoxuan") throw new Error("当前不是毛选讲课版");
        const sid = String(p.sid || "").slice(0, 40);
        if (!sid) throw new Error("no sid");
        const chapter = chapterById(String(p.chapter_id || ""));
        if (!chapter) throw new Error("unknown chapter");
        if (chapter.order > classNode().order) throw new Error("这一讲还没有发布，请等老师翻到这一讲");
        const lec = lectureByNode(chapter.id);
        if (!lec) throw new Error("这一阶段没有讲读任务");
        if (lec.judgment) throw new Error("这一讲请在“课堂判断”里选择并提交理由");
        const text = String(p.text || "").trim().slice(0, 1200);
        const minLen = Math.max(4, Number((lec.annotation && lec.annotation.min_len) || 12));
        if (text.length < minLen) throw new Error("批注至少 " + minLen + " 个字，再写两句。");
        const rec = upsertStudent(sid, { name: p.name, annotation: { chapter: chapter.id, text } });
        rec.focus_id = focusSafe(chapter.id, chapter.id);
        broadcast({ type: "gate", gate: gateInfo() });
        json(res, 200, buildStudentPayload(chapter.id, sid, ed));
      } catch (e) {
        json(res, 400, { ok: false, error: e.message || "提交失败" });
      }
    });
    return;
  }
  if (u.pathname === "/api/st/goto" && req.method === "POST") {
    readBody(req, (body) => {
      let p = {};
      try { p = parseJsonBody(body); } catch (e) { /* 空正文按 {} 处理 */ }
      const ed = resolveEdition(u, p);
      const sid = String(p.sid || "").slice(0, 40);
      const id = focusSafe(p.chapter_id, state.chapter_id);
      if (sid) upsertStudent(sid, { focus_id: id }, false);
      json(res, 200, buildStudentPayload(id, sid, ed));
    });
    return;
  }
  if (u.pathname === "/api/st/overview") {
    if (!authorized(req, u)) { res.writeHead(403); res.end("pairing"); return; }
    json(res, 200, studentOverview(resolveEdition(u)));
    return;
  }

  if (u.pathname === "/api/copy") {
    if (!authorized(req, u)) { json(res, 403, { ok: false, error: "pairing" }); return; }
    if (req.method === "GET") {
      const ed = resolveEdition(u);
      json(res, 200, {
        ok: true, edition: ed,
        edited: Object.keys(copyOverridesByEd[ed] || {}),
        lectureEdited: ed === "maoxuan" ? Object.keys(lectureOverrides) : [],
        stringFields: Object.keys(COPY_STRING_FIELDS), arrayFields: COPY_ARRAY_FIELDS,
      });
      return;
    }
    if (req.method === "POST") {
      readBody(req, (body) => {
        try {
          const p = parseJsonBody(body);
          const ed = resolveEdition(u, p);
          const edNodes = nodesForEdition(ed);
          const ovMap = copyOverridesByEd[ed];
          const id = String(p.chapter_id || "");
          const n = edNodes.find(x => x.id === id);
          if (!n) throw new Error("阶段不存在：" + id);
          const patch = sanitizeCopyPatch(p.fields && typeof p.fields === "object" ? p.fields : p);
          const ov = Object.assign({}, ovMap[id] || {}, patch);
          // 只保存与默认稿不同的字段，便于以后判断哪些阶段被改过
          const base = copyDefaults.find(x => x.id === id);
          if (base) {
            for (const k of Object.keys(ov)) {
              const same = Array.isArray(ov[k]) && Array.isArray(base[k])
                ? JSON.stringify(ov[k]) === JSON.stringify(base[k])
                : ov[k] === base[k];
              if (same) delete ov[k];
            }
          }
          if (Object.keys(ov).length) ovMap[id] = ov; else delete ovMap[id];
          saveCopyOverrides(ed);
          applyAllCopy(ed);
          state.revision++;
          broadcast({ type: "state", state });
          json(res, 200, { ok: true, edition: ed, node: copyFieldsOf(n), edited: Object.keys(ovMap), revision: state.revision });
        } catch (e) {
          json(res, 400, { ok: false, error: e.message || "保存失败" });
        }
      });
      return;
    }
    json(res, 405, { ok: false, error: "method not allowed" });
    return;
  }
  if (u.pathname === "/api/copy/reset") {
    if (!authorized(req, u)) { json(res, 403, { ok: false, error: "pairing" }); return; }
    if (req.method !== "POST") { json(res, 405, { ok: false, error: "method not allowed" }); return; }
    readBody(req, (body) => {
      try {
        const p = parseJsonBody(body);
        const ed = resolveEdition(u, p);
        const edNodes = nodesForEdition(ed);
        const id = String(p.chapter_id || "");
        if (p.all === true) {
          copyOverridesByEd[ed] = {};
        } else {
          if (!edNodes.find(x => x.id === id)) throw new Error("阶段不存在：" + id);
          delete copyOverridesByEd[ed][id];
        }
        saveCopyOverrides(ed);
        applyAllCopy(ed);
        state.revision++;
        broadcast({ type: "state", state });
        const n = edNodes.find(x => x.id === id);
        json(res, 200, { ok: true, edition: ed, node: n ? copyFieldsOf(n) : null, edited: Object.keys(copyOverridesByEd[ed]), revision: state.revision });
      } catch (e) {
        json(res, 400, { ok: false, error: e.message || "恢复失败" });
      }
    });
    return;
  }
  if (u.pathname === "/api/lecture/reveal" && req.method === "POST") {
    if (!authorized(req, u)) { json(res, 403, { ok: false, error: "pairing" }); return; }
    readBody(req, (body) => {
      try {
        const p = parseJsonBody(body);
        const ed = resolveEdition(u, p);
        if (ed !== "maoxuan") throw new Error("当前不是毛选讲课版");
        const chapter = chapterById(String(p.chapter_id || ""));
        if (!chapter) throw new Error("unknown chapter");
        if (!lectureByNode(chapter.id)) throw new Error("这一阶段没有讲读要点");
        if (!Array.isArray(state.revealed_lectures)) state.revealed_lectures = [];
        const on = p.revealed !== false;
        state.revealed_lectures = state.revealed_lectures.filter(x => x !== chapter.id);
        if (on) state.revealed_lectures.push(chapter.id);
        state = teachingState({});
        state.revision++;
        broadcast({ type: "state", state });
        json(res, 200, { ok: true, state, lecture: lectureFieldsOf(lectureByNode(chapter.id)) });
      } catch (e) {
        json(res, 400, { ok: false, error: e.message || "揭示失败" });
      }
    });
    return;
  }
  if (u.pathname === "/api/lecture/copy") {
    if (!authorized(req, u)) { json(res, 403, { ok: false, error: "pairing" }); return; }
    if (req.method === "GET") {
      const ed = resolveEdition(u);
      json(res, 200, { ok: true, edition: ed, edited: ed === "maoxuan" ? Object.keys(lectureOverrides) : [], lectures: ed === "maoxuan" ? lectures : [] });
      return;
    }
    if (req.method === "POST") {
      readBody(req, (body) => {
        try {
          const p = parseJsonBody(body);
          const ed = resolveEdition(u, p);
          if (ed !== "maoxuan") throw new Error("当前不是毛选讲课版");
          const chapter = chapterById(String(p.chapter_id || ""));
          const l = chapter ? lectureByNode(chapter.id) : null;
          if (!l) throw new Error("这一阶段没有讲读文案");
          const patch = sanitizeLecturePatch(p.fields && typeof p.fields === "object" ? p.fields : p);
          const ov = Object.assign({}, lectureOverrides[l.id] || {}, patch);
          const base = lectureDefaults.find(x => x.id === l.id);
          if (base) {
            const baseFields = lectureFieldsOf(base);
            for (const k of Object.keys(ov)) {
              const same = Array.isArray(ov[k]) && Array.isArray(baseFields[k])
                ? JSON.stringify(ov[k]) === JSON.stringify(baseFields[k])
                : String(ov[k]) === String(baseFields[k]);
              if (same) delete ov[k];
            }
          }
          if (Object.keys(ov).length) lectureOverrides[l.id] = ov; else delete lectureOverrides[l.id];
          saveLectureOverrides();
          applyLectureCopy();
          state.revision++;
          broadcast({ type: "state", state });
          json(res, 200, { ok: true, edition: ed, lecture: lectureFieldsOf(lectureByNode(chapter.id)), edited: Object.keys(lectureOverrides), revision: state.revision });
        } catch (e) {
          json(res, 400, { ok: false, error: e.message || "保存失败" });
        }
      });
      return;
    }
    json(res, 405, { ok: false, error: "method not allowed" });
    return;
  }
  if (u.pathname === "/api/lecture/copy/reset" && req.method === "POST") {
    if (!authorized(req, u)) { json(res, 403, { ok: false, error: "pairing" }); return; }
    readBody(req, (body) => {
      try {
        const p = parseJsonBody(body);
        const ed = resolveEdition(u, p);
        if (ed !== "maoxuan") throw new Error("当前不是毛选讲课版");
        const chapter = chapterById(String(p.chapter_id || ""));
        const l = chapter ? lectureByNode(chapter.id) : null;
        if (!l) throw new Error("这一阶段没有讲读文案");
        delete lectureOverrides[l.id];
        if (Object.keys(lectureOverrides).length) saveLectureOverrides();
        else { try { fs.unlinkSync(P_LECTURE_COPY_FILE); } catch (e) {} }
        applyLectureCopy();
        state.revision++;
        broadcast({ type: "state", state });
        json(res, 200, { ok: true, edition: ed, lecture: lectureFieldsOf(lectureByNode(chapter.id)), edited: Object.keys(lectureOverrides), revision: state.revision });
      } catch (e) {
        json(res, 400, { ok: false, error: e.message || "恢复失败" });
      }
    });
    return;
  }
  if (u.pathname === "/api/pairing") {
    /* 教师端（回环或已带 token）读取主机配对所需信息；不带 token 的局域网请求拿不到 */
    if (!authorized(req, u)) { res.writeHead(403); res.end("pairing"); return; }
    json(res, 200, { token: TOKEN, port: PORT, ips: lanIps(), edition: EDITION });
    return;
  }
  if (u.pathname === "/api/data") {
    // 含全部阶段正文与“后来”，和教师控制台一样受配对保护；学生浏览器端走 /api/st/data
    if (!authorized(req, u)) { json(res, 403, { ok: false, error: "pairing" }); return; }
    const ed = resolveEdition(u);
    json(res, 200, {
      edition: ed,
      locations,
      actions: ops.actions || [],
      routes: ops.schematic_routes || [],
      nodes: nodesForEdition(ed),
      lectures: ed === "maoxuan" ? lectures : [],
      sources,
      node_times: nodeTimes,
      rivers: riverRoot.segments || [],
      provinces,
      provinces_bbox: provincesBBox,
      campaign,
      campaign_data: campaignData,
      map_view: mapView,
      relief,
      bbox: bboxForState(state),
      state,
      student: studentStatus,
      gate: gateInfo(),
      hosts: hostList(),
    });
    return;
  }
  if (u.pathname === "/api/state" && req.method === "GET") {
    if (!authorized(req, u)) { json(res, 403, { ok: false, error: "pairing" }); return; }
    json(res, 200, state);
    return;
  }
  if (u.pathname === "/api/state" && req.method === "POST") {
    if (!authorized(req, u)) {
      json(res, 403, { ok: false, error: "pairing" });
      return;
    }
    let body = "";
    req.on("data", (c) => (body += c));
    req.on("end", () => {
      try {
        const patch = parseJsonBody(body);
        const allowed = ["chapter_id", "time_sort", "focus_location", "map_scope", "map_mode", "scene_mode", "layers"];
        const filtered = {};
        for (const k of allowed) if (k in patch) filtered[k] = patch[k];
        state = teachingState(filtered);
        state.revision++;
        if (studentStatus) {
          studentStatus.course_stage = state.chapter_id;
          studentStatus.stage_revealed = studentRevealed(state.chapter_id);
        }
        broadcast({ type: "state", state });
        json(res, 200, { ok: true, state, gate: gateInfo() });
      } catch (e) {
        json(res, e.status || 400, { ok: false, error: e.message, gate: gateInfo() });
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
        const st = parseJsonBody(body);
        studentStatus = st;
        broadcast({ type: "student", status: studentStatus });
        broadcastGate();
        json(res, 200, { ok: true });
      } catch (e) { json(res, 400, { ok: false, error: "bad json" }); }
    });
    return;
  }
  if (u.pathname === "/api/student" && req.method === "GET") {
    if (!authorized(req, u)) { res.writeHead(403); res.end("pairing"); return; }
    json(res, 200, { status: studentStatus, overview: studentOverview(resolveEdition(u)), gate: gateInfo() });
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
  if (u.pathname === "/assets/shanhe_terrain.glb") {
    try {
      const gbuf = fs.readFileSync(P_TERRAIN_GLB);
      res.writeHead(200, { "content-type": "model/gltf-binary", "content-length": gbuf.length, "cache-control": "max-age=3600" });
      res.end(gbuf);
    } catch (e) { res.writeHead(404); res.end("missing terrain model"); }
    return;
  }
  if (u.pathname === "/" || u.pathname === "/index.html") {
    // 局域网里没带配对码就打开根地址的（多半是学生手输漏了 /s）：直接转到学生页，不展示教师控制台
    if (!authorized(req, u)) {
      res.writeHead(302, { location: "/s" });
      res.end();
      return;
    }
    const html = fs.readFileSync(P_INDEX, "utf8");
    const ed = u.searchParams.get("edition") || EDITION;
    res.writeHead(200, { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" });
    res.end(applyEditionAttr(html, ed));
    return;
  }
  res.writeHead(404); res.end("not found");
}

server.on("upgrade", (req, socket) => {
  let u;
  try { u = new URL(req.url, "http://127.0.0.1"); } catch (e) { socket.destroy(); return; }
  const isStudentWs = u.pathname === "/ws/student";
  if (isStudentWs) {
    /* 学生端只读：只要在局域网内即可接入，不发送他人提交内容 */
  } else if (u.pathname !== "/ws" || !authorized(req, u)) {
    logDenied("主机/控制台连接");
    socket.write("HTTP/1.1 403 Forbidden\r\n\r\n"); socket.destroy(); return;
  }
  const key = req.headers["sec-websocket-key"];
  // RFC 6455 规定 Sec-WebSocket-Accept 是固定 GUID 拼接后的 SHA-1 摘要。
  // 这是协议握手校验，不是安全凭据；访问控制由回环判定/随机配对码承担。
  const accept = rfc6455Accept(String(key || ""));
  socket.write(
    "HTTP/1.1 101 Switching Protocols\r\n" +
    "Upgrade: websocket\r\nConnection: Upgrade\r\n" +
    "Sec-WebSocket-Accept: " + accept + "\r\n\r\n");
  // 心跳：75 秒收不到任何数据（含 pong）就断开；休眠/断电的主机不会一直显示“在线”
  socket.setNoDelay(true);
  socket.setTimeout(75000, () => socket.destroy());
  if (isStudentWs) {
    studentClients.add(socket);
    sendState(socket);
    socket.on("data", (c) => parseFrames(socket, c));
    socket.on("close", () => studentClients.delete(socket));
    socket.on("error", () => studentClients.delete(socket));
    return;
  }
  clients.add(socket);
  socket._ip = String(req.socket.remoteAddress || "").replace(/^::ffff:/, "");
  console.log("[teacher] ws client connected", clients.size);
  sendState(socket);
  if (studentStatus) {
    safeWrite(socket, frame(JSON.stringify({ type: "student", status: studentStatus })));
  }
  safeWrite(socket, frame(JSON.stringify({ type: "hosts", hosts: hostList() })));
  safeWrite(socket, frame(JSON.stringify({ type: "gate", gate: gateInfo() })));
  socket.on("data", (c) => parseFrames(socket, c));
  socket.on("close", () => dropClient(socket));
  socket.on("error", () => dropClient(socket));
});

/* 服务端每 25 秒 ping 一次所有连接；浏览器与 Godot 都会自动回 pong，从而刷新上面的空闲计时 */
setInterval(() => {
  const ping = controlFrame(0x9);
  for (const s of clients) safeWrite(s, ping);
  for (const s of studentClients) safeWrite(s, ping);
}, 25000).unref();

server.on("error", (e) => {
  if (e && e.code === "EADDRINUSE") {
    console.log("");
    console.log("  [X] 端口 " + PORT + " 已被占用：课堂服务可能已经在运行（请看任务栏里已有的服务窗口），");
    console.log("      不要重复双击；如果要重开，先关掉旧的窗口再启动。");
  } else {
    console.log("  [X] 课堂服务启动失败：" + (e && e.message ? e.message : e));
  }
  process.exit(1);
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
  const found = [];
  for (const [name, list] of Object.entries(os.networkInterfaces())) {
    for (const it of list || []) {
      if (it.family !== "IPv4" || it.internal) continue;
      const ip = it.address;
      if (/^169\.254\./.test(ip)) continue;              // 链路本地
      if (/^198\.1[89]\./.test(ip)) continue;            // 代理 TUN 的保留段
      if (/^192\.168\.56\./.test(ip)) continue;          // VirtualBox 仅主机
      if (/^192\.168\.(164|194)\./.test(ip)) continue;   // VMware 仅主机
      if (/^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\./.test(ip)) continue; // Tailscale
      if (/vmware|virtualbox|vbox|vethernet|tailscale|meta|loopback|bluetooth|蓝牙/i.test(name)) continue;
      let score = 0;
      if (/wi-?fi|wlan|无线/i.test(name)) score += 3;
      if (/ethernet|以太网/i.test(name)) score += 2;
      if (/^192\.168\./.test(ip)) score += 1;
      found.push({ ip, score });
    }
  }
  if (!found.length) {
    for (const list of Object.values(os.networkInterfaces())) {
      for (const it of list || []) if (it.family === "IPv4" && !it.internal) found.push({ ip: it.address, score: 0 });
    }
  }
  found.sort((a, b) => b.score - a.score);
  return found.map((x) => x.ip);
}

/* 启动时用“学生真正该输入的那个 IP”重画二维码。
 * 先清理可能残留的旧图，只有本次重画成功才把二维码提供给学生入口卡；没有 Python / qrcode 时退化为文字网址，并在服务窗口说明。 */
function refreshQr() {
  qrReady = false;
  try { fs.unlinkSync(P_QR); } catch (e) {}
  const ip = lanIps()[0];
  if (!ip) return;
  if (!fs.existsSync(P_QR_PY)) {
    console.log("  二维码未生成（缺少 tools/teacher/make_qr.py）：请把上面的文字网址投给学生。");
    return;
  }
  try {
    require("child_process").execFile(
      "python",
      [P_QR_PY, String(PORT), ip],
      { timeout: 8000, windowsHide: true },
      (err) => {
        if (err && err.code === "ENOENT") {
          qrReady = false;
          console.log("  二维码未生成（找不到 python 命令）：请把上面的文字网址投给学生。");
          return;
        }
        if (err || !fs.existsSync(P_QR)) {
          qrReady = false;
          console.log("  二维码未生成（教师机没有安装 qrcode：pip install qrcode pillow）：请把上面的文字网址投给学生。");
          return;
        }
        qrReady = true;
        console.log("  二维码已生成：http://" + ip + ":" + PORT + "/s  → tools/teacher/student-qr.png");
      });
  } catch (e) {
    qrReady = false;
    console.log("  二维码未生成（无法调用 Python）：请把上面的文字网址投给学生。");
  }
}

server.listen({ port: PORT, host: LAN ? "0.0.0.0" : "127.0.0.1", exclusive: true }, () => {
  const base = `http://127.0.0.1:${PORT}/?token=${encodeURIComponent(TOKEN)}`;
  console.log("");
  console.log("  折叠的山河 · 课堂服务");
  console.log("  ----------------------------------------");
  console.log("  当前版本：", EDITION === "maoxuan" ? "毛选讲课版（maoxuan）" : "正常讲座版（lecture）");
  console.log("  教师控制台：", base);
  console.log("  本次配对码（仅本次运行有效）：", TOKEN);
  if (LAN) {
    console.log("");
    console.log("  学生端（同一 WiFi，手机/电脑浏览器直接打开）：");
    for (const ip of lanIps()) console.log(`          http://${ip}:${PORT}/s`);
    console.log("  ----------------------------------------");
    console.log("  全班在同一个 WiFi 下，输入上面任意一条即可；教师端可看在线人数与提交情况。");
    console.log("  多主机（每台教室机跑 Godot 本体）：运行包内 Start-Host.cmd，填教师机 IP 和上面的配对码；");
    console.log("    等价命令：ShanheUnified.exe -- --teacher-host=<本机IP> --teacher-token=<配对码>");
  } else {
    console.log("  仅本机访问。要让学生连进来，请改用 Start-Classroom.cmd（等价于 --lan）。");
  }
  console.log("  本机 Godot 学生端：ws://127.0.0.1:%d/ws（回环免配对）", PORT);
  console.log("");
  refreshQr();
});
