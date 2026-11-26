// Ficha completa dos títulos, avisos em tempo real, diagnóstico, servidores de multimédia, automação e discos.
import { cfg, save, addEvent, events, bus, diskSamples, addDiskSample } from './store.js';
import { svcJson, svcFetch, postJson, enabled, enabledOfKind, HttpError, TYPES } from './services.js';
import { listDownloads, downloadAction } from './downloads.js';
import { tmdb, cached, libraryIds, norm, activity, hookSeen, dashboard } from './features.js';

const safe = (p, fallback = null) => p.catch(() => fallback);
const img = (p, size) => (p ? `https://image.tmdb.org/t/p/${size}${p}` : null);
const OMDB_URL = process.env.OMDB_URL || 'https://www.omdbapi.com';
const TELEGRAM_URL = process.env.TELEGRAM_URL || 'https://api.telegram.org';

// ---------- ficha completa ----------
export async function title(type, id) {
  const t = type === 'tv' ? 'tv' : 'movie';
  id = Number(id);
  if (!id) throw new HttpError(400, 'Falta o identificador');
  const lang = cfg.language.slice(0, 2);
  const [d, lib] = await Promise.all([
    cached(`title-${t}-${id}-${cfg.language}-${cfg.region}`, 6 * 3600e3, () => tmdb(`/${t}/${id}`, {
      append_to_response: `videos,credits,recommendations,watch/providers,external_ids,${t === 'tv' ? 'content_ratings' : 'release_dates'}`,
      include_video_language: `${lang},en,null`,
    })),
    libraryIds(),
  ]);
  const videos = ((d.videos || {}).results || []).filter((v) => v.site === 'YouTube' && (v.type === 'Trailer' || v.type === 'Teaser'));
  const trailer = videos.find((v) => v.iso_639_1 === lang && v.type === 'Trailer') || videos.find((v) => v.type === 'Trailer') || videos[0];
  const prov = (((d['watch/providers'] || {}).results || {})[cfg.region]) || {};
  const names = (list) => (list || []).map((p) => ({ name: p.provider_name, logo: img(p.logo_path, 'w92') }));
  let certification = '';
  if (t === 'movie') {
    const rel = ((d.release_dates || {}).results || []).find((r) => r.iso_3166_1 === cfg.region) || ((d.release_dates || {}).results || []).find((r) => r.iso_3166_1 === 'US');
    certification = rel ? ((rel.release_dates || []).find((x) => x.certification) || {}).certification || '' : '';
  } else {
    const rel = ((d.content_ratings || {}).results || []).find((r) => r.iso_3166_1 === cfg.region) || ((d.content_ratings || {}).results || []).find((r) => r.iso_3166_1 === 'US');
    certification = rel ? rel.rating || '' : '';
  }
  let collection = null;
  if (d.belongs_to_collection) {
    const c = await safe(cached(`collection-${d.belongs_to_collection.id}-${cfg.language}`, 24 * 3600e3, () => tmdb(`/collection/${d.belongs_to_collection.id}`)));
    if (c) {
      const parts = (c.parts || []).sort((a, b) => String(a.release_date || '9').localeCompare(String(b.release_date || '9'))).map((p) => norm(p, 'movie', lib));
      collection = { name: c.name, parts, missing: parts.filter((p) => !p.inLibrary).length };
    }
  }
  const ratings = [];
  if (d.vote_average) ratings.push({ source: 'TMDB', value: d.vote_average.toFixed(1) });
  const imdb = d.imdb_id || (d.external_ids || {}).imdb_id;
  if (cfg.omdbKey && imdb) {
    const o = await safe(cached(`omdb-${imdb}`, 24 * 3600e3, async () => {
      const res = await fetch(`${OMDB_URL}/?i=${encodeURIComponent(imdb)}&apikey=${encodeURIComponent(cfg.omdbKey)}`, { signal: AbortSignal.timeout(10000) });
      if (!res.ok) throw new Error('omdb');
      return res.json();
    }));
    if (o && o.imdbRating && o.imdbRating !== 'N/A') ratings.push({ source: 'IMDb', value: o.imdbRating });
    for (const r of (o && o.Ratings) || []) {
      if (r.Source === 'Rotten Tomatoes') ratings.push({ source: 'Rotten Tomatoes', value: r.Value });
      if (r.Source === 'Metacritic') ratings.push({ source: 'Metacritic', value: r.Value.split('/')[0] });
    }
  }
  return {
    ...norm(d, t, lib), tagline: d.tagline || '', status: d.status || '', certification,
    runtime: d.runtime || (d.episode_run_time || [])[0] || null, seasons: d.number_of_seasons || null, episodes: d.number_of_episodes || null,
    genres: (d.genres || []).map((g) => g.name), trailer: trailer ? `https://www.youtube.com/watch?v=${trailer.key}` : null,
    directors: (t === 'tv' ? d.created_by || [] : ((d.credits || {}).crew || []).filter((c) => c.job === 'Director')).map((p) => p.name).slice(0, 3),
    cast: ((d.credits || {}).cast || []).slice(0, 12).map((c) => ({ name: c.name, character: c.character || '', photo: img(c.profile_path, 'w185') })),
    providers: { stream: names(prov.flatrate), rent: names(prov.rent), buy: names(prov.buy) },
    similar: ((d.recommendations || {}).results || []).slice(0, 15).map((r) => norm(r, t, lib)),
    collection, ratings,
  };
}

