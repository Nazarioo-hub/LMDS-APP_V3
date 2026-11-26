// Funcionalidades que juntam vários serviços: novidades, calendário, pesquisa, atividade, pedidos, servidor e eventos.
import crypto from 'node:crypto';
import { AsyncLocalStorage } from 'node:async_hooks';
import { cfg, addEvent, events } from './store.js';
import { svcJson, postJson, enabled, enabledOfKind, health, HttpError, TYPES } from './services.js';
import { listDownloads, downloadAction, isDownloader } from './downloads.js';

const safe = (p, fallback = null) => p.catch(() => fallback);

// Idioma pedido pela app em cada pedido (cabeçalho X-Lang); sem ele vale o do painel.
export const reqLang = new AsyncLocalStorage();
export const lang = () => reqLang.getStore() || cfg.language;

// ---------- cache em memória, para não repetir pedidos ao TMDB e ao Trakt ----------
const cache = new Map();
export async function cached(key, ttl, fn) {
  const c = cache.get(key);
  if (c && Date.now() - c.time < ttl) return c.data;
  const data = await fn();
  cache.set(key, { time: Date.now(), data });
  if (cache.size > 3000) cache.delete(cache.keys().next().value);
  return data;
}

const TMDB_URL = process.env.TMDB_URL || 'https://api.themoviedb.org/3';
const TRAKT_URL = process.env.TRAKT_URL || 'https://api.trakt.tv';

// ---------- novidades e catálogo (TMDB) ----------
export async function tmdb(path, params = {}) {
  if (!cfg.tmdbKey) throw new HttpError(400, 'Falta a chave do TMDB no painel do servidor');
  const qs = new URLSearchParams({ language: lang(), region: cfg.region, ...params });
  const headers = {};
  if (cfg.tmdbKey.length > 40) headers.Authorization = 'Bearer ' + cfg.tmdbKey; else qs.set('api_key', cfg.tmdbKey);
  const res = await fetch(`${TMDB_URL}${path}?${qs}`, { headers, signal: AbortSignal.timeout(15000) });
  if (!res.ok) throw new HttpError(502, 'TMDB: erro ' + res.status);
  return res.json();
}

const LISTS = {
  upcoming: ['/movie/upcoming', 'movie'], now: ['/movie/now_playing', 'movie'],
  trending: ['/trending/movie/week', 'movie'], tv: ['/tv/on_the_air', 'tv'],
};

let libCache = { time: 0, movies: new Set(), shows: new Set() };

export async function libraryIds() {
  if (Date.now() - libCache.time < 120e3) return libCache;
  const [movies, shows] = await Promise.all([
    enabled('radarr') ? safe(svcJson('radarr', '/api/v3/movie'), []) : [],
    enabled('sonarr') ? safe(svcJson('sonarr', '/api/v3/series'), []) : [],
  ]);
  libCache = { time: Date.now(), movies: new Set(movies.map((m) => m.tmdbId)), shows: new Set(shows.map((s) => s.tmdbId).filter(Boolean)) };
  return libCache;
}

export async function discover(list) {
  const def = LISTS[list] || LISTS.upcoming;
  const [data, lib] = await Promise.all([tmdb(def[0]), libraryIds()]);
  return (data.results || []).map((r) => norm(r, def[1], lib));
}

const img = (p, size) => (p ? `https://image.tmdb.org/t/p/${size}${p}` : null);

export function norm(r, type, lib) {
  return {
    tmdbId: r.id, type, title: r.title || r.name || '', date: r.release_date || r.first_air_date || null,
    overview: r.overview || '', vote: r.vote_average || 0, poster: img(r.poster_path, 'w342'), backdrop: img(r.backdrop_path, 'w780'),
    inLibrary: type === 'movie' ? lib.movies.has(r.id) : lib.shows.has(r.id),
  };
}

// ---------- catálogo completo: filtros por plataforma, género, ano e ordenação ----------
const digits = (v) => String(v ?? '').replace(/[^\d|,]/g, '');

