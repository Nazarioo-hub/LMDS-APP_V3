import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import 'arr_detail.dart';
import 'calendar.dart';

/// O que muda entre Radarr, Sonarr, Lidarr e Readarr; o resto do código é comum aos quatro.
class ArrDef {
  const ArrDef(this.svc, this.label, this.api, this.entity, this.nameKey, this.missingCmd, this.missingKey, this.include);
  final String svc;
  final String label;
  final String api;
  final String entity;
  final String nameKey;
  final String missingCmd;
  final String missingKey;
  final String include;

  String path(String rest) => Api.px(svc, '$api$rest');

  /// Comando de pesquisa automática para um item da biblioteca.
  Map<String, dynamic> searchBody(dynamic id) {
    switch (svc) {
      case 'radarr':
        return {'name': 'MoviesSearch', 'movieIds': [id]};
      case 'sonarr':
        return {'name': 'SeriesSearch', 'seriesId': id};
      case 'lidarr':
        return {'name': 'ArtistSearch', 'artistId': id};
      default:
        return {'name': 'AuthorSearch', 'authorId': id};
    }
  }

  String name(Map<String, dynamic> item) => str(item[nameKey]);
}

const arrDefs = [
  ArrDef('radarr', 'Filmes', '/api/v3', 'movie', 'title', 'MoviesSearch', 'movieIds', ''),
  ArrDef('sonarr', 'Séries', '/api/v3', 'series', 'title', 'EpisodeSearch', 'episodeIds', '&includeSeries=true'),
  ArrDef('lidarr', 'Música', '/api/v1', 'artist', 'artistName', 'AlbumSearch', 'albumIds', '&includeArtist=true'),
  ArrDef('readarr', 'Livros', '/api/v1', 'author', 'authorName', 'BookSearch', 'bookIds', '&includeAuthor=true'),
];

/// Sobe sempre que a biblioteca muda noutro ecrã, para a grelha se atualizar.
final ValueNotifier<int> libraryChanged = ValueNotifier<int>(0);

String? posterOf(dynamic item) {
  if (item is! Map) return null;
  final images = item['images'];
  if (images is! List) return null;
  for (final kind in const ['poster', 'cover']) {
    for (final i in images) {
      if (i is Map && i['coverType'] == kind) {
        final url = str(i['remoteUrl']);
        if (url.startsWith('http')) return url;
      }
    }
  }
  return null;
}

/// Estado resumido de um item: texto e cor da etiqueta sobre o cartaz.
(String, Color) arrBadge(ArrDef def, Map<String, dynamic> m) {
  final st = (m['statistics'] as Map?) ?? const {};
  switch (def.svc) {
    case 'radarr':
      if (m['hasFile'] == true) return ('OK', C.green);
      return m['monitored'] == true ? ('Em falta', C.red) : ('Parado', C.muted);
    case 'sonarr':
      final have = numOf(st['episodeFileCount']), all = numOf(st['episodeCount']);
      if (all > 0 && have >= all) return (m['status'] == 'continuing' ? 'A sair' : 'OK', m['status'] == 'continuing' ? C.accent : C.green);
      return ('${have.toInt()}/${all.toInt()}', C.red);
    case 'lidarr':
      final have = numOf(st['trackFileCount']), all = numOf(st['trackCount']);
      return all > 0 && have >= all ? ('OK', C.green) : ('${have.toInt()}/${all.toInt()}', C.red);
    default:
      final have = numOf(st['bookFileCount']), all = numOf(st['bookCount']);
      return all > 0 && have >= all ? ('OK', C.green) : ('${have.toInt()}/${all.toInt()}', C.red);
  }
}

