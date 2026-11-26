// Definição dos serviços e chamadas autenticadas. As credenciais nunca saem daqui.
import { cfg } from './store.js';

export class HttpError extends Error {
  constructor(status, message) { super(message); this.status = status; }
}

// kind: arr (biblioteca), usenet/torrent (downloads), outros.
export const TYPES = {
  radarr: { name: 'Radarr', kind: 'arr', auth: 'header', header: 'X-Api-Key', api: '/api/v3', fields: ['url', 'apiKey'] },
  sonarr: { name: 'Sonarr', kind: 'arr', auth: 'header', header: 'X-Api-Key', api: '/api/v3', fields: ['url', 'apiKey'] },
  lidarr: { name: 'Lidarr', kind: 'arr', auth: 'header', header: 'X-Api-Key', api: '/api/v1', fields: ['url', 'apiKey'] },
  readarr: { name: 'Readarr', kind: 'arr', auth: 'header', header: 'X-Api-Key', api: '/api/v1', fields: ['url', 'apiKey'] },
  bazarr: { name: 'Bazarr', kind: 'subs', auth: 'header', header: 'X-API-KEY', fields: ['url', 'apiKey'] },
  prowlarr: { name: 'Prowlarr', kind: 'indexer', auth: 'header', header: 'X-Api-Key', api: '/api/v1', fields: ['url', 'apiKey'] },
  jackett: { name: 'Jackett', kind: 'indexer', auth: 'query', param: 'apikey', fields: ['url', 'apiKey'] },
  sabnzbd: { name: 'SABnzbd', kind: 'usenet', auth: 'query', param: 'apikey', fields: ['url', 'apiKey'] },
  nzbget: { name: 'NZBGet', kind: 'usenet', auth: 'basic', fields: ['url', 'username', 'password'] },
  qbittorrent: { name: 'qBittorrent', kind: 'torrent', auth: 'qbit', fields: ['url', 'username', 'password'] },
  deluge: { name: 'Deluge', kind: 'torrent', auth: 'deluge', fields: ['url', 'password'] },
  transmission: { name: 'Transmission', kind: 'torrent', auth: 'transmission', fields: ['url', 'username', 'password'] },
  rtorrent: { name: 'rTorrent', kind: 'torrent', auth: 'basic', fields: ['url', 'username', 'password'] },
  tautulli: { name: 'Tautulli', kind: 'activity', auth: 'query', param: 'apikey', fields: ['url', 'apiKey'] },
  overseerr: { name: 'Overseerr', kind: 'requests', auth: 'header', header: 'X-Api-Key', fields: ['url', 'apiKey'] },
  jellyseerr: { name: 'Jellyseerr', kind: 'requests', auth: 'header', header: 'X-Api-Key', fields: ['url', 'apiKey'] },
  jellyfin: { name: 'Jellyfin', kind: 'media', auth: 'mediabrowser', fields: ['url', 'apiKey'] },
  emby: { name: 'Emby', kind: 'media', auth: 'header', header: 'X-Emby-Token', fields: ['url', 'apiKey'] },
  plex: { name: 'Plex', kind: 'media', auth: 'query', param: 'X-Plex-Token', fields: ['url', 'apiKey'] },
  unraid: { name: 'Unraid', kind: 'server', auth: 'header', header: 'x-api-key', fields: ['url', 'apiKey'] },
};

export const enabled = (id) => !!(TYPES[id] && cfg.services[id] && cfg.services[id].enabled && cfg.services[id].url);
export const enabledOfKind = (...kinds) => Object.keys(TYPES).filter((id) => kinds.includes(TYPES[id].kind) && enabled(id));

const runtime = {}; // cookies e ids de sessão por serviço

function cookiesOf(res) {
  return res.headers.getSetCookie().map((c) => c.split(';')[0]).join('; ');
}

async function qbitLogin(st, svc, base) {
  const res = await fetch(base + '/api/v2/auth/login', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded', Referer: base },
    body: new URLSearchParams({ username: svc.username || '', password: svc.password || '' }),
    signal: AbortSignal.timeout(15000),
  });
  const cookie = cookiesOf(res);
  if (!res.ok || !cookie) throw new HttpError(502, 'qBittorrent: início de sessão recusado');
  st.cookie = cookie;
}

async function delugeLogin(st, svc, base) {
  const res = await fetch(base + '/json', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ method: 'auth.login', params: [svc.password || ''], id: 1 }),
    signal: AbortSignal.timeout(15000),
  });
  const body = await res.json().catch(() => ({}));
  const cookie = cookiesOf(res);
  if (!body.result || !cookie) throw new HttpError(502, 'Deluge: palavra-passe recusada');
  st.cookie = cookie;
}