/** Plataformas de streaming do país configurado e géneros, para os filtros da app. */
export async function catalogOptions(type) {
  const t = type === 'tv' ? 'tv' : 'movie';
  const data = await cached(`options-${t}-${cfg.region}-${lang()}`, 6 * 3600e3, async () => {
    const [prov, gen] = await Promise.all([tmdb(`/watch/providers/${t}`, { watch_region: cfg.region }), tmdb(`/genre/${t}/list`)]);
    const order = (p) => (p.display_priorities && p.display_priorities[cfg.region] != null ? p.display_priorities[cfg.region] : p.display_priority ?? 999);
    return {
      providers: (prov.results || []).sort((a, b) => order(a) - order(b)).slice(0, 40).map((p) => ({ id: p.provider_id, name: p.provider_name, logo: img(p.logo_path, 'w92') })),
      genres: (gen.genres || []).map((g) => ({ id: g.id, name: g.name })),
    };
  });
  return { ...data, region: cfg.region, hasTrakt: !!cfg.traktKey };
}

async function trakt(path) {
  const res = await fetch(TRAKT_URL + path, {
    headers: { 'Content-Type': 'application/json', 'trakt-api-version': '2', 'trakt-api-key': cfg.traktKey, 'User-Agent': 'LMDS/0.2' },
    signal: AbortSignal.timeout(15000),
  });
  if (!res.ok) throw new HttpError(502, 'Trakt: erro ' + res.status);
  return res.json();
}

const TRAKT_LISTS = { trending: 'trending', popular: 'popular', anticipated: 'anticipated', watched: 'watched/weekly' };

/** Listas do Trakt: só trazem identificadores, por isso os cartazes e a sinopse vêm do TMDB. */
async function traktList(t, kind, page, lib) {
  if (!cfg.traktKey) throw new HttpError(400, 'Falta a chave do Trakt no painel do servidor');
  if (!TRAKT_LISTS[kind]) throw new HttpError(400, 'Lista desconhecida');
  const base = t === 'tv' ? 'shows' : 'movies';
  const list = await cached(`trakt-${base}-${kind}-${page}`, 15 * 60e3, () => trakt(`/${base}/${TRAKT_LISTS[kind]}?page=${page}&limit=20`));
  const ids = list.map((x) => ((x.movie || x.show || x).ids || {}).tmdb).filter(Boolean);
  const details = await Promise.all(ids.map((id) => safe(cached(`tmdb-${t}-${id}-${lang()}`, 24 * 3600e3, () => tmdb(`/${t}/${id}`)))));
  return { page, totalPages: list.length >= 20 ? page + 1 : page, total: 0, items: details.filter(Boolean).map((r) => norm(r, t, lib)) };
}

/** "Para ti": recomendações do TMDB a partir de títulos que já tens, sem repetir o que está na biblioteca. */
async function forYou(t, lib) {
  const ids = [...(t === 'tv' ? lib.shows : lib.movies)].filter(Boolean);
  if (!ids.length) return { page: 1, totalPages: 1, total: 0, items: [] };
  // A semente muda uma vez por dia, para a lista variar sem saltar a cada abertura.
  const day = Math.floor(Date.now() / 86400e3);
  const seeds = [...ids].sort((a, b) => ((a * 7919 + day * 104729) % 1009) - ((b * 7919 + day * 104729) % 1009)).slice(0, 6);
  const lists = await Promise.all(seeds.map((id) => safe(cached(`rec-${t}-${id}-${lang()}`, 24 * 3600e3, () => tmdb(`/${t}/${id}/recommendations`)), { results: [] })));
  const seen = new Map();
  for (const r of lists.flatMap((l) => l.results || [])) {
    const have = t === 'tv' ? lib.shows.has(r.id) : lib.movies.has(r.id);
    if (have) continue;
    const cur = seen.get(r.id);
    seen.set(r.id, { r, hits: cur ? cur.hits + 1 : 1 });
  }
  const items = [...seen.values()].sort((a, b) => b.hits - a.hits || (b.r.popularity || 0) - (a.r.popularity || 0)).slice(0, 60).map((x) => norm(x.r, t, lib));
  return { page: 1, totalPages: 1, total: items.length, items };
}