String arrInfo(ArrDef def, Map<String, dynamic> m) {
  final st = (m['statistics'] as Map?) ?? const {};
  switch (def.svc) {
    case 'radarr':
      final quality = (((m['movieFile'] as Map?)?['quality'] as Map?)?['quality'] as Map?)?['name'];
      return [str(m['year']), if (quality != null) str(quality), if (numOf(m['sizeOnDisk']) > 0) fmtBytes(numOf(m['sizeOnDisk']))].join(' · ');
    case 'sonarr':
      return '${numOf(st['seasonCount']).toInt()} temp. · ${fmtBytes(numOf(st['sizeOnDisk']))}';
    case 'lidarr':
      return '${numOf(st['albumCount']).toInt()} álbuns · ${fmtBytes(numOf(st['sizeOnDisk']))}';
    default:
      return '${numOf(st['bookCount']).toInt()} livros · ${fmtBytes(numOf(st['sizeOnDisk']))}';
  }
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  int _def = 0;
  int _view = 0;
  int _round = 0;
  bool _searching = false;
  String _filter = '';

  ArrDef get def => arrDefs[_def];

  void _refresh() {
    if (mounted) setState(() => _round++);
  }

  @override
  void initState() {
    super.initState();
    libraryChanged.addListener(_refresh);
  }

  @override
  void dispose() {
    libraryChanged.removeListener(_refresh);
    super.dispose();
  }

  Widget _grid() {
    return Loader<List<dynamic>>(
      key: ValueKey('lib-${def.svc}-$_round'),
      load: () async => await Api.get(def.path('/${def.entity}')) as List<dynamic>,
      builder: (context, data, reload) {
        var items = data.cast<Map<String, dynamic>>().toList();
        items.sort((a, b) => str(a['sortTitle'] ?? def.name(a)).toLowerCase().compareTo(str(b['sortTitle'] ?? def.name(b)).toLowerCase()));
        if (_filter.isNotEmpty) items = items.where((m) => def.name(m).toLowerCase().contains(_filter.toLowerCase())).toList();
        if (items.isEmpty) {
          return EmptyNote(_filter.isEmpty ? 'A biblioteca está vazia. Usa o botão + para adicionar.' : 'Nada encontrado para "$_filter".');
        }
        return RefreshIndicator(
          color: C.accent,
          backgroundColor: C.raised,
          onRefresh: reload,
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, navSpace),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 150, mainAxisSpacing: 12, crossAxisSpacing: 10, childAspectRatio: 0.56),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final m = items[i];
              final badge = arrBadge(def, m);
              return GestureDetector(
                onTap: () => push(context, ArrDetailScreen(def: def, item: m)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Poster(url: posterOf(m), title: def.name(m), badge: badge.$1, badgeColor: badge.$2)),
                    const SizedBox(height: 5),
                    Text(def.name(m), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    Text(arrInfo(def, m), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: C.muted)),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  String _missingTitle(Map<String, dynamic> r) {
    switch (def.svc) {
      case 'sonarr':
        return '${str((r['series'] as Map?)?['title'])} · T${r['seasonNumber']} E${r['episodeNumber']}';
      case 'lidarr':
        return '${str((r['artist'] as Map?)?['artistName'])} · ${str(r['title'])}';
      case 'readarr':
        return '${str((r['author'] as Map?)?['authorName'])} · ${str(r['title'])}';
      default:
        return '${str(r['title'])} (${str(r['year'])})';
    }
  }

  Widget _missing() {
    return Loader<Map<String, dynamic>>(
      key: ValueKey('missing-${def.svc}-$_round'),
      load: () async => await Api.get(def.path('/wanted/missing?page=1&pageSize=50${def.include}')) as Map<String, dynamic>,
      builder: (context, data, reload) {
        final records = ((data['records'] as List?) ?? const []).cast<Map<String, dynamic>>();
        if (records.isEmpty) return const EmptyNote('Nada em falta. Está tudo na biblioteca.');
        return RefreshIndicator(
          color: C.accent,
          backgroundColor: C.raised,
          onRefresh: reload,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, navSpace),
            itemCount: records.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final r = records[i];
              final date = r['airDateUtc'] ?? r['releaseDate'] ?? r['digitalRelease'] ?? r['inCinemas'];
              return Panel(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_missingTitle(r), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                          if (date != null) Text(fmtDay(date), style: small),
                        ],
                      ),
                    ),
                    RoundIcon(Icons.search_rounded, tooltip: 'Procurar agora', color: C.accent, background: C.raised,
                        onTap: () => act(context, () => Api.post(def.path('/command'), {'name': def.missingCmd, def.missingKey: [r['id']]}), 'Pesquisa iniciada')),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _queue() {
    return Loader<Map<String, dynamic>>(
      key: ValueKey('queue-${def.svc}-$_round'),
      every: const Duration(seconds: 8),
      load: () async => await Api.get(def.path('/queue?page=1&pageSize=50')) as Map<String, dynamic>,
      builder: (context, data, reload) {
        final records = ((data['records'] as List?) ?? const []).cast<Map<String, dynamic>>();
        if (records.isEmpty) return const EmptyNote('A fila está vazia.');
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, navSpace),
          itemCount: records.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final r = records[i];
            final size = numOf(r['size']), left = numOf(r['sizeleft']);
            final failed = str(r['trackedDownloadStatus']) == 'warning' || str(r['trackedDownloadStatus']) == 'error';
            return Panel(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(str(r['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                        const SizedBox(height: 7),
                        Bar(size > 0 ? (size - left) / size : 0, color: failed ? C.red : C.accent, height: 5),
                        const SizedBox(height: 5),
                        Text('${str(r['status'])} · ${fmtBytes(size)}${str(r['timeleft']).isNotEmpty ? ' · ${str(r['timeleft'])}' : ''}', style: small),
                      ],
                    ),
                  ),
                  RoundIcon(Icons.close_rounded, tooltip: 'Remover da fila', background: C.raised, onTap: () async {
                    if (!await confirm(context, 'Remover da fila?', 'O download também é removido do cliente.', 'Remover')) return;
                    if (!context.mounted) return;
                    if (await act(context, () => Api.delete(def.path('/queue/${r['id']}?removeFromClient=true&blocklist=false')), 'Removido')) reload();
                  }),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: _searching
                    ? TextField(
                        autofocus: true,
                        decoration: InputDecoration(hintText: 'Filtrar ${def.label.toLowerCase()}'),
                        onChanged: (v) => setState(() => _filter = v.trim()),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [Text(def.svc[0].toUpperCase() + def.svc.substring(1), style: small), Text('Biblioteca', style: heading(28))],
                      ),
              ),
              const SizedBox(width: 8),
              RoundIcon(_searching ? Icons.close_rounded : Icons.filter_list_rounded, tooltip: _searching ? 'Fechar filtro' : 'Filtrar', onTap: () {
                setState(() {
                  _searching = !_searching;
                  _filter = '';
                });
              }),
              const SizedBox(width: 8),
              RoundIcon(Icons.add_rounded, tooltip: 'Adicionar à biblioteca', color: C.onAccent, background: C.accent, onTap: () => push(context, AddScreen(def: def))),
            ],
          ),
        ),
        PillRow(
          labels: [for (final d in arrDefs) d.label],
          selected: _def,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          onSelect: (i) => setState(() {
            _def = i;
            _filter = '';
            _searching = false;
          }),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              for (var i = 0; i < 3; i++) ...[
                Pill(const ['Todos', 'Em falta', 'Fila'][i], selected: _view == i, onTap: () => setState(() => _view = i)),
                const SizedBox(width: 8),
              ],
              ActionChip(
                label: const Text('Calendário', style: TextStyle(color: C.accent, fontWeight: FontWeight.w600, fontSize: 13)),
                backgroundColor: C.accentSoft,
                side: BorderSide.none,
                shape: const StadiumBorder(),
                onPressed: () => push(context, const CalendarScreen()),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(child: _view == 0 ? _grid() : (_view == 1 ? _missing() : _queue())),
      ],
    );
  }
}
