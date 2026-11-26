import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import 'library.dart';

/// Detalhe de um filme, série, artista ou autor.
class ArrDetailScreen extends StatefulWidget {
  const ArrDetailScreen({super.key, required this.def, required this.item});
  final ArrDef def;
  final Map<String, dynamic> item;

  @override
  State<ArrDetailScreen> createState() => _ArrDetailScreenState();
}

class _ArrDetailScreenState extends State<ArrDetailScreen> {
  late Map<String, dynamic> item = Map<String, dynamic>.from(widget.item);
  int? _openSeason;
  List<Map<String, dynamic>>? _episodes;

  ArrDef get def => widget.def;
  dynamic get id => item['id'];

  Future<void> _save(Map<String, dynamic> next, String done) async {
    try {
      final saved = await Api.put(def.path('/${def.entity}/$id'), next);
      if (!mounted) return;
      setState(() {
        item = saved is Map<String, dynamic> ? saved : next;
      });
      libraryChanged.value++;
      toast(context, done);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  void _toggleMonitor() {
    final on = item['monitored'] == true;
    _save({...item, 'monitored': !on}, on ? 'Deixou de ser monitorizado' : 'Monitorizado');
  }

  void _toggleSeason(int number) {
    final seasons = [
      for (final s in (item['seasons'] as List? ?? const []))
        if (s is Map && s['seasonNumber'] == number) {...s, 'monitored': s['monitored'] != true} else s,
    ];
    _save({...item, 'seasons': seasons}, 'Temporada $number atualizada');
  }

  Future<void> _delete() async {
    final ok = await confirm(context, 'Apagar ${def.name(item)}?', 'Sai da biblioteca. Os ficheiros no disco não são apagados.', 'Apagar');
    if (!ok || !mounted) return;
    final done = await act(context, () => Api.delete(def.path('/${def.entity}/$id?deleteFiles=false')), 'Removido da biblioteca');
    if (!done) return;
    libraryChanged.value++;
    if (mounted) Navigator.pop(context);
  }

  Future<void> _loadEpisodes() async {
    if (_episodes != null) return;
    try {
      final list = await Api.get(def.path('/episode?seriesId=$id')) as List;
      if (mounted) setState(() => _episodes = list.cast<Map<String, dynamic>>());
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  /// Pergunta ao servidor porque é que o título não chegou à biblioteca e mostra as causas.
  void _diagnose() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Loader<Map<String, dynamic>>(
              load: () async => await Api.get('/api/diagnose?service=${def.svc}&id=$id') as Map<String, dynamic>,
              builder: (context, d, _) {
                final list = ((d['findings'] as List?) ?? const []).cast<Map<String, dynamic>>();
                final canSearch = list.any((f) => f['fix'] == 'search');
                final canMonitor = list.any((f) => f['fix'] == 'monitor');
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Diagnóstico', style: heading(22)),
                    const SizedBox(height: 12),
                    for (final f in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(f['level'] == 'ok' ? Icons.check_circle_rounded : (f['level'] == 'bad' ? Icons.error_rounded : Icons.info_rounded),
                                size: 20, color: f['level'] == 'ok' ? C.green : (f['level'] == 'bad' ? C.red : C.accent)),
                            const SizedBox(width: 10),
                            Expanded(child: Text(str(f['text']), style: const TextStyle(height: 1.4))),
                          ],
                        ),
                      ),
                    if (canMonitor)
                      FilledButton(
                        onPressed: () {
                          Navigator.pop(c);
                          _toggleMonitor();
                        },
                        child: const Text('Passar a monitorizar'),
                      ),
                    if (canSearch) ...[
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () {
                          Navigator.pop(c);
                          act(this.context, () => Api.post(def.path('/command'), def.searchBody(id)), 'Pesquisa automática iniciada');
                        },
                        child: const Text('Procurar outra vez'),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  String get _meta {
    switch (def.svc) {
      case 'radarr':
        return [
          str(item['year']),
          if (numOf(item['runtime']) > 0) '${numOf(item['runtime']).toInt()} min',
          ...((item['genres'] as List?) ?? const []).take(2).map(str),
        ].join(' · ');
      case 'sonarr':
        return [str(item['year']), str(item['network']), item['status'] == 'continuing' ? 'em exibição' : 'terminada'].where((s) => s.isNotEmpty).join(' · ');
      default:
        return arrInfo(def, item);
    }
  }

  Widget _info(String label, String value) {
    return Expanded(
      child: Panel(
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: C.muted)),
            const SizedBox(height: 2),
            Text(value.isEmpty ? '—' : value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }

  List<Widget> _seasons() {
    final seasons = ((item['seasons'] as List?) ?? const []).cast<Map<String, dynamic>>().toList()
      ..sort((a, b) => numOf(b['seasonNumber']).compareTo(numOf(a['seasonNumber'])));
    final out = <Widget>[const SectionLabel('Temporadas')];
    for (final s in seasons) {
      final n = numOf(s['seasonNumber']).toInt();
      final st = (s['statistics'] as Map?) ?? const {};
      final have = numOf(st['episodeFileCount']), all = numOf(st['totalEpisodeCount']);
      final open = _openSeason == n;
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Panel(
          color: open ? const Color(0xFF1E2129) : C.card,
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          onTap: () {
            setState(() => _openSeason = open ? null : n);
            _loadEpisodes();
          },
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(n == 0 ? 'Especiais' : 'Temporada $n', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                        Text('${have.toInt()} de ${all.toInt()}', style: small),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Bar(all > 0 ? have / all : 0, height: 5, color: all > 0 && have >= all ? C.green : C.accent),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              RoundIcon(s['monitored'] == true ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                  tooltip: s['monitored'] == true ? 'Deixar de monitorizar a temporada' : 'Monitorizar a temporada',
                  background: C.raised, color: s['monitored'] == true ? C.accent : C.muted, onTap: () => _toggleSeason(n)),
              RoundIcon(Icons.search_rounded, tooltip: 'Procurar a temporada completa', background: C.raised, color: C.accent,
                  onTap: () => act(context, () => Api.post(def.path('/command'), {'name': 'SeasonSearch', 'seriesId': id, 'seasonNumber': n}), 'Pesquisa da temporada iniciada')),
            ],
          ),
        ),
      ));
      if (open) {
        final eps = _episodes;
        if (eps == null) {
          out.add(const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())));
        } else {
          final list = eps.where((e) => e['seasonNumber'] == n).toList()
            ..sort((a, b) => numOf(b['episodeNumber']).compareTo(numOf(a['episodeNumber'])));
          for (final e in list) {
            final aired = parseDate(e['airDateUtc']);
            final future = aired == null || aired.isAfter(DateTime.now());
            final (label, color) = e['hasFile'] == true ? ('OK', C.green) : (future ? ('Em breve', C.accent) : ('Em falta', C.red));
            out.add(InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => push(context, ReleasesScreen(def: def, query: 'episodeId=${e['id']}', title: 'T$n E${e['episodeNumber']}')),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12)),
                      child: Text('${e['episodeNumber']}', style: heading(14)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(str(e['title']).isEmpty ? 'Episódio ${e['episodeNumber']}' : str(e['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                          Text(aired == null ? 'data por anunciar' : fmtDay(aired), style: small),
                        ],
                      ),
                    ),
                    Tag(label, color: color, background: C.card),
                  ],
                ),
              ),
            ));
          }
          out.add(const SizedBox(height: 8));
        }
      }
    }
    return out;
  }

  /// Álbuns (Lidarr) ou livros (Readarr) do artista/autor.
  Widget _children() {
    final lidarr = def.svc == 'lidarr';
    return Loader<List<dynamic>>(
      load: () async => await Api.get(def.path(lidarr ? '/album?artistId=$id' : '/book?authorId=$id')) as List<dynamic>,
      builder: (context, data, _) {
        final list = data.cast<Map<String, dynamic>>().toList()..sort((a, b) => str(b['releaseDate']).compareTo(str(a['releaseDate'])));
        if (list.isEmpty) return EmptyNote(lidarr ? 'Sem álbuns.' : 'Sem livros.');
        return Column(
          children: [
            for (final c in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(str(c['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                            Text([fmtDay(c['releaseDate']), if (c['monitored'] != true) 'não monitorizado'].where((s) => s.isNotEmpty).join(' · '), style: small),
                          ],
                        ),
                      ),
                      RoundIcon(Icons.search_rounded, tooltip: 'Procurar agora', background: C.raised, color: C.accent,
                          onTap: () => act(context, () => Api.post(def.path('/command'), {'name': def.missingCmd, def.missingKey: [c['id']]}), 'Pesquisa iniciada')),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final monitored = item['monitored'] == true;
    final badge = arrBadge(def, item);
    return Scaffold(
      body: SafeArea(
        child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Row(
                children: [
                  RoundIcon(Icons.arrow_back_ios_new_rounded, tooltip: 'Voltar', onTap: () => Navigator.pop(context)),
                  const Spacer(),
                  RoundIcon(Icons.delete_outline_rounded, tooltip: 'Apagar da biblioteca', onTap: _delete),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SizedBox(width: 104, height: 152, child: Poster(url: posterOf(item), title: def.name(item), radius: 16, showTitle: false)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(def.name(item), maxLines: 3, overflow: TextOverflow.ellipsis, style: heading(26)),
                        const SizedBox(height: 6),
                        Text(_meta, style: small),
                        const SizedBox(height: 8),
                        Tag(badge.$1, color: badge.$2, background: C.card),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => act(context, () => Api.post(def.path('/command'), def.searchBody(id)), 'Pesquisa automática iniciada'),
                      child: const Text('Pesquisa automática'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: OutlinedButton(onPressed: _toggleMonitor, child: Text(monitored ? 'Monitorizado' : 'Não monitorizado'))),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _info('Pasta', str(item['path']).split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).lastOrNull ?? ''),
                  const SizedBox(width: 8),
                  _info('No disco', fmtBytes(numOf(item['sizeOnDisk'] ?? (item['statistics'] as Map?)?['sizeOnDisk']))),
                  const SizedBox(width: 8),
                  _info('Adicionado', fmtDay(item['added'])),
                ],
              ),
              if (str(item['overview']).isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(str(item['overview']), maxLines: 5, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFB4BAC5), height: 1.45, fontSize: 13)),
              ],
              if (def.svc == 'radarr' || def.svc == 'sonarr') ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _diagnose,
                  icon: const Icon(Icons.troubleshoot_rounded, size: 20),
                  label: const Text('Porque não descarregou?'),
                ),
              ],
              if (def.svc == 'radarr') ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => push(context, ReleasesScreen(def: def, query: 'movieId=$id', title: def.name(item))),
                  icon: const Icon(Icons.manage_search_rounded, size: 20),
                  label: const Text('Pesquisa manual nos indexadores'),
                ),
              ],
              if (def.svc == 'sonarr') ..._seasons(),
              if (def.svc == 'lidarr' || def.svc == 'readarr') ...[
                SectionLabel(def.svc == 'lidarr' ? 'Álbuns' : 'Livros'),
                _children(),
              ],
            ],
          ),
      ),
    );
  }
}