export async function catalog(p) {
  const t = p.type === 'tv' ? 'tv' : 'movie';
  const page = Math.max(1, Math.min(500, Number(p.page) || 1));
  const lib = await libraryIds();
  const q = String(p.q || '').trim();
  let data;
  if (q) {
    data = await tmdb(`/search/${t}`, { query: q, page, include_adult: 'false' });
  } else if (String(p.source || '').startsWith('trakt:')) {
    return traktList(t, String(p.source).slice(6), page, lib);
  } else if (p.source === 'foryou') {
    return forYou(t, lib);
  } else {
    const dateField = t === 'tv' ? 'first_air_date' : 'primary_release_date';
    const params = { page, include_adult: 'false', watch_region: cfg.region, sort_by: 'popularity.desc' };
    if (p.sort === 'rating') { params.sort_by = 'vote_average.desc'; params['vote_count.gte'] = 300; }
    if (p.sort === 'recent') { params.sort_by = `${dateField}.desc`; params[`${dateField}.lte`] = new Date().toISOString().slice(0, 10); params['vote_count.gte'] = 20; }
    if (digits(p.provider)) { params.with_watch_providers = digits(p.provider); params.with_watch_monetization_types = 'flatrate|free|ads'; }
    if (digits(p.genre)) params.with_genres = digits(p.genre);
    if (digits(p.year)) params[t === 'tv' ? 'first_air_date_year' : 'primary_release_year'] = digits(p.year).slice(0, 4);
    data = await cached(`discover-${t}-${JSON.stringify(params)}-${lang()}`, 10 * 60e3, () => tmdb(`/discover/${t}`, params));
  }
  return { page: data.page || page, totalPages: Math.min(data.total_pages || 1, 500), total: data.total_results || 0, items: (data.results || []).map((r) => norm(r, t, lib)) };
}

export async function discoverAdd({ type, tmdbId, qualityProfileId }) {
  const id = Number(tmdbId);
  if (!id) throw new HttpError(400, 'Falta o identificador');
  // Perfil escolhido na app; sem escolha (ou um id que já não existe) fica o primeiro criado pelo utilizador.
  const BUILT_IN = new Set(['any', 'sd', 'hd-720p', 'hd-1080p', 'ultra-hd', 'hd - 720p/1080p']);
  const pick = (profiles) => (profiles.find((p) => p.id === Number(qualityProfileId))
    || profiles.find((p) => !BUILT_IN.has(String(p.name).toLowerCase())) || profiles[0]).id;
  if (type === 'tv') {
    const [found, roots, profiles] = await Promise.all([
      svcJson('sonarr', '/api/v3/series/lookup?term=' + encodeURIComponent('tmdb:' + id)),
      svcJson('sonarr', '/api/v3/rootfolder'), svcJson('sonarr', '/api/v3/qualityprofile'),
    ]);
    if (!found.length || !roots.length || !profiles.length) throw new HttpError(502, 'Sonarr: série, pasta ou perfil em falta');
    await postJson('sonarr', '/api/v3/series', { ...found[0], rootFolderPath: roots[0].path, qualityProfileId: pick(profiles),
      monitored: true, seasonFolder: true, addOptions: { searchForMissingEpisodes: true } });
  } else {
    const [movie, roots, profiles] = await Promise.all([
      svcJson('radarr', '/api/v3/movie/lookup/tmdb?tmdbId=' + id),
      svcJson('radarr', '/api/v3/rootfolder'), svcJson('radarr', '/api/v3/qualityprofile'),
    ]);
    if (!movie || !roots.length || !profiles.length) throw new HttpError(502, 'Radarr: filme, pasta ou perfil em falta');
    await postJson('radarr', '/api/v3/movie', { ...movie, rootFolderPath: roots[0].path, qualityProfileId: pick(profiles),
      monitored: true, minimumAvailability: 'released', addOptions: { searchForMovie: true } });
  }
  libCache.time = 0;
  return { ok: true };
}

