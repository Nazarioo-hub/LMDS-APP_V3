// Estado persistente do servidor: utilizadores, sessões, serviços, eventos, auditoria e estatísticas.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { EventEmitter } from 'node:events';

const DIR = process.env.DATA_DIR || path.resolve('data');
const FILE = path.join(DIR, 'config.json');
const BACKUP = path.join(DIR, 'config.bak.json');
fs.mkdirSync(DIR, { recursive: true });

const blank = () => ({
  users: [], sessions: [], services: {}, requests: [],
  tmdbKey: '', traktKey: '', omdbKey: '', region: 'PT', language: 'pt-PT', publicUrl: '',
  hookSecret: crypto.randomBytes(16).toString('hex'),
  channels: { ntfyUrl: '', telegramToken: '', telegramChat: '' },
  automation: { pauseOnStream: false, retryFailed: false, schedule: { on: false, from: 8, to: 23, limitMb: 5 } },
  lastSummary: '',
});

function loadConfig() {
  if (!fs.existsSync(FILE)) return blank();
  try {
    const saved = JSON.parse(fs.readFileSync(FILE, 'utf8'));
    const base = blank();
    return { ...base, ...saved, channels: { ...base.channels, ...(saved.channels || {}) },
      automation: { ...base.automation, ...(saved.automation || {}), schedule: { ...base.automation.schedule, ...((saved.automation || {}).schedule || {}) } } };
  } catch (e) {
    // Nunca arrancar "em branco" por cima de uma configuração que existe: isso reabria a instalação a qualquer pessoa.
    console.error(`Não consigo ler ${FILE} (${e.message}).`);
    console.error(`Repõe a cópia ${BACKUP} ou apaga o ficheiro para começar de novo. O servidor não arranca assim.`);
    process.exit(1);
  }
}

function readList(name) {
  try { return JSON.parse(fs.readFileSync(path.join(DIR, name), 'utf8')); } catch { return []; }
}

export const cfg = loadConfig();
export const events = readList('events.json');
export const audit = readList('audit.json');
export const diskSamples = readList('stats.json');
export const bus = new EventEmitter();
bus.setMaxListeners(200);

// Contas criadas antes de existirem papéis: administradores continuam administradores, os outros passam a gestores.
for (const u of cfg.users) if (!u.role) u.role = u.admin ? 'admin' : 'manage';

function writeAtomic(file, data) {
  const tmp = file + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(data, null, 2), { mode: 0o600 });
  fs.renameSync(tmp, file);
}

export function save() {
  if (fs.existsSync(FILE)) { try { fs.copyFileSync(FILE, BACKUP); } catch { /* a cópia é um extra */ } }
  writeAtomic(FILE, cfg);
}

// ---------- utilizadores ----------
export const ROLES = { view: 1, manage: 2, admin: 3 };
const hashPassword = (pass, salt) => crypto.scryptSync(pass, salt, 64).toString('hex');

export function addUser(name, pass, role) {
  name = String(name || '').trim().toLowerCase();
  if (!/^[a-z0-9._-]{2,32}$/.test(name)) throw new Error('Nome de utilizador inválido (2 a 32 letras ou números)');
  if (String(pass || '').length < 8) throw new Error('A palavra-passe precisa de pelo menos 8 caracteres');
  if (!ROLES[role]) throw new Error('Papel desconhecido');
  if (cfg.users.some((u) => u.name === name)) throw new Error('Esse utilizador já existe');
  const salt = crypto.randomBytes(16).toString('hex');
  const user = { name, salt, hash: hashPassword(pass, salt), role };
  cfg.users.push(user);
  try { save(); } catch (e) { cfg.users.pop(); throw e; }
}

export function checkUser(name, pass) {
  const user = cfg.users.find((u) => u.name === String(name || '').trim().toLowerCase());
  // Calcula sempre um hash, para o tempo de resposta não revelar se o utilizador existe.
  const hash = Buffer.from(hashPassword(String(pass || ''), user ? user.salt : 'x'.repeat(32)), 'hex');
  if (!user) return null;
  return crypto.timingSafeEqual(hash, Buffer.from(user.hash, 'hex')) ? user : null;
}

export function setRole(name, role) {
  const user = cfg.users.find((u) => u.name === name);
  if (!user || !ROLES[role]) throw new Error('Utilizador ou papel desconhecido');
  user.role = role;
  save();
}

export function removeUser(name) {
  cfg.users = cfg.users.filter((u) => u.name !== name);
  cfg.sessions = cfg.sessions.filter((s) => s.user !== name);
  save();
}

// ---------- sessões: caducam por inatividade ----------
const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');
const MAX_IDLE = { panel: 12 * 3600e3, app: 30 * 86400e3 };
const expired = (s) => Date.now() - s.lastSeen > (MAX_IDLE[s.kind] || MAX_IDLE.app);

export function createSession(user, device, kind = 'app') {
  const token = crypto.randomBytes(32).toString('base64url');
  cfg.sessions = cfg.sessions.filter((s) => !expired(s));
  cfg.sessions.push({ id: crypto.randomBytes(6).toString('hex'), tokenHash: sha(token), user, kind,
    device: String(device || 'Dispositivo').slice(0, 60), created: Date.now(), lastSeen: Date.now() });
  save();
  return token;
}

export function findSession(token) {
  if (!token) return null;
  const h = sha(token);
  const s = cfg.sessions.find((x) => x.tokenHash === h);
  if (!s) return null;
  if (expired(s)) { removeSession(s.id); return null; }
  const user = cfg.users.find((u) => u.name === s.user);
  if (!user) return null;
  if (Date.now() - s.lastSeen > 3600e3) { s.lastSeen = Date.now(); save(); }
  return { session: s, user };
}

export function removeSession(id) {
  cfg.sessions = cfg.sessions.filter((s) => s.id !== id);
  save();
}

// ---------- códigos de emparelhamento (QR), em memória ----------
const pairCodes = new Map();

export function createPairCode(user) {
  const code = crypto.randomBytes(18).toString('base64url');
  pairCodes.set(code, { user, expires: Date.now() + 5 * 60e3 });
  return code;
}

export function usePairCode(code) {
  const p = pairCodes.get(String(code || ''));
  pairCodes.delete(String(code || ''));
  return p && p.expires > Date.now() ? p.user : null;
}

// ---------- eventos, auditoria e amostras de disco ----------
const dirty = new Set();

export function addEvent(kind, title, text, service) {
  const e = { id: Date.now() + '-' + crypto.randomBytes(3).toString('hex'), time: Date.now(), kind, title, text, service };
  events.unshift(e);
  if (events.length > 200) events.length = 200;
  dirty.add('events');
  bus.emit('event', e);
  return e;
}

export function addAudit(user, action, detail = '') {
  audit.unshift({ time: Date.now(), user, action, detail: String(detail).slice(0, 200) });
  if (audit.length > 500) audit.length = 500;
  dirty.add('audit');
}

export function addDiskSample(disks) {
  diskSamples.push({ t: Date.now(), disks });
  if (diskSamples.length > 400) diskSamples.splice(0, diskSamples.length - 400);
  dirty.add('stats');
}

export function flush() {
  const files = { events: ['events.json', events], audit: ['audit.json', audit], stats: ['stats.json', diskSamples] };
  for (const k of dirty) { try { writeAtomic(path.join(DIR, files[k][0]), files[k][1]); } catch (e) { console.error('Falha a gravar', files[k][0], e.message); } }
  dirty.clear();
}

setInterval(flush, 15e3).unref();
