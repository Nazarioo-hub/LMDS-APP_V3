// Servidor LMDS: autentica a app, guarda as chaves API e fala com os serviços em nome dela.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import QRCode from 'qrcode';
import { cfg, save, events, audit, flush, ROLES, addUser, checkUser, setRole, removeUser, createSession, findSession, removeSession,
  createPairCode, usePairCode, addAudit, addEvent } from './store.js';
import { TYPES, HttpError, svcFetch, health, ping, enabled, enabledOfKind } from './services.js';
import { listDownloads, downloadAction, isDownloader } from './downloads.js';
import * as feat from './features.js';
import * as extras from './extras.js';

const VERSION = '0.3.0';
const PORT = Number(process.env.PORT || 8787);
const TRUST_PROXY = process.env.TRUST_PROXY === '1';
const ADMIN_HTML = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'public', 'admin.html');

// Primeira instalação: ou a conta vem das variáveis de ambiente, ou é preciso o código que aparece nos registos.
let setupCode = '';
if (!cfg.users.length) {
  if (process.env.ADMIN_USER && process.env.ADMIN_PASS) {
    try { addUser(process.env.ADMIN_USER, process.env.ADMIN_PASS, 'admin'); console.log(`Conta de administrador "${process.env.ADMIN_USER}" criada a partir do ambiente.`); }
    catch (e) { console.error('ADMIN_USER/ADMIN_PASS inválidos:', e.message); }
  }
  if (!cfg.users.length) {
    setupCode = crypto.randomBytes(4).toString('hex');
    console.log(`\n  Código de instalação: ${setupCode}\n  Indica-o no painel para criar a conta de administrador.\n`);
  }
}

function send(res, status, data) {
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
  res.end(JSON.stringify(data));
}

function readBody(req, limit = 25 * 1024 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size > limit) { reject(new HttpError(413, 'Pedido demasiado grande')); req.destroy(); } else chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

async function readJson(req) {
  const buf = await readBody(req, 2 * 1024 * 1024);
  if (!buf.length) return {};
  try { return JSON.parse(buf.toString('utf8')); } catch { throw new HttpError(400, 'JSON inválido'); }
}

function clientIp(req) {
  if (TRUST_PROXY && req.headers['x-forwarded-for']) return String(req.headers['x-forwarded-for']).split(',')[0].trim();
  return req.socket.remoteAddress || '';
}

// Trava tentativas de login: conta logo à entrada (antes de ler o corpo), por endereço e por utilizador.
const tries = new Map();
function attempt(key, max, windowMs) {
  const now = Date.now();
  const t = tries.get(key);
  if (!t || t.reset < now) { tries.set(key, { count: 1, reset: now + windowMs }); return; }
  t.count += 1;
  if (t.count > max) throw new HttpError(429, 'Demasiadas tentativas. Espera um pouco e tenta outra vez.');
}
setInterval(() => { const now = Date.now(); for (const [k, t] of tries) if (t.reset < now) tries.delete(k); }, 60e3).unref();

// Só estas partes da API de cada serviço passam pelo proxy: nada que devolva chaves ou configuração.
const ARR_ALLOWED = new Set(['movie', 'moviefile', 'collection', 'series', 'episode', 'episodefile', 'artist', 'album', 'track', 'author', 'book',
  'queue', 'wanted', 'command', 'release', 'rootfolder', 'qualityprofile', 'metadataprofile', 'languageprofile', 'calendar', 'history',
  'tag', 'diskspace', 'health', 'blocklist', 'mediacover']);
const SCRUB = /^\/api\/v[13]\/(release|history|queue|blocklist)(\/|$)/;
const SECRET_FIELDS = new Set(['downloadUrl', 'magnetUrl']);

function proxyAllowed(id, rest) {
  const p = rest.split('?')[0];
  if (TYPES[id].kind === 'arr') {
    const m = /^\/api\/v[13]\/([a-z]+)(\/|$)/.exec(p);
    if (!m) return false;
    return ARR_ALLOWED.has(m[1]) || p.endsWith('/system/status');
  }
  if (id === 'bazarr') return /^\/api\/(movies|episodes|series|badges)(\/|$)/.test(p);
  return false;
}

/** Tira das respostas os links de download, que costumam trazer a chave do indexador. */
function scrub(v) {
  if (Array.isArray(v)) { v.forEach(scrub); return v; }
  if (v && typeof v === 'object') for (const k of Object.keys(v)) { if (SECRET_FIELDS.has(k)) delete v[k]; else scrub(v[k]); }
  return v;
}