/// Pesquisa manual: lista o que os indexadores têm e envia a escolha para download.
class ReleasesScreen extends StatelessWidget {
  const ReleasesScreen({super.key, required this.def, required this.query, required this.title});
  final ArrDef def;
  final String query;
  final String title;

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'Pesquisa manual',
      subtitle: title,
      children: [
        Loader<List<dynamic>>(
          load: () async => await Api.get(def.path('/release?$query')) as List<dynamic>,
          builder: (context, data, _) {
            final list = data.cast<Map<String, dynamic>>().toList()..sort((a, b) => numOf(b['size']).compareTo(numOf(a['size'])));
            if (list.isEmpty) return const EmptyNote('Os indexadores não devolveram resultados.');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('${list.length} resultados · por tamanho', style: small)),
                for (final r in list) _ReleaseTile(def: def, r: r),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ReleaseTile extends StatelessWidget {
  const _ReleaseTile({required this.def, required this.r});
  final ArrDef def;
  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) {
    final torrent = r['protocol'] == 'torrent';
    final quality = (((r['quality'] as Map?)?['quality']) as Map?)?['name'];
    final rejected = r['rejected'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        radius: 18,
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(str(r['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Tag(torrent ? 'Torrent' : 'Usenet', color: torrent ? C.blue : C.accent),
                      Text([
                        if (quality != null) str(quality),
                        fmtBytes(numOf(r['size'])),
                        torrent ? '${numOf(r['seeders']).toInt()} seeds' : '${numOf(r['age']).toInt()} dias',
                        str(r['indexer']),
                      ].where((s) => s.isNotEmpty).join(' · '), style: small),
                    ],
                  ),
                  if (rejected)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Rejeitado: ${((r['rejections'] as List?) ?? const []).map(str).join('; ')}',
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: C.red)),
                    ),
                ],
              ),
            ),
            RoundIcon(Icons.download_rounded, tooltip: 'Enviar para download', background: C.raised, color: C.accent,
                onTap: () => act(context, () => Api.post(def.path('/release'), {'guid': r['guid'], 'indexerId': r['indexerId']}), 'Enviado para download')),
          ],
        ),
      ),
    );
  }
}