// ---------- webhooks dos serviços: aviso no instante ----------
const HOOK_LABELS = {
  Grab: ['download', 'Enviado para download'], Download: ['download', 'Download concluído'], Upgrade: ['download', 'Versão melhorada'],
  DownloadFailed: ['erro', 'Download falhou'], ManualInteractionRequired: ['erro', 'Precisa de intervenção manual'],
  Health: ['sistema', 'Aviso do serviço'], HealthRestored: ['sistema', 'Serviço recuperado'], Test: ['sistema', 'Teste de webhook recebido'],
};

export function hook(b) {
  if (!b || typeof b !== 'object') throw new HttpError(400, 'Corpo inválido');
  // Overseerr / Jellyseerr
  if (b.notification_type) { addEvent('pedido', String(b.subject || 'Pedido').slice(0, 120), String(b.message || b.event || '').slice(0, 200), 'overseerr'); return { ok: true }; }
  const id = b.movie ? 'radarr' : b.series ? 'sonarr' : b.artist ? 'lidarr' : b.author ? 'readarr' : String(b.instanceName || '').toLowerCase();
  if (TYPES[id]) hookSeen[id] = Date.now();
  const label = HOOK_LABELS[b.eventType];
  if (!label) return { ok: true, ignored: true };
  const ep = (b.episodes || [])[0];
  const what = b.movie ? `${b.movie.title}${b.movie.year ? ` (${b.movie.year})` : ''}`
    : b.series ? `${b.series.title}${ep ? ` · T${ep.seasonNumber} E${ep.episodeNumber}` : ''}`
      : b.artist ? b.artist.name : b.author ? b.author.name : '';
  const extra = (b.release && (b.release.releaseTitle || b.release.quality)) || b.message || '';
  addEvent(label[0], label[1], [what, extra].filter(Boolean).join(' · ').slice(0, 220), TYPES[id] ? id : undefined);
  return { ok: true };
}

/** Liga um cliente ao fluxo de eventos (Server-Sent Events). */
export function stream(req, res) {
  res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-store', Connection: 'keep-alive', 'X-Accel-Buffering': 'no' });
  res.write(': ligado\n\n');
  const send = (e) => res.write(`data: ${JSON.stringify(e)}\n\n`);
  const beat = setInterval(() => res.write(': ping\n\n'), 25e3);
  bus.on('event', send);
  req.on('close', () => { clearInterval(beat); bus.off('event', send); });
}