/** Faz um pedido a um serviço configurado, juntando as credenciais. */
export async function svcFetch(id, rest = '', opts = {}, retry = true) {
  const t = TYPES[id];
  const svc = cfg.services[id];
  if (!enabled(id)) throw new HttpError(404, `${t ? t.name : id}: serviço não configurado`);
  const base = svc.url.replace(/\/+$/, '');
  let url = rest ? base + (rest.startsWith('/') ? rest : '/' + rest) : base;
  const headers = { ...(opts.headers || {}) };
  const st = (runtime[id] ||= {});

  if (t.auth === 'header') headers[t.header] = svc.apiKey || '';
  // O Jellyfin 12 deixou de aceitar o X-Emby-Token; este cabeçalho funciona desde a 10.x.
  if (t.auth === 'mediabrowser') headers.Authorization = `MediaBrowser Token="${svc.apiKey || ''}"`;
  if (t.auth === 'query') url += (url.includes('?') ? '&' : '?') + t.param + '=' + encodeURIComponent(svc.apiKey || '');
  if ((t.auth === 'basic' || t.auth === 'transmission') && (svc.username || svc.password)) {
    headers.Authorization = 'Basic ' + Buffer.from(`${svc.username || ''}:${svc.password || ''}`).toString('base64');
  }
  if (t.auth === 'transmission' && st.sid) headers['X-Transmission-Session-Id'] = st.sid;
  if (t.auth === 'qbit') {
    if (!st.cookie) await qbitLogin(st, svc, base);
    headers.Cookie = st.cookie; headers.Referer = base;
  }
  if (t.auth === 'deluge') {
    if (!st.cookie) await delugeLogin(st, svc, base);
    headers.Cookie = st.cookie;
  }

  let res;
  try {
    res = await fetch(url, { method: opts.method || 'GET', headers, body: opts.body, signal: AbortSignal.timeout(opts.timeout || 25000) });
  } catch (e) {
    throw new HttpError(502, `${t.name}: sem resposta (${e.cause?.code || e.name})`);
  }
  if (retry && t.auth === 'transmission' && res.status === 409) {
    st.sid = res.headers.get('x-transmission-session-id');
    return svcFetch(id, rest, opts, false);
  }
  if (retry && (t.auth === 'qbit' || t.auth === 'deluge') && (res.status === 401 || res.status === 403)) {
    st.cookie = null;
    return svcFetch(id, rest, opts, false);
  }
  return res;
}

export async function svcJson(id, rest, opts = {}) {
  const res = await svcFetch(id, rest, opts);
  if (!res.ok) throw new HttpError(502, `${TYPES[id].name}: erro ${res.status}`);
  const text = await res.text();
  try { return text ? JSON.parse(text) : null; } catch { throw new HttpError(502, `${TYPES[id].name}: resposta inesperada`); }
}

export const postJson = (id, rest, data, method = 'POST') =>
  svcJson(id, rest, { method, headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data) });

/** JSON-RPC do Deluge; volta a autenticar se a sessão caducou. */
export async function delugeRpc(method, params = [], retry = true) {
  const body = await postJson('deluge', '/json', { method, params, id: 1 });
  if (body && body.error) {
    if (retry && body.error.code === 1) { (runtime.deluge ||= {}).cookie = null; return delugeRpc(method, params, false); }
    throw new HttpError(502, 'Deluge: ' + (body.error.message || 'erro'));
  }
  return body ? body.result : null;
}

export async function nzbgetRpc(method, params = []) {
  const body = await postJson('nzbget', '/jsonrpc', { method, params, id: 1 });
  if (body && body.error) throw new HttpError(502, 'NZBGet: ' + (body.error.message || 'erro'));
  return body ? body.result : null;
}

export async function transmissionRpc(method, args = {}) {
  const body = await postJson('transmission', '/transmission/rpc', { method, arguments: args });
  if (!body || body.result !== 'success') throw new HttpError(502, 'Transmission: ' + ((body && body.result) || 'erro'));
  return body.arguments || {};
}

// ---------- XML-RPC mínimo para o rTorrent ----------
const esc = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