// ---------- calendário ----------
const poster = (images) => ((images || []).find((i) => i.coverType === 'poster' || i.coverType === 'cover') || {}).remoteUrl || null;

export async function calendar(start, end) {
  const qs = `start=${encodeURIComponent(start)}&end=${encodeURIComponent(end)}`;
  const jobs = [];
  if (enabled('radarr')) jobs.push(safe(svcJson('radarr', `/api/v3/calendar?${qs}`), []).then((l) => l.flatMap((m) => {
    const dates = [['Cinema', m.inCinemas], ['Digital', m.digitalRelease], ['Físico', m.physicalRelease]].filter((d) => d[1] && d[1] >= start && d[1] <= end);
    return dates.map((d) => ({ service: 'radarr', id: m.id, title: m.title, subtitle: 'Filme · ' + d[0], date: d[1], hasFile: !!m.hasFile, monitored: !!m.monitored, poster: poster(m.images) }));
  })));
  if (enabled('sonarr')) jobs.push(safe(svcJson('sonarr', `/api/v3/calendar?${qs}&includeSeries=true`), []).then((l) => l.map((e) => ({
    service: 'sonarr', id: e.seriesId, title: (e.series || {}).title || 'Série',
    subtitle: `T${e.seasonNumber} E${e.episodeNumber} · ${e.title || ''}`, date: e.airDateUtc, hasFile: !!e.hasFile, monitored: !!e.monitored, poster: poster((e.series || {}).images) }))));
  if (enabled('lidarr')) jobs.push(safe(svcJson('lidarr', `/api/v1/calendar?${qs}&includeArtist=true`), []).then((l) => l.map((a) => ({
    service: 'lidarr', id: a.artistId, title: a.title, subtitle: 'Álbum · ' + ((a.artist || {}).artistName || ''), date: a.releaseDate,
    hasFile: ((a.statistics || {}).trackFileCount || 0) > 0, monitored: !!a.monitored, poster: poster(a.images) }))));
  if (enabled('readarr')) jobs.push(safe(svcJson('readarr', `/api/v1/calendar?${qs}&includeAuthor=true`), []).then((l) => l.map((b) => ({
    service: 'readarr', id: b.authorId, title: b.title, subtitle: 'Livro · ' + ((b.author || {}).authorName || ''), date: b.releaseDate,
    hasFile: ((b.statistics || {}).bookFileCount || 0) > 0, monitored: !!b.monitored, poster: poster(b.images) }))));
  const all = (await Promise.all(jobs)).flat().filter((x) => x.date);
  return all.sort((a, b) => String(a.date).localeCompare(String(b.date)));
}

// ---------- pesquisa nos indexadores ----------
const grabs = new Map(); // id opaco -> dados para apanhar; os links com chaves ficam no servidor

function remember(data) {
  const id = crypto.randomBytes(9).toString('base64url');
  grabs.set(id, { ...data, time: Date.now() });
  if (grabs.size > 2000) for (const [k, v] of grabs) { if (Date.now() - v.time > 3600e3) grabs.delete(k); }
  return id;
}