// ---------- avisos para fora da app: ntfy e Telegram ----------
async function notifyOut(e) {
  const c = cfg.channels;
  const text = e.text ? `${e.title}\n${e.text}` : e.title;
  if (c.ntfyUrl && /^https?:\/\//i.test(c.ntfyUrl)) {
    await safe(fetch(c.ntfyUrl, { method: 'POST', headers: { Title: `=?UTF-8?B?${Buffer.from(e.title).toString('base64')}?=`, Tags: e.kind === 'erro' ? 'warning' : 'clapper' }, body: e.text || e.title, signal: AbortSignal.timeout(10000) }));
  }
  if (c.telegramToken && c.telegramChat) {
    await safe(fetch(`${TELEGRAM_URL}/bot${c.telegramToken}/sendMessage`, { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ chat_id: c.telegramChat, text: `LMDS · ${text}` }), signal: AbortSignal.timeout(10000) }));
  }
}
bus.on('event', (e) => { notifyOut(e).catch(() => {}); });

export async function testChannels() {
  await notifyOut({ kind: 'sistema', title: 'Teste do LMDS', text: 'Se estás a ler isto, os avisos estão a funcionar.' });
  return { ok: true };
}

// ---------- diagnóstico: porque é que este título não descarregou? ----------
export async function diagnose(service, id) {
  if (!['radarr', 'sonarr'].includes(service)) throw new HttpError(400, 'Diagnóstico disponível para filmes e séries');
  id = Number(id);
  const movie = service === 'radarr';
  const api = '/api/v3';
  const item = await svcJson(service, `${api}/${movie ? 'movie' : 'series'}/${id}`);
  const f = [];
  const add = (level, text, fix) => f.push({ level, text, fix: fix || null });
  const st = item.statistics || {};

  if (movie && item.hasFile) add('ok', `Já está na biblioteca${item.movieFile && item.movieFile.quality ? ` em ${item.movieFile.quality.quality.name}` : ''}.`);
  if (!movie && st.episodeCount > 0 && st.episodeFileCount >= st.episodeCount) add('ok', 'Todos os episódios já emitidos estão na biblioteca.');
  if (!item.monitored) add('bad', `Não está monitorizado: o ${TYPES[service].name} não procura este título.`, 'monitor');
  if (movie && !item.hasFile && item.isAvailable === false) {
    add('warn', `Ainda não é considerado disponível (estado "${item.status}", disponibilidade mínima "${item.minimumAvailability}"). A pesquisa automática só começa depois disso.`);
  }
  if (!movie && st.episodeCount > 0 && st.episodeFileCount < st.episodeCount) add('warn', `Faltam ${st.episodeCount - st.episodeFileCount} de ${st.episodeCount} episódios já emitidos.`, 'search');

  const [queue, history, health, roots, clients] = await Promise.all([
    safe(svcJson(service, `${api}/queue/details?${movie ? 'movieId' : 'seriesId'}=${id}`), []),
    safe(svcJson(service, `${api}/history/${movie ? 'movie?movieId' : 'series?seriesId'}=${id}`), []),
    safe(svcJson(service, `${api}/health`), []),
    safe(svcJson(service, `${api}/rootfolder`), []),
    Promise.all(enabledOfKind('usenet', 'torrent').map((c) => safe(listDownloads(c).then(() => null), TYPES[c].name))),
  ]);

  for (const q of queue.slice(0, 5)) {
    const msgs = (q.statusMessages || []).flatMap((m) => m.messages || []).concat(q.errorMessage ? [q.errorMessage] : []);
    const problem = q.trackedDownloadStatus === 'warning' || q.trackedDownloadStatus === 'error' || msgs.length > 0;
    add(problem ? 'bad' : 'ok', `Na fila (${q.status}${q.timeleft ? `, faltam ${q.timeleft}` : ''}): ${q.title}${msgs.length ? `. Problema: ${msgs.slice(0, 2).join(' ')}` : ''}`);
  }
  const hist = Array.isArray(history) ? history : history.records || [];
  const failed = hist.filter((h) => h.eventType === 'downloadFailed');
  const grabbed = hist.filter((h) => h.eventType === 'grabbed');
  if (failed.length) add('bad', `${failed.length} download(s) falharam. Último motivo: ${(failed[0].data && failed[0].data.message) || 'não indicado'}.`, 'search');
  if (!grabbed.length && !queue.length && !(movie && item.hasFile)) {
    add('warn', 'Nunca foi apanhado nenhum resultado. Os indexadores podem não ter este título com a qualidade do perfil escolhido: experimenta a pesquisa manual.', 'search');
  }
  for (const h of health) {
    if (h.type === 'error' || h.type === 'warning') add(h.type === 'error' ? 'bad' : 'warn', `${TYPES[service].name} avisa: ${h.message}`);
  }
  const root = roots.find((r) => String(item.path || '').startsWith(r.path)) || roots[0];
  if (root && root.freeSpace != null && root.freeSpace < 10 * 1024 ** 3) add('bad', `Pouco espaço na pasta ${root.path}: restam ${(root.freeSpace / 1024 ** 3).toFixed(1)} GB.`);
  for (const down of clients.filter(Boolean)) add('bad', `O cliente de downloads ${down} não está a responder ao servidor.`);
  if (!enabledOfKind('usenet', 'torrent').length) add('warn', 'Não há nenhum cliente de downloads configurado no LMDS (o diagnóstico não consegue confirmar o estado deles).');
  if (!f.some((x) => x.level !== 'ok')) add('ok', 'Não encontrei nenhum problema. Se continua em falta, tenta a pesquisa manual.');
  return { title: item.title, findings: f };
}