export async function rtorrentCall(method, params = []) {
  const xml = `<?xml version="1.0"?><methodCall><methodName>${method}</methodName><params>` +
    params.map((p) => `<param><value>${typeof p === 'number' ? `<i8>${p}</i8>` : `<string>${esc(p)}</string>`}</value></param>`).join('') +
    '</params></methodCall>';
  const res = await svcFetch('rtorrent', '', { method: 'POST', headers: { 'Content-Type': 'text/xml' }, body: xml });
  const text = await res.text();
  if (!res.ok || text.includes('<fault>')) throw new HttpError(502, 'rTorrent: erro na chamada ' + method);
  return text;
}

/** Lê a resposta de um d.multicall2: devolve uma lista de linhas, cada uma com os seus valores. */
export function parseRtorrentRows(xml) {
  const rows = [];
  const rowRe = /<value>\s*<array>\s*<data>([\s\S]*?)<\/data>\s*<\/array>\s*<\/value>/g;
  const outer = xml.replace(/^[\s\S]*?<array>\s*<data>/, '');
  let m;
  while ((m = rowRe.exec(outer))) {
    const vals = [];
    const valRe = /<value>\s*(?:<(string|i8|i4|int)>([\s\S]*?)<\/\1>|([^<]*))\s*<\/value>/g;
    let v;
    while ((v = valRe.exec(m[1]))) {
      const raw = v[2] !== undefined ? v[2] : v[3];
      vals.push(v[1] && v[1] !== 'string' ? Number(raw) : raw.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&'));
    }
    rows.push(vals);
  }
  return rows;
}

// ---------- estado de cada serviço ----------
const PING = {
  radarr: () => svcJson('radarr', '/api/v3/system/status'),
  sonarr: () => svcJson('sonarr', '/api/v3/system/status'),
  lidarr: () => svcJson('lidarr', '/api/v1/system/status'),
  readarr: () => svcJson('readarr', '/api/v1/system/status'),
  prowlarr: () => svcJson('prowlarr', '/api/v1/system/status'),
  bazarr: () => svcJson('bazarr', '/api/system/status'),
  jackett: async () => {
    const res = await svcFetch('jackett', '/api/v2.0/indexers/all/results/torznab/api?t=caps');
    if (!res.ok) throw new HttpError(502, 'Jackett: erro ' + res.status);
  },
  sabnzbd: async () => {
    const r = await svcJson('sabnzbd', '/api?mode=queue&limit=1&output=json');
    if (!r || !r.queue) throw new HttpError(502, 'SABnzbd: chave API recusada');
  },
  nzbget: () => nzbgetRpc('version'),
  qbittorrent: async () => {
    const res = await svcFetch('qbittorrent', '/api/v2/app/version');
    if (!res.ok) throw new HttpError(502, 'qBittorrent: erro ' + res.status);
  },
  deluge: () => delugeRpc('web.connected'),
  transmission: () => transmissionRpc('session-get', { fields: ['version'] }),
  rtorrent: () => rtorrentCall('system.client_version'),
  tautulli: async () => {
    const r = await svcJson('tautulli', '/api/v2?cmd=status');
    if (!r || !r.response || r.response.result !== 'success') throw new HttpError(502, 'Tautulli: chave API recusada');
  },
  overseerr: () => svcJson('overseerr', '/api/v1/request/count'),
  jellyseerr: () => svcJson('jellyseerr', '/api/v1/request/count'),
  jellyfin: () => svcJson('jellyfin', '/System/Info'),
  emby: () => svcJson('emby', '/System/Info'),
  plex: () => svcJson('plex', '/status/sessions', { headers: { Accept: 'application/json' } }),
  unraid: async () => {
    const r = await postJson('unraid', '/graphql', { query: '{ __typename }' });
    if (!r || r.errors) throw new HttpError(502, 'Unraid: chave API recusada');
  },
};

export async function ping(id) {
  try { await PING[id](); return { ok: true }; } catch (e) { return { ok: false, error: e.message }; }
}

let healthCache = { time: 0, data: null };

/** Estado de todos os serviços, com cache de 30 s. */
export async function health(force = false) {
  if (!force && healthCache.data && Date.now() - healthCache.time < 30e3) return healthCache.data;
  const ids = Object.keys(TYPES);
  const results = await Promise.all(ids.map((id) => (enabled(id) ? ping(id) : null)));
  const data = ids.map((id, i) => ({
    id, name: TYPES[id].name, kind: TYPES[id].kind, enabled: enabled(id),
    ok: results[i] ? results[i].ok : false, error: results[i] ? results[i].error || null : null,
  }));
  healthCache = { time: Date.now(), data };
  return data;
}
