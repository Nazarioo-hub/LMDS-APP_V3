// Clientes de download: cada adaptador devolve o mesmo formato, para a app não ter de conhecer cada API.
import { svcJson, svcFetch, nzbgetRpc, delugeRpc, transmissionRpc, rtorrentCall, parseRtorrentRows, HttpError, TYPES } from './services.js';

const MB = 1024 * 1024;
const item = (o) => ({ id: String(o.id), name: o.name || '', progress: Math.max(0, Math.min(100, Math.round(o.progress || 0))),
  size: Math.round(o.size || 0), left: Math.round(o.left || 0), status: o.status, category: o.category || '', eta: o.eta > 0 ? Math.round(o.eta) : null });
const out = (id, o) => ({ id, name: TYPES[id].name, kind: TYPES[id].kind, paused: !!o.paused, speed: Math.round(o.speed || 0),
  limit: Math.round(o.limit || 0), items: o.items || [], history: o.history || [] });

function hms(text) { // "0:12:30" ou "1:02:03:04" -> segundos
  const p = String(text || '').split(':').map(Number);
  if (p.some(Number.isNaN) || p.length < 3) return null;
  if (p.length === 4) return p[0] * 86400 + p[1] * 3600 + p[2] * 60 + p[3];
  return p[0] * 3600 + p[1] * 60 + p[2];
}

async function qbitPost(path, form) {
  const res = await svcFetch('qbittorrent', path, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams(form).toString() });
  return res;
}