// ---------- servidores de multimédia: Jellyfin, Emby e Plex ----------
async function embySessions(id) {
  const list = await svcJson(id, '/Sessions');
  return list.filter((s) => s.NowPlayingItem).map((s) => {
    const it = s.NowPlayingItem, ps = s.PlayState || {};
    return { title: it.SeriesName ? `${it.SeriesName} · T${it.ParentIndexNumber ?? '?'} E${it.IndexNumber ?? '?'}` : it.Name, user: s.UserName || '', player: s.DeviceName || s.Client || '',
      quality: '', decision: ps.PlayMethod === 'Transcode' ? 'Transcodificação' : 'Reprodução direta', bandwidth: 0,
      progress: it.RunTimeTicks ? Math.round(((ps.PositionTicks || 0) / it.RunTimeTicks) * 100) : 0, state: ps.IsPaused ? 'paused' : 'playing', server: TYPES[id].name };
  });
}
async function embyRecent(id) {
  const users = await svcJson(id, '/Users');
  const user = users.find((u) => u.Policy && u.Policy.IsAdministrator) || users[0];
  if (!user) return [];
  const list = await svcJson(id, `/Users/${user.Id}/Items/Latest?Limit=12`);
  return list.map((i) => ({ title: i.SeriesName ? `${i.SeriesName} · ${i.Name}` : i.Name, subtitle: i.Type === 'Movie' ? 'Filme' : i.Type === 'Episode' ? 'Episódio' : i.Type || '', year: i.ProductionYear || null, server: TYPES[id].name }));
}
const PLEX = { headers: { Accept: 'application/json' } };
async function plexSessions() {
  const d = await svcJson('plex', '/status/sessions', PLEX);
  return ((d.MediaContainer || {}).Metadata || []).map((m) => ({
    title: m.grandparentTitle ? `${m.grandparentTitle} · T${m.parentIndex ?? '?'} E${m.index ?? '?'}` : m.title, user: (m.User || {}).title || '', player: (m.Player || {}).title || '',
    quality: '', decision: m.TranscodeSession ? 'Transcodificação' : 'Reprodução direta', bandwidth: Number((m.Session || {}).bandwidth || 0),
    progress: m.duration ? Math.round(((m.viewOffset || 0) / m.duration) * 100) : 0, state: (m.Player || {}).state || 'playing', server: 'Plex' }));
}
async function plexRecent() {
  const d = await svcJson('plex', '/library/recentlyAdded?X-Plex-Container-Start=0&X-Plex-Container-Size=12', PLEX);
  return ((d.MediaContainer || {}).Metadata || []).map((m) => ({ title: m.grandparentTitle ? `${m.grandparentTitle} · ${m.title}` : m.title,
    subtitle: m.type === 'movie' ? 'Filme' : m.type === 'episode' ? 'Episódio' : m.type === 'season' ? 'Temporada' : m.type || '', year: m.year || null, server: 'Plex' }));
}