/// Procurar e adicionar um título novo à biblioteca.
class AddScreen extends StatefulWidget {
  const AddScreen({super.key, required this.def});
  final ArrDef def;

  @override
  State<AddScreen> createState() => _AddScreenState();
}

class _AddScreenState extends State<AddScreen> {
  String _term = '';

  ArrDef get def => widget.def;

  Future<void> _choose(Map<String, dynamic> m) async {
    var roots = <Map<String, dynamic>>[];
    var profiles = <Map<String, dynamic>>[];
    var meta = <Map<String, dynamic>>[];
    try {
      roots = (await Api.get(def.path('/rootfolder')) as List).cast<Map<String, dynamic>>();
      profiles = (await Api.get(def.path('/qualityprofile')) as List).cast<Map<String, dynamic>>();
      if (def.api == '/api/v1') meta = (await Api.get(def.path('/metadataprofile')) as List).cast<Map<String, dynamic>>();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
      return;
    }
    if (!mounted) return;
    if (roots.isEmpty || profiles.isEmpty) {
      toast(context, 'Falta definir a pasta ou o perfil de qualidade no serviço.');
      return;
    }
    String root = str(roots.first['path']);
    dynamic profile = profiles.first['id'];
    dynamic metaId = meta.isEmpty ? null : meta.first['id'];
    final go = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(def.name(m), style: heading(22), maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 14),
                const Text('Pasta', style: small),
                DropdownButton<String>(
                  value: root,
                  isExpanded: true,
                  dropdownColor: C.raised,
                  items: [for (final r in roots) DropdownMenuItem(value: str(r['path']), child: Text(str(r['path']), overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => setSheet(() => root = v ?? root),
                ),
                const SizedBox(height: 8),
                const Text('Perfil de qualidade', style: small),
                DropdownButton<dynamic>(
                  value: profile,
                  isExpanded: true,
                  dropdownColor: C.raised,
                  items: [for (final p in profiles) DropdownMenuItem<dynamic>(value: p['id'], child: Text(str(p['name'])))],
                  onChanged: (v) => setSheet(() => profile = v ?? profile),
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Adicionar e procurar')),
              ],
            ),
          ),
        ),
      ),
    );
    if (go != true || !mounted) return;
    final body = <String, dynamic>{...m, 'rootFolderPath': root, 'qualityProfileId': profile, 'monitored': true};
    switch (def.svc) {
      case 'radarr':
        body['minimumAvailability'] = 'released';
        body['addOptions'] = {'searchForMovie': true};
      case 'sonarr':
        body['seasonFolder'] = true;
        body['addOptions'] = {'searchForMissingEpisodes': true};
      case 'lidarr':
        body['metadataProfileId'] = metaId;
        body['addOptions'] = {'searchForMissingAlbums': true};
      default:
        body['metadataProfileId'] = metaId;
        body['addOptions'] = {'searchForMissingBooks': true};
    }
    final ok = await act(context, () => Api.post(def.path('/${def.entity}'), body), '${def.name(m)} adicionado');
    if (ok) libraryChanged.value++;
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
        title: 'Adicionar',
        subtitle: def.label,
        children: [
          TextField(
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(hintText: 'Escreve o título e carrega em procurar'),
            onSubmitted: (v) => setState(() => _term = v.trim()),
          ),
          const SizedBox(height: 14),
          if (_term.isNotEmpty)
            Loader<List<dynamic>>(
              key: ValueKey('lookup-$_term'),
              load: () async => await Api.get(def.path('/${def.entity}/lookup?term=${Uri.encodeQueryComponent(_term)}')) as List<dynamic>,
              builder: (context, data, _) {
                final list = data.cast<Map<String, dynamic>>();
                if (list.isEmpty) return EmptyNote('Nada encontrado para "$_term".');
                return Column(
                  children: [
                    for (final m in list.take(25))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Panel(
                          padding: const EdgeInsets.all(10),
                          onTap: numOf(m['id']) > 0 ? null : () => _choose(m),
                          child: Row(
                            children: [
                              SizedBox(width: 54, height: 78, child: Poster(url: posterOf(m), title: def.name(m), radius: 12, showTitle: false)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(def.name(m), maxLines: 2, overflow: TextOverflow.ellipsis, style: heading(16)),
                                    const SizedBox(height: 3),
                                    Text(numOf(m['id']) > 0 ? 'Já está na biblioteca' : str(m['year'] ?? m['disambiguation'] ?? ''), style: small),
                                  ],
                                ),
                              ),
                              if (numOf(m['id']) == 0) const Icon(Icons.add_circle_rounded, color: C.accent, size: 28),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
    );
  }
}