const ADAPTERS = {
  sabnzbd: {
    async list() {
      const [q, h] = await Promise.all([
        svcJson('sabnzbd', '/api?mode=queue&output=json&limit=100'),
        svcJson('sabnzbd', '/api?mode=history&output=json&limit=15'),
      ]);
      const queue = q.queue || {};
      return out('sabnzbd', {
        paused: queue.paused, speed: Number(queue.kbpersec || 0) * 1024, limit: Number(queue.speedlimit_abs || 0),
        items: (queue.slots || []).map((s) => item({ id: s.nzo_id, name: s.filename, progress: Number(s.percentage), size: Number(s.mb) * MB,
          left: Number(s.mbleft) * MB, status: s.status === 'Paused' ? 'paused' : s.status === 'Downloading' ? 'downloading' : 'queued', category: s.cat, eta: hms(s.timeleft) })),
        history: ((h.history || {}).slots || []).map((s) => ({ name: s.name, ok: s.status === 'Completed', size: Number(s.bytes || 0), note: s.fail_message || '' })),
      });
    },
    async action(a) {
      const call = (qs) => svcJson('sabnzbd', '/api?output=json&' + qs);
      if (a.action === 'pause') return call('mode=queue&name=pause&value=' + encodeURIComponent(a.id));
      if (a.action === 'resume') return call('mode=queue&name=resume&value=' + encodeURIComponent(a.id));
      if (a.action === 'delete') return call('mode=queue&name=delete&del_files=1&value=' + encodeURIComponent(a.id));
      if (a.action === 'pauseAll') return call('mode=pause');
      if (a.action === 'resumeAll') return call('mode=resume');
      if (a.action === 'setLimit') return call('mode=config&name=speedlimit&value=' + (a.value > 0 ? Math.round(a.value / 1024) + 'K' : '0'));
      if (a.action === 'addUrl') return call('mode=addurl&name=' + encodeURIComponent(a.url));
      throw new HttpError(400, 'Ação desconhecida');
    },
  },

  nzbget: {
    async list() {
      const [groups, status, hist] = await Promise.all([nzbgetRpc('listgroups', [0]), nzbgetRpc('status'), nzbgetRpc('history', [false])]);
      return out('nzbget', {
        paused: status.DownloadPaused, speed: status.DownloadRate, limit: status.DownloadLimit,
        items: groups.map((g) => item({ id: g.NZBID, name: g.NZBName, size: g.FileSizeMB * MB, left: g.RemainingSizeMB * MB,
          progress: g.FileSizeMB ? 100 - (g.RemainingSizeMB / g.FileSizeMB) * 100 : 0,
          status: /PAUSED/.test(g.Status) ? 'paused' : g.Status === 'DOWNLOADING' ? 'downloading' : 'queued', category: g.Category,
          eta: status.DownloadRate > 0 ? (g.RemainingSizeMB * MB) / status.DownloadRate : null })),
        history: hist.slice(0, 15).map((h) => ({ name: h.Name, ok: String(h.Status).startsWith('SUCCESS'), size: (h.FileSizeMB || 0) * MB, note: h.Status })),
      });
    },
    async action(a) {
      const edit = (cmd) => nzbgetRpc('editqueue', [cmd, '', [Number(a.id)]]);
      if (a.action === 'pause') return edit('GroupPause');
      if (a.action === 'resume') return edit('GroupResume');
      if (a.action === 'delete') return edit('GroupDelete');
      if (a.action === 'pauseAll') return nzbgetRpc('pausedownload');
      if (a.action === 'resumeAll') return nzbgetRpc('resumedownload');
      if (a.action === 'setLimit') return nzbgetRpc('rate', [Math.round((a.value || 0) / 1024)]);
      if (a.action === 'addUrl') return nzbgetRpc('append', ['', a.url, '', 0, false, false, '', 0, 'SCORE', []]);
      throw new HttpError(400, 'Ação desconhecida');
    },
  },

  qbittorrent: {
    async list() {
      const [list, info] = await Promise.all([svcJson('qbittorrent', '/api/v2/torrents/info'), svcJson('qbittorrent', '/api/v2/transfer/info')]);
      const st = (s) => (/paused|stopped/i.test(s) ? (/UP$/.test(s) ? 'done' : 'paused') : /error|missing/i.test(s) ? 'error'
        : /UP$|uploading/i.test(s) ? 'seeding' : /queued|checking|meta/i.test(s) ? 'queued' : 'downloading');
      const active = list.filter((t) => t.progress < 1);
      return out('qbittorrent', {
        paused: active.length > 0 && active.every((t) => /paused|stopped/i.test(t.state)), speed: info.dl_info_speed, limit: info.dl_rate_limit,
        items: list.map((t) => item({ id: t.hash, name: t.name, progress: t.progress * 100, size: t.size, left: t.amount_left, status: st(t.state),
          category: t.category, eta: t.eta < 8640000 ? t.eta : null })),
      });
    },
    async action(a) {
      // O qBittorrent 5 mudou pause/resume para stop/start: tenta o novo e recua para o antigo.
      const toggle = async (now, old, hashes) => {
        const res = await qbitPost('/api/v2/torrents/' + now, { hashes });
        if (res.status === 404) return qbitPost('/api/v2/torrents/' + old, { hashes });
        return res;
      };
      if (a.action === 'pause') return toggle('stop', 'pause', a.id);
      if (a.action === 'resume') return toggle('start', 'resume', a.id);
      if (a.action === 'pauseAll') return toggle('stop', 'pause', 'all');
      if (a.action === 'resumeAll') return toggle('start', 'resume', 'all');
      if (a.action === 'delete') return qbitPost('/api/v2/torrents/delete', { hashes: a.id, deleteFiles: 'true' });
      if (a.action === 'setLimit') return qbitPost('/api/v2/transfer/setDownloadLimit', { limit: String(Math.round(a.value || 0)) });
      if (a.action === 'addUrl') return qbitPost('/api/v2/torrents/add', { urls: a.url });
      if (a.action === 'addFile') {
        const form = new FormData();
        form.append('torrents', new Blob([a.torrent], { type: 'application/x-bittorrent' }), a.name);
        const res = await svcFetch('qbittorrent', '/api/v2/torrents/add', { method: 'POST', body: form });
        // O qBittorrent responde 200 com "Fails." quando recusa o ficheiro.
        if (!res.ok || /fail/i.test(await res.text())) throw new HttpError(502, 'qBittorrent recusou o ficheiro .torrent');
        return res;
      }
      throw new HttpError(400, 'Ação desconhecida');
    },
  },

  deluge: {
    async list() {
      const ui = await delugeRpc('web.update_ui', [['name', 'progress', 'total_size', 'total_done', 'state', 'label', 'eta', 'download_payload_rate'], {}]);
      const torrents = Object.entries(ui.torrents || {});
      const st = { Paused: 'paused', Downloading: 'downloading', Seeding: 'seeding', Queued: 'queued', Checking: 'queued', Error: 'error' };
      return out('deluge', {
        paused: torrents.length > 0 && torrents.every(([, t]) => t.state === 'Paused'), speed: (ui.stats || {}).download_rate,
        limit: (ui.stats || {}).max_download > 0 ? ui.stats.max_download * 1024 : 0,
        items: torrents.map(([hash, t]) => item({ id: hash, name: t.name, progress: t.progress, size: t.total_size, left: t.total_size - t.total_done,
          status: st[t.state] || 'queued', category: t.label, eta: t.eta })),
      });
    },
    async action(a) {
      if (a.action === 'pause') return delugeRpc('core.pause_torrent', [[a.id]]);
      if (a.action === 'resume') return delugeRpc('core.resume_torrent', [[a.id]]);
      if (a.action === 'delete') return delugeRpc('core.remove_torrent', [a.id, true]);
      if (a.action === 'pauseAll') return delugeRpc('core.pause_session');
      if (a.action === 'resumeAll') return delugeRpc('core.resume_session');
      if (a.action === 'setLimit') return delugeRpc('core.set_config', [{ max_download_speed: a.value > 0 ? a.value / 1024 : -1 }]);
      if (a.action === 'addUrl') return delugeRpc(a.url.startsWith('magnet:') ? 'core.add_torrent_magnet' : 'core.add_torrent_url', [a.url, {}]);
      if (a.action === 'addFile') return delugeRpc('core.add_torrent_file', [a.name, a.torrent.toString('base64'), {}]);
      throw new HttpError(400, 'Ação desconhecida');
    },
  },

  transmission: {
    async list() {
      const [t, s] = await Promise.all([
        transmissionRpc('torrent-get', { fields: ['id', 'name', 'percentDone', 'totalSize', 'leftUntilDone', 'status', 'eta', 'error'] }),
        transmissionRpc('session-get', { fields: ['speed-limit-down', 'speed-limit-down-enabled'] }),
      ]);
      const stats = await transmissionRpc('session-stats');
      const st = ['paused', 'queued', 'queued', 'queued', 'downloading', 'queued', 'seeding'];
      const list = t.torrents || [];
      const active = list.filter((x) => x.percentDone < 1);
      return out('transmission', {
        paused: active.length > 0 && active.every((x) => x.status === 0), speed: stats.downloadSpeed,
        limit: s['speed-limit-down-enabled'] ? s['speed-limit-down'] * 1024 : 0,
        items: list.map((x) => item({ id: x.id, name: x.name, progress: x.percentDone * 100, size: x.totalSize, left: x.leftUntilDone,
          status: x.error ? 'error' : x.status === 0 && x.percentDone >= 1 ? 'done' : st[x.status] || 'queued', eta: x.eta })),
      });
    },
    async action(a) {
      const ids = a.id !== undefined ? { ids: [Number(a.id)] } : {};
      if (a.action === 'pause') return transmissionRpc('torrent-stop', ids);
      if (a.action === 'resume') return transmissionRpc('torrent-start', ids);
      if (a.action === 'delete') return transmissionRpc('torrent-remove', { ...ids, 'delete-local-data': true });
      if (a.action === 'pauseAll') return transmissionRpc('torrent-stop', {});
      if (a.action === 'resumeAll') return transmissionRpc('torrent-start', {});
      if (a.action === 'setLimit') return transmissionRpc('session-set', { 'speed-limit-down-enabled': a.value > 0, 'speed-limit-down': Math.round((a.value || 0) / 1024) });
      if (a.action === 'addUrl') return transmissionRpc('torrent-add', { filename: a.url });
      if (a.action === 'addFile') return transmissionRpc('torrent-add', { metainfo: a.torrent.toString('base64') });
      throw new HttpError(400, 'Ação desconhecida');
    },
  },

  rtorrent: {
    async list() {
      const xml = await rtorrentCall('d.multicall2', ['', 'main', 'd.hash=', 'd.name=', 'd.size_bytes=', 'd.left_bytes=', 'd.is_active=', 'd.complete=', 'd.down.rate=', 'd.custom1=']);
      const rows = parseRtorrentRows(xml);
      const limitXml = await rtorrentCall('throttle.global_down.max_rate');
      const limit = Number((limitXml.match(/<(?:i8|i4|int)>(\d+)</) || [])[1] || 0);
      let speed = 0;
      const items = rows.map((r) => {
        speed += Number(r[6] || 0);
        const size = Number(r[2] || 0), left = Number(r[3] || 0);
        return item({ id: r[0], name: r[1], size, left, progress: size ? ((size - left) / size) * 100 : 0,
          status: r[5] ? (r[4] ? 'seeding' : 'done') : r[4] ? 'downloading' : 'paused', category: r[7], eta: r[6] > 0 ? left / r[6] : null });
      });
      const active = items.filter((i) => i.progress < 100);
      return out('rtorrent', { paused: active.length > 0 && active.every((i) => i.status === 'paused'), speed, limit, items });
    },
    async action(a) {
      if (a.action === 'pause') return rtorrentCall('d.stop', [a.id]);
      if (a.action === 'resume') return rtorrentCall('d.start', [a.id]);
      if (a.action === 'delete') return rtorrentCall('d.erase', [a.id]);
      if (a.action === 'pauseAll' || a.action === 'resumeAll') {
        return rtorrentCall('d.multicall2', ['', 'main', a.action === 'pauseAll' ? 'd.stop=' : 'd.start=']);
      }
      if (a.action === 'setLimit') return rtorrentCall('throttle.global_down.max_rate.set_kb', ['', Math.round((a.value || 0) / 1024)]);
      if (a.action === 'addUrl') return rtorrentCall('load.start', ['', a.url]);
      throw new HttpError(400, 'Ação desconhecida');
    },
  },
};

export const isDownloader = (id) => !!ADAPTERS[id];
export const listDownloads = (id) => ADAPTERS[id].list();

export async function downloadAction(id, a) {
  if (a.action === 'addUrl' && !/^(https?:|magnet:)/i.test(String(a.url || ''))) throw new HttpError(400, 'Endereço inválido');
  if (a.action === 'addFile') {
    const torrent = Buffer.from(String(a.file || ''), 'base64');
    // Um .torrent é um dicionário bencode: começa por "d" e tem a chave "info".
    if (torrent.length < 20 || torrent.length > 1.4 * 1024 * 1024 || torrent[0] !== 0x64 || !torrent.includes('4:info')) {
      throw new HttpError(400, 'Ficheiro .torrent inválido');
    }
    const name = String(a.name || 'ficheiro.torrent').replace(/[^\w.\- ()[\]]/g, '_').slice(0, 120);
    a = { action: 'addFile', torrent, name };
  }
  await ADAPTERS[id].action(a);
  return { ok: true };
}