/** Atividade de todos os servidores: usa o Tautulli quando existe (mais detalhe) e junta Jellyfin, Emby e Plex. */
export async function activityAll() {
  const out = { streamCount: 0, bandwidth: 0, playsToday: null, sessions: [], recent: [] };
  if (enabled('tautulli')) {
    const a = await safe(activity());
    if (a) Object.assign(out, a, { recent: [] });
  }
  const jobs = [];
  for (const id of ['jellyfin', 'emby']) {
    if (!enabled(id)) continue;
    jobs.push(safe(embySessions(id), []).then((s) => out.sessions.push(...s)));
    jobs.push(safe(embyRecent(id), []).then((r) => out.recent.push(...r)));
  }
  if (enabled('plex')) {
    if (!enabled('tautulli')) jobs.push(safe(plexSessions(), []).then((s) => out.sessions.push(...s)));
    jobs.push(safe(plexRecent(), []).then((r) => out.recent.push(...r)));
  }
  await Promise.all(jobs);
  out.streamCount = out.sessions.length;
  out.hasSource = enabled('tautulli') || enabledOfKind('media').length > 0;
  return out;
}

// ---------- automação ----------
const auto = { pausedByRule: [], scheduleOn: null, attempts: new Map(), lastDisk: 0 };

async function ruleStreaming() {
  const act = await safe(activityAll());
  if (!act || !act.hasSource) return;
  const playing = act.sessions.filter((s) => s.state !== 'paused').length;
  if (playing > 0 && !auto.pausedByRule.length) {
    for (const id of enabledOfKind('usenet', 'torrent')) {
      const d = await safe(listDownloads(id));
      if (d && !d.paused && d.items.some((i) => i.status === 'downloading')) { await safe(downloadAction(id, { action: 'pauseAll' })); auto.pausedByRule.push(id); }
    }
    if (auto.pausedByRule.length) addEvent('sistema', 'Downloads em pausa', 'Regra automática: alguém está a ver. Retomam quando a reprodução acabar.');
  } else if (playing === 0 && auto.pausedByRule.length) {
    for (const id of auto.pausedByRule) await safe(downloadAction(id, { action: 'resumeAll' }));
    auto.pausedByRule = [];
    addEvent('sistema', 'Downloads retomados', 'Regra automática: já ninguém está a ver.');
  }
}

async function ruleSchedule() {
  const s = cfg.automation.schedule;
  const hour = new Date().getHours();
  const inside = s.from <= s.to ? hour >= s.from && hour < s.to : hour >= s.from || hour < s.to;
  const want = s.on && inside;
  if (auto.scheduleOn === want) return;
  if (auto.scheduleOn === null && !want) { auto.scheduleOn = false; return; } // ao arrancar não mexe em limites que não pôs
  for (const id of enabledOfKind('usenet', 'torrent')) await safe(downloadAction(id, { action: 'setLimit', value: want ? s.limitMb * 1048576 : 0 }));
  auto.scheduleOn = want;
  addEvent('sistema', want ? `Limite de ${s.limitMb} MB/s ativo` : 'Limite de velocidade retirado', `Regra automática: horário das ${s.from}h às ${s.to}h.`);
}