export async function search(query) {
  if (!String(query || '').trim()) return [];
  const q = encodeURIComponent(query);
  const jobs = [];
  if (enabled('prowlarr')) jobs.push(safe(svcJson('prowlarr', `/api/v1/search?query=${q}&type=search&limit=100`, { timeout: 60000 }), []).then((l) => l.map((r) => ({
    id: remember({ via: 'prowlarr', guid: r.guid, indexerId: r.indexerId }), title: r.title, size: r.size || 0, indexer: r.indexer || '',
    protocol: r.protocol === 'torrent' ? 'torrent' : 'usenet', seeders: r.seeders ?? null, ageDays: r.age ?? null, source: 'Prowlarr' }))));
  if (enabled('jackett')) jobs.push(safe(svcJson('jackett', `/api/v2.0/indexers/all/results?Query=${q}`, { timeout: 60000 }), { Results: [] }).then((d) => (d.Results || []).map((r) => ({
    id: remember({ via: 'jackett', url: r.MagnetUri || r.Link }), title: r.Title, size: r.Size || 0, indexer: r.Tracker || '', protocol: 'torrent', seeders: r.Seeders ?? null,
    ageDays: r.PublishDate ? Math.max(0, Math.floor((Date.now() - Date.parse(r.PublishDate)) / 86400e3)) : null, source: 'Jackett' }))));
  if (!jobs.length) throw new HttpError(400, 'Nenhum indexador configurado (Prowlarr ou Jackett)');
  return (await Promise.all(jobs)).flat();
}

export async function grab({ id, client }) {
  const g = grabs.get(String(id || ''));
  if (!g) throw new HttpError(404, 'Resultado expirado: repete a pesquisa');
  if (g.via === 'prowlarr') { await postJson('prowlarr', '/api/v1/search', { guid: g.guid, indexerId: g.indexerId }); return { ok: true, sentTo: 'Prowlarr' }; }
  const target = client && isDownloader(client) && enabled(client) ? client : enabledOfKind('torrent')[0];
  if (!target || !g.url) throw new HttpError(400, 'Nenhum cliente de torrents configurado');
  await downloadAction(target, { action: 'addUrl', url: g.url });
  return { ok: true, sentTo: TYPES[target].name };
}

// ---------- atividade (Tautulli) e pedidos (Overseerr) ----------
export async function activity() {
  const [act, stats] = await Promise.all([
    svcJson('tautulli', '/api/v2?cmd=get_activity'),
    safe(svcJson('tautulli', '/api/v2?cmd=get_history&length=1&start_date=' + new Date().toISOString().slice(0, 10))),
  ]);
  const d = (act.response || {}).data || {};
  return {
    streamCount: Number(d.stream_count || 0), bandwidth: Number(d.total_bandwidth || 0),
    playsToday: stats ? Number((((stats.response || {}).data || {}).recordsFiltered) || 0) : null,
    sessions: (d.sessions || []).map((s) => ({
      title: s.grandparent_title ? `${s.grandparent_title} · ${s.parent_media_index ? 'T' + s.parent_media_index + ' ' : ''}E${s.media_index || ''}` : s.full_title || s.title,
      user: s.friendly_name || s.user || '', player: s.player || s.platform || '', quality: s.stream_video_full_resolution || s.quality_profile || '',
      decision: s.transcode_decision === 'transcode' ? 'Transcodificação' : s.transcode_decision === 'copy' ? 'Cópia direta' : 'Reprodução direta',
      progress: Number(s.progress_percent || 0), bandwidth: Number(s.bandwidth || 0), state: s.state || '' })),
  };
}

/** Serviço de pedidos ativo: Overseerr ou o seu equivalente para Jellyfin. */
export const requestService = () => (enabled('overseerr') ? 'overseerr' : enabled('jellyseerr') ? 'jellyseerr' : null);

export async function requests() {
  const svc = requestService();
  if (!svc) return [];
  const data = await svcJson(svc, '/api/v1/request?take=30&skip=0&filter=pending&sort=added');
  return Promise.all((data.results || []).map(async (r) => {
    const media = r.media || {};
    const isTv = r.type === 'tv' || media.mediaType === 'tv';
    const info = await safe(svcJson(svc, `/api/v1/${isTv ? 'tv' : 'movie'}/${media.tmdbId}`), {});
    return { id: r.id, type: isTv ? 'tv' : 'movie', title: info.title || info.name || 'Pedido ' + r.id,
      year: String(info.releaseDate || info.firstAirDate || '').slice(0, 4), user: (r.requestedBy || {}).displayName || (r.requestedBy || {}).email || '',
      created: r.createdAt, poster: info.posterPath ? 'https://image.tmdb.org/t/p/w185' + info.posterPath : null };
  }));
}