async function proxy(req, res, id, rest, user) {
  if (/%2f|%5c/i.test(req.url) || !TYPES[id] || !proxyAllowed(id, rest)) throw new HttpError(403, 'Caminho não permitido');
  const reading = req.method === 'GET' || req.method === 'HEAD';
  if (!reading) { need(user, 'manage'); addAudit(user.name, `${TYPES[id].name}: ${req.method}`, rest.split('?')[0]); }
  const headers = {};
  if (req.headers['content-type']) headers['Content-Type'] = req.headers['content-type'];
  const up = await svcFetch(id, rest, { method: req.method, headers, body: reading ? undefined : await readBody(req), timeout: 90000 });
  let buf = Buffer.from(await up.arrayBuffer());
  const type = up.headers.get('content-type') || 'application/octet-stream';
  if (reading && SCRUB.test(rest.split('?')[0]) && type.includes('json')) {
    try { buf = Buffer.from(JSON.stringify(scrub(JSON.parse(buf.toString('utf8'))))); } catch { /* resposta que não é JSON: segue como veio */ }
  }
  res.writeHead(up.status, { 'Content-Type': type, 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
  res.end(buf);
}

function need(user, role) {
  if ((ROLES[user.role] || 0) < ROLES[role]) throw new HttpError(403, role === 'admin' ? 'Só para administradores' : 'A tua conta só pode consultar. Pede a um gestor.');
}

function adminConfig(req) {
  return {
    version: VERSION, publicUrl: cfg.publicUrl, region: cfg.region, language: cfg.language,
    hasTmdbKey: !!cfg.tmdbKey, hasTraktKey: !!cfg.traktKey, hasOmdbKey: !!cfg.omdbKey,
    hookUrl: `${cfg.publicUrl || `http://${req.headers.host}`}/api/hook/${cfg.hookSecret}`,
    channels: { ntfyUrl: cfg.channels.ntfyUrl, telegramChat: cfg.channels.telegramChat, hasTelegramToken: !!cfg.channels.telegramToken },
    automation: cfg.automation,
    services: Object.entries(TYPES).map(([id, t]) => {
      const s = cfg.services[id] || {};
      return { id, name: t.name, kind: t.kind, fields: t.fields, enabled: !!s.enabled, url: s.url || '', username: s.username || '', hasApiKey: !!s.apiKey, hasPassword: !!s.password };
    }),
    users: cfg.users.map((u) => ({ name: u.name, role: u.role })),
    sessions: cfg.sessions.map((s) => ({ id: s.id, user: s.user, device: s.device, kind: s.kind || 'app', created: s.created, lastSeen: s.lastSeen })),
  };
}

function saveService(id, b) {
  if (!TYPES[id]) throw new HttpError(404, 'Serviço desconhecido');
  const s = (cfg.services[id] ||= {});
  if (b.url !== undefined) {
    const url = String(b.url).trim();
    if (url && !/^https?:\/\/[^\s]+$/i.test(url)) throw new HttpError(400, 'O endereço tem de começar por http:// ou https://');
    s.url = url;
  }
  if (b.enabled !== undefined) s.enabled = !!b.enabled;
  if (b.username !== undefined) s.username = String(b.username);
  // Campo secreto vazio = manter o valor guardado.
  if (b.apiKey) s.apiKey = String(b.apiKey).trim();
  if (b.password) s.password = String(b.password);
  save();
}

function setAutomation(b) {
  const a = cfg.automation;
  if (b.pauseOnStream !== undefined) a.pauseOnStream = !!b.pauseOnStream;
  if (b.retryFailed !== undefined) a.retryFailed = !!b.retryFailed;
  if (b.schedule) {
    const hour = (v, d) => (Number.isInteger(Number(v)) && Number(v) >= 0 && Number(v) <= 23 ? Number(v) : d);
    a.schedule = { on: !!b.schedule.on, from: hour(b.schedule.from, a.schedule.from), to: hour(b.schedule.to, a.schedule.to),
      limitMb: Math.max(1, Math.min(1000, Number(b.schedule.limitMb) || a.schedule.limitMb)) };
  }
  save();
}

const sessionOut = (user, token) => ({ token, user: user.name, role: user.role, admin: user.role === 'admin' });

async function route(req, res) {
  const url = new URL(req.url, 'http://x');
  const p = url.pathname;
  const m = req.method;
  const ip = clientIp(req);

  if (m === 'GET' && (p === '/' || p === '/admin')) {
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY',
      'Referrer-Policy': 'no-referrer', 'Content-Security-Policy': "default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; frame-ancestors 'none'" });
    return res.end(fs.readFileSync(ADMIN_HTML));
  }
  if (m === 'GET' && p === '/health') return send(res, 200, { ok: true });
  if (!p.startsWith('/api/')) throw new HttpError(404, 'Não encontrado');

  // ----- sem sessão -----
  if (m === 'GET' && p === '/api/state') return send(res, 200, { name: 'LMDS', version: VERSION, needsSetup: cfg.users.length === 0 });
  if (m === 'POST' && p === '/api/setup') {
    attempt('setup:' + ip, 10, 60e3);
    if (cfg.users.length) throw new HttpError(403, 'O servidor já está configurado');
    const b = await readJson(req);
    if (!setupCode || String(b.code || '').trim().toLowerCase() !== setupCode) throw new HttpError(403, 'Código de instalação errado. Vê-o nos registos do contentor (docker logs lmds).');
    try { addUser(b.user, b.pass, 'admin'); } catch (e) { throw new HttpError(400, e.message); }
    setupCode = '';
    addAudit(String(b.user), 'Conta de administrador criada');
    return send(res, 200, { ok: true });
  }
  if (m === 'POST' && p === '/api/login') {
    attempt('ip:' + ip, 10, 60e3);
    const b = await readJson(req);
    attempt('user:' + String(b.user || '').toLowerCase().slice(0, 40), 6, 5 * 60e3);
    const user = checkUser(b.user, b.pass);
    if (!user) { addAudit(String(b.user || '?').slice(0, 40), 'Login falhado', ip); throw new HttpError(401, 'Utilizador ou palavra-passe errados'); }
    tries.delete('user:' + user.name);
    addAudit(user.name, 'Login', String(b.device || ''));
    return send(res, 200, sessionOut(user, createSession(user.name, b.device, b.panel ? 'panel' : 'app')));
  }
  if (m === 'POST' && p === '/api/pair') {
    attempt('ip:' + ip, 10, 60e3);
    const b = await readJson(req);
    const name = usePairCode(b.code);
    const user = cfg.users.find((u) => u.name === name);
    if (!user) throw new HttpError(401, 'Código inválido ou expirado. Gera um novo no painel.');
    addAudit(user.name, 'Telemóvel emparelhado', String(b.device || ''));
    return send(res, 200, sessionOut(user, createSession(user.name, b.device)));
  }
  // Um bot do Telegram na mesma máquina pede o código QR com o segredo PAIR_SECRET; sem ele, a rota não existe.
  if (m === 'POST' && p === '/api/bot/paircode' && process.env.PAIR_SECRET) {
    attempt('ip:' + ip, 10, 60e3);
    const given = Buffer.from(String(req.headers['x-pair-secret'] || ''));
    const want = Buffer.from(process.env.PAIR_SECRET);
    if (given.length !== want.length || !crypto.timingSafeEqual(given, want)) throw new HttpError(401, 'Segredo inválido');
    const b = await readJson(req);
    const target = (cfg.users.find((u) => u.name === b.user) || cfg.users.find((u) => u.role === 'admin') || {}).name;
    if (!target) throw new HttpError(400, 'Ainda não há contas no LMDS');
    const base = cfg.publicUrl || `http://${req.headers.host}`;
    const png = await QRCode.toBuffer(JSON.stringify({ u: base, c: createPairCode(target) }), { margin: 2, width: 480 });
    addAudit(target, 'Código QR pedido pelo bot', String(b.from || ''));
    return send(res, 200, { url: base, user: target, png: png.toString('base64') });
  }
  // Webhooks dos serviços: protegidos por um segredo no próprio endereço.
  const hk = /^\/api\/hook\/([a-f0-9]{32})$/.exec(p);
  if (m === 'POST' && hk) {
    if (hk[1] !== cfg.hookSecret) throw new HttpError(403, 'Segredo errado');
    return send(res, 200, extras.hook(await readJson(req)));
  }

  // ----- com sessão -----
  const token = (req.headers.authorization || '').replace(/^Bearer\s+/i, '');
  const auth = findSession(token);
  if (!auth) throw new HttpError(401, 'Sessão inválida');
  const { user, session } = auth;
  const log = (action, detail) => addAudit(user.name, action, detail);

  if (m === 'GET' && p === '/api/me') return send(res, 200, { user: user.name, role: user.role, admin: user.role === 'admin', device: session.device, version: VERSION });
  if (m === 'POST' && p === '/api/logout') { removeSession(session.id); return send(res, 200, { ok: true }); }
  if (m === 'GET' && p === '/api/services') return send(res, 200, await health(url.searchParams.has('fresh')));
  if (m === 'GET' && p === '/api/events/stream') return extras.stream(req, res);
  if (m === 'GET' && p === '/api/events') return send(res, 200, events.slice(0, 100));
  if (p.startsWith('/api/proxy/')) {
    const rest = p.slice('/api/proxy/'.length);
    const cut = rest.indexOf('/');
    if (cut < 0) throw new HttpError(404, 'Não encontrado');
    return proxy(req, res, rest.slice(0, cut), rest.slice(cut) + url.search, user);
  }
  if (m === 'GET' && p === '/api/downloads') {
    return send(res, 200, enabledOfKind('usenet', 'torrent').map((id) => ({ id, name: TYPES[id].name, kind: TYPES[id].kind })));
  }
  const dl = /^\/api\/downloads\/([a-z]+)(\/action)?$/.exec(p);
  if (dl && isDownloader(dl[1])) {
    if (!enabled(dl[1])) throw new HttpError(404, 'Cliente não configurado');
    if (m === 'GET' && !dl[2]) return send(res, 200, await listDownloads(dl[1]));
    if (m === 'POST' && dl[2]) {
      need(user, 'manage');
      const b = await readJson(req);
      log(`${TYPES[dl[1]].name}: ${String(b.action)}`, String(b.id || b.url || b.value || ''));
      return send(res, 200, await downloadAction(dl[1], b));
    }
  }
  if (m === 'GET' && p === '/api/dashboard') return send(res, 200, await extras.dashboardAll());
  if (m === 'GET' && p === '/api/discover') return send(res, 200, await feat.discover(url.searchParams.get('list')));
  if (m === 'POST' && p === '/api/discover/add') {
    const b = await readJson(req);
    if ((ROLES[user.role] || 0) < ROLES.manage) {
      // Contas de consulta não adicionam: deixam um pedido para um gestor aprovar.
      const tmdbId = Number(b.tmdbId);
      if (!tmdbId) throw new HttpError(400, 'Falta o identificador');
      const type = b.type === 'tv' ? 'tv' : 'movie';
      if (!cfg.requests.some((r) => r.tmdbId === tmdbId && r.type === type)) {
        if (cfg.requests.length >= 200) throw new HttpError(429, 'Há demasiados pedidos por aprovar');
        cfg.requests.push({ id: crypto.randomBytes(5).toString('hex'), user: user.name, type, tmdbId, title: String(b.title || '').slice(0, 120), poster: /^https:\/\/image\.tmdb\.org\//.test(String(b.poster || '')) ? b.poster : null, created: Date.now() });
        save();
        addEvent('pedido', 'Novo pedido', `${user.name} pediu ${String(b.title || 'um título').slice(0, 120)}`);
      }
      return send(res, 200, { ok: true, requested: true });
    }
    log('Adicionar à biblioteca', `${b.type}:${b.tmdbId}`);
    return send(res, 200, await feat.discoverAdd(b));
  }
  if (m === 'GET' && p === '/api/catalog/options') return send(res, 200, await feat.catalogOptions(url.searchParams.get('type')));
  if (m === 'GET' && p === '/api/catalog') return send(res, 200, await feat.catalog(Object.fromEntries(url.searchParams)));
  if (m === 'GET' && p === '/api/title') return send(res, 200, await extras.title(url.searchParams.get('type'), url.searchParams.get('id')));
  if (m === 'GET' && p === '/api/diagnose') return send(res, 200, await extras.diagnose(url.searchParams.get('service'), url.searchParams.get('id')));
  if (m === 'GET' && p === '/api/calendar') {
    const start = url.searchParams.get('start') || new Date().toISOString();
    const end = url.searchParams.get('end') || new Date(Date.now() + 14 * 86400e3).toISOString();
    return send(res, 200, await feat.calendar(start, end));
  }
  if (m === 'GET' && p === '/api/search') return send(res, 200, await feat.search(url.searchParams.get('q')));
  if (m === 'POST' && p === '/api/search/grab') { need(user, 'manage'); const b = await readJson(req); log('Enviar resultado para download', ''); return send(res, 200, await feat.grab(b)); }
  if (m === 'GET' && p === '/api/activity') return send(res, 200, await extras.activityAll());
  if (m === 'GET' && p === '/api/requests') {
    const own = cfg.requests.map((r) => ({ id: 'l-' + r.id, type: r.type, title: r.title || 'Pedido', year: '', user: r.user, created: new Date(r.created).toISOString(), poster: r.poster, source: 'LMDS' }));
    const outside = await feat.requests().catch(() => []);
    return send(res, 200, [...own, ...outside.map((r) => ({ ...r, source: 'Overseerr' }))]);
  }
  const rq = /^\/api\/requests\/([\w-]+)\/(approve|decline)$/.exec(p);
  if (m === 'POST' && rq) {
    need(user, 'manage');
    log(rq[2] === 'approve' ? 'Pedido aprovado' : 'Pedido recusado', rq[1]);
    if (rq[1].startsWith('l-')) {
      const r = cfg.requests.find((x) => 'l-' + x.id === rq[1]);
      if (!r) throw new HttpError(404, 'Pedido já tratado');
      if (rq[2] === 'approve') await feat.discoverAdd({ type: r.type, tmdbId: r.tmdbId });
      cfg.requests = cfg.requests.filter((x) => x !== r);
      save();
      return send(res, 200, { ok: true });
    }
    return send(res, 200, await feat.requestAction(rq[1], rq[2]));
  }
  if (m === 'GET' && p === '/api/unraid') return send(res, 200, await feat.unraid());
  if (m === 'POST' && p === '/api/unraid/action') { need(user, 'manage'); const b = await readJson(req); log(`Unraid: ${String(b.action)}`, String(b.id || '')); return send(res, 200, await feat.unraidAction(b)); }
  if (m === 'GET' && p === '/api/stats/disk') return send(res, 200, await extras.diskStats());
  if (m === 'GET' && p === '/api/automation') return send(res, 200, cfg.automation);
  if (m === 'PUT' && p === '/api/automation') { need(user, 'admin'); setAutomation(await readJson(req)); log('Automação alterada', ''); return send(res, 200, cfg.automation); }

  // ----- só administradores -----
  if (p.startsWith('/api/admin/')) {
    need(user, 'admin');
    if (m === 'GET' && p === '/api/admin/config') return send(res, 200, adminConfig(req));
    if (m === 'GET' && p === '/api/admin/audit') return send(res, 200, audit.slice(0, 200));
    const sv = /^\/api\/admin\/service\/([a-z]+)$/.exec(p);
    if (m === 'PUT' && sv) { saveService(sv[1], await readJson(req)); log('Serviço alterado', sv[1]); return send(res, 200, { ok: true }); }
    const ts = /^\/api\/admin\/test\/([a-z]+)$/.exec(p);
    if (m === 'POST' && ts && TYPES[ts[1]]) return send(res, 200, enabled(ts[1]) ? await ping(ts[1]) : { ok: false, error: 'Ativa o serviço e indica o endereço' });
    if (m === 'PUT' && p === '/api/admin/settings') {
      const b = await readJson(req);
      if (b.tmdbKey) cfg.tmdbKey = String(b.tmdbKey).trim();
      if (b.traktKey) cfg.traktKey = String(b.traktKey).trim();
      if (b.omdbKey) cfg.omdbKey = String(b.omdbKey).trim();
      if (b.region) cfg.region = String(b.region).toUpperCase().slice(0, 2);
      if (b.language) cfg.language = String(b.language).slice(0, 5);
      if (b.publicUrl !== undefined) cfg.publicUrl = String(b.publicUrl).trim().replace(/\/+$/, '');
      if (b.ntfyUrl !== undefined) {
        const u = String(b.ntfyUrl).trim();
        if (u && !/^https?:\/\/[^\s]+$/i.test(u)) throw new HttpError(400, 'O endereço do ntfy tem de começar por http:// ou https://');
        cfg.channels.ntfyUrl = u;
      }
      if (b.telegramToken) cfg.channels.telegramToken = String(b.telegramToken).trim();
      if (b.telegramChat !== undefined) cfg.channels.telegramChat = String(b.telegramChat).trim();
      save();
      log('Definições alteradas', '');
      return send(res, 200, { ok: true });
    }
    if (m === 'POST' && p === '/api/admin/channels/test') return send(res, 200, await extras.testChannels());
    if (m === 'POST' && p === '/api/admin/paircode') {
      const b = await readJson(req);
      const target = cfg.users.find((u) => u.name === b.user) ? b.user : user.name;
      const base = cfg.publicUrl || `http://${req.headers.host}`;
      const payload = JSON.stringify({ u: base, c: createPairCode(target) });
      log('Código QR gerado', target);
      return send(res, 200, { url: base, user: target, qr: await QRCode.toDataURL(payload, { margin: 2, width: 320 }) });
    }
    if (m === 'POST' && p === '/api/admin/users') {
      const b = await readJson(req);
      try { addUser(b.name, b.pass, ROLES[b.role] ? b.role : 'view'); } catch (e) { throw new HttpError(400, e.message); }
      log('Utilizador criado', `${b.name} (${b.role})`);
      return send(res, 200, { ok: true });
    }
    const du = /^\/api\/admin\/users\/([a-z0-9._-]+)$/.exec(p);
    if (du && m === 'PUT') {
      const b = await readJson(req);
      if (du[1] === user.name) throw new HttpError(400, 'Não podes mudar o teu próprio papel');
      try { setRole(du[1], b.role); } catch (e) { throw new HttpError(400, e.message); }
      log('Papel alterado', `${du[1]} → ${b.role}`);
      return send(res, 200, { ok: true });
    }
    if (du && m === 'DELETE') {
      if (du[1] === user.name) throw new HttpError(400, 'Não podes apagar a tua própria conta');
      removeUser(du[1]);
      log('Utilizador apagado', du[1]);
      return send(res, 200, { ok: true });
    }
    const ds = /^\/api\/admin\/sessions\/([a-f0-9]+)$/.exec(p);
    if (m === 'DELETE' && ds) { removeSession(ds[1]); log('Sessão revogada', ds[1]); return send(res, 200, { ok: true }); }
    if (m === 'GET' && p === '/api/admin/backup') { log('Cópia de segurança exportada', ''); return send(res, 200, { lmdsBackup: 1, version: VERSION, date: new Date().toISOString(), config: { ...cfg, sessions: [] } }); }
    if (m === 'POST' && p === '/api/admin/restore') {
      const b = await readJson(req);
      const c = b && b.lmdsBackup === 1 ? b.config : null;
      if (!c || !Array.isArray(c.users) || !c.users.some((u) => u.role === 'admin' || u.admin) || typeof c.services !== 'object') throw new HttpError(400, 'Este ficheiro não é uma cópia de segurança válida do LMDS');
      for (const k of Object.keys(cfg)) if (k !== 'sessions') delete cfg[k];
      Object.assign(cfg, c, { sessions: cfg.sessions.filter((s) => c.users.some((u) => u.name === s.user)) });
      for (const u of cfg.users) if (!u.role) u.role = u.admin ? 'admin' : 'manage';
      cfg.requests ||= []; cfg.channels ||= { ntfyUrl: '', telegramToken: '', telegramChat: '' };
      cfg.automation ||= { pauseOnStream: false, retryFailed: false, schedule: { on: false, from: 8, to: 23, limitMb: 5 } };
      save();
      log('Cópia de segurança reposta', '');
      return send(res, 200, { ok: true });
    }
  }
  throw new HttpError(404, 'Não encontrado');
}

const server = http.createServer((req, res) => {
  const asked = String(req.headers['x-lang'] || '');
  feat.reqLang.run(/^[a-z]{2}(-[A-Z]{2})?$/.test(asked) ? asked : '', () => route(req, res)).catch((e) => {
    const status = e instanceof HttpError ? e.status : 500;
    if (status === 500) console.error(e);
    if (!res.headersSent) send(res, status, { error: status === 500 ? 'Erro interno do servidor' : e.message });
    else res.end();
  });
});
server.listen(PORT, () => {
  console.log(`LMDS ${VERSION} à escuta na porta ${PORT}`);
  feat.startPolling();
  extras.startAutomation();
});

// Paragem limpa: grava o que estiver pendente e fecha logo (o "docker stop" deixa de esperar 10 s).
for (const sig of ['SIGTERM', 'SIGINT']) {
  process.on(sig, () => { flush(); server.close(); setTimeout(() => process.exit(0), 200).unref(); });
}