async function ruleRetry() {
  for (const id of ['radarr', 'sonarr']) {
    if (!enabled(id)) continue;
    const q = await safe(svcJson(id, '/api/v3/queue?page=1&pageSize=50'));
    for (const r of (q && q.records) || []) {
      const dead = r.status === 'failed' || r.trackedDownloadState === 'failed' || r.trackedDownloadState === 'failedPending';
      if (!dead) continue;
      const key = `${id}-${r.downloadId || r.id}`;
      const n = auto.attempts.get(key) || 0;
      if (n >= 2) continue;
      auto.attempts.set(key, n + 1);
      const res = await safe(svcFetch(id, `/api/v3/queue/${r.id}?removeFromClient=true&blocklist=true`, { method: 'DELETE' }));
      if (!res || !res.ok) continue;
      const body = id === 'radarr' ? { name: 'MoviesSearch', movieIds: [r.movieId] } : { name: 'EpisodeSearch', episodeIds: [r.episodeId] };
      await safe(postJson(id, '/api/v3/command', body));
      addEvent('sistema', 'Nova tentativa de download', `Regra automática: "${r.title}" falhou, foi bloqueado e está a ser procurado outra vez.`, id);
    }
  }
  if (auto.attempts.size > 500) auto.attempts.clear();
}

async function sampleDisks() {
  const seen = new Map();
  for (const id of ['radarr', 'sonarr', 'lidarr', 'readarr']) {
    if (!enabled(id)) continue;
    const list = await safe(svcJson(id, `${TYPES[id].api}/diskspace`), []);
    for (const d of list) if (d.path && d.totalSpace > 0 && !seen.has(d.path)) seen.set(d.path, { path: d.path, free: d.freeSpace, total: d.totalSpace });
  }
  if (seen.size) addDiskSample([...seen.values()]);
  return [...seen.values()];
}

/** Ocupação atual de cada disco, histórico e previsão de quando enche (com pelo menos dois dias de amostras). */
export async function diskStats() {
  let current = diskSamples.length ? diskSamples[diskSamples.length - 1].disks : [];
  if (!current.length || Date.now() - auto.lastDisk > 3600e3) { const now = await sampleDisks(); auto.lastDisk = Date.now(); if (now.length) current = now; }
  return current.map((d) => {
    const hist = diskSamples.map((s) => ({ t: s.t, free: (s.disks.find((x) => x.path === d.path) || {}).free })).filter((h) => h.free != null);
    let daysLeft = null;
    if (hist.length >= 2) {
      const first = hist[0], last = hist[hist.length - 1];
      const days = (last.t - first.t) / 86400e3;
      const perDay = days >= 2 ? (first.free - last.free) / days : 0;
      if (perDay > 0) daysLeft = Math.round(last.free / perDay);
    }
    return { path: d.path, total: d.total, free: d.free, daysLeft, history: hist.slice(-30) };
  });
}

function weeklySummary() {
  const now = new Date();
  if (now.getDay() !== 0 || now.getHours() < 18) return;
  const week = now.toISOString().slice(0, 10);
  if (cfg.lastSummary === week) return;
  const recent = events.filter((e) => Date.now() - e.time < 7 * 86400e3);
  const count = (t) => recent.filter((e) => e.title === t).length;
  cfg.lastSummary = week;
  save();
  addEvent('resumo', 'Resumo da semana', `${count('Download concluído')} downloads concluídos · ${count('Download falhou')} falhados · ${recent.filter((e) => e.kind === 'sistema').length} avisos do sistema`);
}

let ticking = false;
async function tick() {
  if (ticking) return;
  ticking = true;
  try {
    if (cfg.automation.pauseOnStream) await safe(ruleStreaming());
    await safe(ruleSchedule());
    if (cfg.automation.retryFailed) await safe(ruleRetry());
    if (Date.now() - auto.lastDisk > 6 * 3600e3) { auto.lastDisk = Date.now(); await safe(sampleDisks()); }
    weeklySummary();
  } finally { ticking = false; }
}

export function startAutomation() {
  setTimeout(() => tick().catch(() => {}), 20e3).unref();
  setInterval(() => tick().catch(() => {}), 60e3).unref();
}

/** Resumo do painel: o de sempre, mais as sessões de Jellyfin, Emby e Plex quando não há Tautulli. */
export async function dashboardAll() {
  const d = await dashboard();
  if (d.streams == null && enabledOfKind('media').length) {
    const a = await safe(activityAll());
    if (a) d.streams = a.streamCount;
  }
  return d;
}