export async function requestAction(id, action) {
  if (!['approve', 'decline'].includes(action)) throw new HttpError(400, 'Ação desconhecida');
  const svc = requestService();
  if (!svc) throw new HttpError(404, 'Serviço de pedidos não configurado');
  await postJson(svc, `/api/v1/request/${Number(id)}/${action}`, {});
  return { ok: true };
}

// ---------- servidor (Unraid) ----------
async function gql(query, variables) {
  const r = await postJson('unraid', '/graphql', { query, variables });
  if (!r || r.errors) throw new HttpError(502, 'Unraid: ' + ((r && r.errors[0] && r.errors[0].message) || 'erro'));
  return r.data;
}

export async function unraid() {
  // Pedidos separados: se uma versão do Unraid não tiver um dos campos, o resto continua a aparecer.
  const [info, metrics, array, docker] = await Promise.all([
    safe(gql('{ info { os { hostname uptime } cpu { brand cores threads } } }')),
    safe(gql('{ metrics { cpu { percentTotal } memory { used total percentTotal } } }')),
    safe(gql('{ array { state capacity { kilobytes { free used total } } disks { name size status temp fsSize fsUsed } caches { name size status temp fsSize fsUsed } parities { name size status temp } } }'))
      .then((a) => a || safe(gql('{ array { state capacity { kilobytes { free used total } } disks { name size status temp } } }'))),
    safe(gql('{ docker { containers { id names image state status } } }')),
  ]);
  if (!info && !metrics && !array && !docker) throw new HttpError(502, 'Unraid: sem resposta da API');
  const arr = array ? array.array : null;
  const kb = arr && arr.capacity ? arr.capacity.kilobytes : null;
  const disk = (kind) => (d) => ({ name: d.name, kind, sizeKb: Number(d.fsSize || d.size || 0), usedKb: d.fsUsed != null ? Number(d.fsUsed) : null, temp: d.temp ?? null, status: d.status || '' });
  return {
    hostname: info?.info?.os?.hostname || null, uptime: info?.info?.os?.uptime || null, cpuName: info?.info?.cpu?.brand || null,
    cpu: metrics?.metrics?.cpu?.percentTotal ?? null, memory: metrics?.metrics?.memory?.percentTotal ?? null,
    arrayState: arr ? arr.state : null,
    capacity: kb ? { totalKb: Number(kb.total), usedKb: Number(kb.used), freeKb: Number(kb.free) } : null,
    disks: arr ? [...(arr.parities || []).map(disk('Paridade')), ...(arr.disks || []).map(disk('Dados')), ...(arr.caches || []).map(disk('Cache'))] : [],
    containers: docker ? (docker.docker.containers || []).map((c) => ({ id: c.id, name: String((c.names || [])[0] || c.image || '').replace(/^\//, ''),
      running: String(c.state).toUpperCase() === 'RUNNING', status: c.status || '' })) : [],
  };
}

export async function unraidAction({ action, id }) {
  if (!['start', 'stop'].includes(action) || !id) throw new HttpError(400, 'Ação desconhecida');
  await gql(`mutation($id: PrefixedID!) { docker { ${action}(id: $id) { id state } } }`, { id });
  return { ok: true };
}

// ---------- painel ----------
export async function dashboard() {
  const clients = enabledOfKind('usenet', 'torrent');
  const [lists, act, reqCount] = await Promise.all([
    Promise.all(clients.map((id) => safe(listDownloads(id)))),
    enabled('tautulli') ? safe(activity()) : null,
    requestService() ? safe(svcJson(requestService(), '/api/v1/request/count')) : null,
  ]);
  const ok = lists.filter(Boolean);
  const active = ok.flatMap((l) => l.items.filter((i) => i.status === 'downloading' || i.status === 'queued' || i.status === 'paused').map((i) => ({ ...i, client: l.name })));
  return {
    downloads: { speed: ok.reduce((a, l) => a + l.speed, 0), count: active.length, left: active.reduce((a, i) => a + i.left, 0),
      top: active.sort((a, b) => b.progress - a.progress).slice(0, 3) },
    streams: act ? act.streamCount : null, pendingRequests: (reqCount ? reqCount.pending ?? 0 : 0) + cfg.requests.length,
    hasTmdb: !!cfg.tmdbKey, latestEvent: events.length ? events[0].time : 0,
    servicesDown: (await safe(health(), [])).filter((s) => s.enabled && !s.ok).length,
  };
}

// ---------- eventos: vigia o estado dos serviços e o histórico das bibliotecas ----------
const lastOk = {};
const lastHistory = {};
const HISTORY = {
  radarr: ['/api/v3/history?page=1&pageSize=15&sortKey=date&sortDirection=descending&includeMovie=true', (r) => (r.movie || {}).title],
  sonarr: ['/api/v3/history?page=1&pageSize=15&sortKey=date&sortDirection=descending&includeSeries=true', (r) => (r.series || {}).title],
  lidarr: ['/api/v1/history?page=1&pageSize=15&sortKey=date&sortDirection=descending&includeArtist=true', (r) => (r.artist || {}).artistName],
  readarr: ['/api/v1/history?page=1&pageSize=15&sortKey=date&sortDirection=descending&includeAuthor=true', (r) => (r.author || {}).authorName],
};
const LABELS = { grabbed: ['download', 'Enviado para download'], downloadFolderImported: ['download', 'Download concluído'],
  trackFileImported: ['download', 'Download concluído'], bookFileImported: ['download', 'Download concluído'], downloadFailed: ['erro', 'Download falhou'] };

/** Serviços que avisaram por webhook há pouco: escusam de ser sondados (evita avisos repetidos). */
export const hookSeen = {};
let polling = false;

async function poll() {
  if (polling) return;
  polling = true;
  try { await pollOnce(); } finally { polling = false; }
}

async function pollOnce() {
  const states = await safe(health(true), []);
  for (const s of states) {
    if (!s.enabled) { delete lastOk[s.id]; continue; }
    if (lastOk[s.id] === true && !s.ok) addEvent('sistema', `${s.name} sem resposta`, s.error || 'O servidor não consegue contactar o serviço', s.id);
    if (lastOk[s.id] === false && s.ok) addEvent('sistema', `${s.name} voltou a responder`, 'Ligação restabelecida', s.id);
    lastOk[s.id] = s.ok;
  }
  for (const id of Object.keys(HISTORY)) {
    if (!enabled(id)) continue;
    const data = await safe(svcJson(id, HISTORY[id][0]));
    if (hookSeen[id] && Date.now() - hookSeen[id] < 15 * 60e3) {
      if (data && data.records && data.records.length) lastHistory[id] = data.records[0].id;
      continue;
    }
    const records = data ? data.records || [] : [];
    if (!records.length) continue;
    const newest = records[0].id;
    if (lastHistory[id] !== undefined) {
      for (const r of records.filter((x) => x.id > lastHistory[id]).reverse()) {
        const label = LABELS[r.eventType];
        if (label) addEvent(label[0], label[1], `${HISTORY[id][1](r) || ''} · ${r.sourceTitle || ''}`.replace(/^ · /, ''), id);
      }
    }
    lastHistory[id] = newest;
  }
}

export function startPolling() {
  setTimeout(() => poll().catch(() => {}), 5000).unref();
  setInterval(() => poll().catch(() => {}), 60e3).unref();
}
