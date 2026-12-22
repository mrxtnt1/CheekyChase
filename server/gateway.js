#!/usr/bin/env node
// Cheeky Chase web gateway - one public port for everything a browser needs:
//   GET /            -> the exported Godot web build (index.html, index.wasm, index.pck ...)
//   GET /ws (upgrade)-> WebSocket proxied to the Godot dedicated room server (127.0.0.1:7350)
//   GET /healthz     -> "ok" when the room server accepts TCP connections
// Optionally starts and supervises the Godot server itself (SPAWN / --spawn), restarting it if it
// exits. No npm dependencies: only Node's standard library (Node 18+).
//
// Config (env or --flag=value):
//   PORT        public HTTP port                       (default 8080, or $PORT from the host)
//   WEB_ROOT    directory with the web export          (default ./web)
//   BACKEND     host:port of the Godot room server     (default 127.0.0.1:7350)
//   SPAWN       command line that starts the server    (default: none, server started separately)
//   CACHE_DIR   where compressed copies are kept       (default: OS temp dir)
//   TRUST_PROXY "1" behind a reverse proxy/load balancer, so X-Forwarded-For is used per client IP
//   MAX_WS_PER_IP  concurrent game connections per IP  (default 12)
"use strict";
const http = require("http");
const net = require("net");
const fs = require("fs");
const path = require("path");
const zlib = require("zlib");
const os = require("os");
const { spawn } = require("child_process");

const opt = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([\w-]+)=(.*)$/.exec(a);
  if (m) opt[m[1].toUpperCase().replace(/-/g, "_")] = m[2];
}
const cfg = (k, d) => (opt[k] !== undefined ? opt[k] : process.env[k] !== undefined ? process.env[k] : d);

const PORT = parseInt(cfg("PORT", "8080"), 10);
const WEB_ROOT = path.resolve(cfg("WEB_ROOT", path.join(__dirname, "web")));
const [BACK_HOST, BACK_PORT] = (() => {
  const b = cfg("BACKEND", "127.0.0.1:7350");
  const i = b.lastIndexOf(":");
  return [b.slice(0, i), parseInt(b.slice(i + 1), 10)];
})();
const SPAWN = cfg("SPAWN", "");
const CACHE_DIR = path.resolve(cfg("CACHE_DIR", path.join(os.tmpdir(), "cheeky-gateway-cache")));
const TRUST_PROXY = cfg("TRUST_PROXY", "0") === "1";
const MAX_WS_PER_IP = parseInt(cfg("MAX_WS_PER_IP", "12"), 10);
const MAX_WS_TOTAL = parseInt(cfg("MAX_WS_TOTAL", "600"), 10);

const MIME = {
  ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".wasm": "application/wasm",
  ".pck": "application/octet-stream", ".png": "image/png", ".webp": "image/webp", ".ttf": "font/ttf", ".svg": "image/svg+xml", ".ico": "image/x-icon",
  ".json": "application/json", ".css": "text/css; charset=utf-8", ".txt": "text/plain; charset=utf-8",
};
const COMPRESSIBLE = new Set([".html", ".js", ".wasm", ".pck", ".json", ".css", ".svg", ".txt"]);

const log = (...a) => console.log(new Date().toISOString().slice(11, 19), "[gateway]", ...a);

// ------------------------------------------------------------------ precompressed copies
// Large files (the 38 MB engine .wasm especially) are compressed once in the background and then
// served with Content-Encoding br/gzip. Until a copy is ready the original is sent.
const compressed = new Map(); // abs path -> {mtime, br, gz}
fs.mkdirSync(CACHE_DIR, { recursive: true });

function cacheName(abs, st, ext) {
  const key = abs.replace(/[^A-Za-z0-9]+/g, "_").slice(-120);
  return path.join(CACHE_DIR, `${key}_${st.size}_${Math.floor(st.mtimeMs)}${ext}`);
}

function precompress(abs) {
  let st;
  try { st = fs.statSync(abs); } catch { return; }
  const entry = { mtime: st.mtimeMs, br: null, gz: null };
  compressed.set(abs, entry);
  const brFile = cacheName(abs, st, ".br");
  const gzFile = cacheName(abs, st, ".gz");
  if (fs.existsSync(brFile)) entry.br = brFile;
  if (fs.existsSync(gzFile)) entry.gz = gzFile;
  if (entry.br && entry.gz) return;
  const data = fs.readFileSync(abs);
  const t0 = Date.now();
  if (!entry.gz) {
    zlib.gzip(data, { level: 9 }, (err, out) => {
      if (err) return log("gzip failed", abs, err.message);
      fs.writeFile(gzFile, out, (e) => { if (!e) entry.gz = gzFile; });
    });
  }
  if (!entry.br) {
    const params = { [zlib.constants.BROTLI_PARAM_QUALITY]: 9, [zlib.constants.BROTLI_PARAM_SIZE_HINT]: data.length };
    zlib.brotliCompress(data, { params }, (err, out) => {
      if (err) return log("brotli failed", abs, err.message);
      fs.writeFile(brFile, out, (e) => {
        if (e) return;
        entry.br = brFile;
        log(`compressed ${path.basename(abs)}: ${(data.length / 1048576).toFixed(1)} MB -> ${(out.length / 1048576).toFixed(1)} MB br (${((Date.now() - t0) / 1000).toFixed(1)} s)`);
      });
    });
  }
}

function precompressAll() {
  let files = [];
  try { files = fs.readdirSync(WEB_ROOT); } catch (e) { log("WEB_ROOT not readable:", WEB_ROOT, e.message); return; }
  for (const f of files) {
    const abs = path.join(WEB_ROOT, f);
    if (COMPRESSIBLE.has(path.extname(f).toLowerCase()) && fs.statSync(abs).isFile()) precompress(abs);
  }
}

// ------------------------------------------------------------------ static files
function serveStatic(req, res) {
  if (req.method !== "GET" && req.method !== "HEAD") {
    res.writeHead(405, { Allow: "GET, HEAD" });
    return res.end();
  }
  let rel;
  try { rel = decodeURIComponent(new URL(req.url, "http://x").pathname); } catch { res.writeHead(400); return res.end(); }
  if (rel.endsWith("/")) rel += "index.html";
  const abs = path.resolve(WEB_ROOT, "." + path.posix.normalize(rel));
  if (!abs.startsWith(WEB_ROOT + path.sep) && abs !== WEB_ROOT) { res.writeHead(403); return res.end(); }
  fs.stat(abs, (err, st) => {
    if (err || !st.isFile()) { res.writeHead(404, { "Content-Type": "text/plain" }); return res.end("not found"); }
    const ext = path.extname(abs).toLowerCase();
    const etag = `"${st.size.toString(16)}-${Math.floor(st.mtimeMs).toString(16)}"`;
    const headers = {
      "Content-Type": MIME[ext] || "application/octet-stream",
      // always revalidate (cheap 304 via ETag) so players get a new build right after a deploy
      "Cache-Control": "no-cache",
      ETag: etag,
      "X-Content-Type-Options": "nosniff",
      "Cross-Origin-Resource-Policy": "same-origin",
      Vary: "Accept-Encoding",
    };
    if (req.headers["if-none-match"] === etag) { res.writeHead(304, headers); return res.end(); }
    let file = abs;
    let size = st.size;
    const c = compressed.get(abs);
    if (c && c.mtime === st.mtimeMs) {
      const ae = String(req.headers["accept-encoding"] || "");
      const pick = /\bbr\b/.test(ae) && c.br ? ["br", c.br] : /\bgzip\b/.test(ae) && c.gz ? ["gzip", c.gz] : null;
      if (pick) {
        try { size = fs.statSync(pick[1]).size; file = pick[1]; headers["Content-Encoding"] = pick[0]; } catch { /* fall back */ }
      }
    } else if (COMPRESSIBLE.has(ext) && !c) {
      precompress(abs);
    }
    headers["Content-Length"] = size;
    res.writeHead(200, headers);
    if (req.method === "HEAD") return res.end();
    fs.createReadStream(file).on("error", () => res.destroy()).pipe(res);
  });
}

// ------------------------------------------------------------------ websocket proxy
const wsPerIp = new Map();
let wsTotal = 0;

function clientIp(req) {
  if (TRUST_PROXY && req.headers["x-forwarded-for"]) return String(req.headers["x-forwarded-for"]).split(",")[0].trim();
  return req.socket.remoteAddress || "?";
}

function proxyUpgrade(req, socket, head) {
  const url = new URL(req.url, "http://x");
  if (url.pathname !== "/ws" || String(req.headers.upgrade || "").toLowerCase() !== "websocket") {
    socket.end("HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n");
    return;
  }
  const ip = clientIp(req);
  const n = wsPerIp.get(ip) || 0;
  if (n >= MAX_WS_PER_IP || wsTotal >= MAX_WS_TOTAL) {
    socket.end("HTTP/1.1 429 Too Many Requests\r\nConnection: close\r\n\r\n");
    return;
  }
  wsPerIp.set(ip, n + 1);
  wsTotal++;
  let released = false;
  const release = () => {
    if (released) return;
    released = true;
    wsTotal--;
    const m = (wsPerIp.get(ip) || 1) - 1;
    if (m <= 0) wsPerIp.delete(ip); else wsPerIp.set(ip, m);
  };
  const up = net.connect(BACK_PORT, BACK_HOST);
  let connected = false;
  up.setNoDelay(true);
  socket.setNoDelay(true);
  up.on("connect", () => {
    connected = true;
    // replay the client's handshake to the Godot server unchanged (it answers the upgrade itself)
    let headText = `${req.method} /ws HTTP/1.1\r\n`;
    for (let i = 0; i < req.rawHeaders.length; i += 2) headText += `${req.rawHeaders[i]}: ${req.rawHeaders[i + 1]}\r\n`;
    up.write(headText + "\r\n");
    if (head && head.length) up.write(head);
    socket.pipe(up).pipe(socket);
  });
  const close = () => { release(); socket.destroy(); up.destroy(); };
  up.on("error", (e) => {
    if (e.code !== "ECONNRESET") log("backend error:", e.code || e.message);
    if (!connected) {
      // room server down: tell the browser instead of hanging; the client shows "could not connect"
      release();
      up.destroy();
      if (!socket.destroyed) socket.end("HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n");
      return;
    }
    close();
  });
  up.on("close", () => { if (connected) close(); });
  socket.on("error", close);
  socket.on("close", close);
}

// ------------------------------------------------------------------ health
function health(res) {
  const s = net.connect(BACK_PORT, BACK_HOST);
  const done = (ok) => {
    s.destroy();
    res.writeHead(ok ? 200 : 503, { "Content-Type": "text/plain", "Cache-Control": "no-store" });
    res.end(ok ? `ok ws=${wsTotal}\n` : "room server not reachable\n");
  };
  s.setTimeout(1500, () => done(false));
  s.on("connect", () => done(true));
  s.on("error", () => done(false));
}

// ------------------------------------------------------------------ optional server supervisor
let child = null;
let stopping = false;
let backoff = 1000;

function splitCmd(cmd) {
  const out = [];
  const re = /"([^"]*)"|(\S+)/g;
  let m;
  while ((m = re.exec(cmd))) out.push(m[1] !== undefined ? m[1] : m[2]);
  return out;
}

function startChild() {
  if (!SPAWN) return;
  const [exe, ...args] = splitCmd(SPAWN);
  const started = Date.now();
  log("starting room server:", SPAWN);
  child = spawn(exe, args, { stdio: ["ignore", "pipe", "pipe"], windowsHide: true });
  const fwd = (stream, sink) => {
    let buf = "";
    stream.on("data", (d) => {
      buf += d.toString();
      let i;
      while ((i = buf.indexOf("\n")) >= 0) {
        const line = buf.slice(0, i).replace(/\r$/, "");
        buf = buf.slice(i + 1);
        if (line.trim()) sink(`[server] ${line.replace(/^\[server\]\s*/, "")}`);
      }
    });
  };
  fwd(child.stdout, (l) => console.log(l));
  fwd(child.stderr, (l) => console.error(l));
  child.on("exit", (code, sig) => {
    child = null;
    if (stopping) return;
    if (Date.now() - started > 60000) backoff = 1000;
    log(`room server exited (code ${code}, signal ${sig}); restarting in ${backoff / 1000}s`);
    setTimeout(startChild, backoff);
    backoff = Math.min(backoff * 2, 30000);
  });
}

function shutdown() {
  stopping = true;
  if (child) child.kill("SIGTERM");
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 3000).unref();
}

// ------------------------------------------------------------------ main
const server = http.createServer((req, res) => {
  if (req.url === "/healthz") return health(res);
  serveStatic(req, res);
});
server.on("upgrade", proxyUpgrade);
server.keepAliveTimeout = 65000;
server.headersTimeout = 70000;
server.listen(PORT, () => {
  log(`http://0.0.0.0:${PORT}  web=${WEB_ROOT}  ws=/ws -> ${BACK_HOST}:${BACK_PORT}`);
  precompressAll();
  startChild();
});
process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
