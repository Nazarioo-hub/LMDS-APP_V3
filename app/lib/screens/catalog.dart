import 'package:flutter/material.dart';

import '../api.dart';
import '../i18n.dart';
import '../theme.dart';
import 'title.dart';

/// Catálogo completo: todos os filmes e séries do TMDB, filtrados por plataforma de
/// streaming, género, ano e ordenação, mais as listas do Trakt quando o servidor as tem.
class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _scroll = ScrollController();
  final _search = TextEditingController();

  String _type = 'movie';
  int? _provider;
  int? _genre;
  int? _year;
  String _sort = 'popular';
  String _source = '';
  String _query = '';

  Map<String, dynamic>? _options;
  final List<Map<String, dynamic>> _items = [];
  final Set<String> _added = {};
  int _page = 0;
  int _totalPages = 1;
  int _total = 0;
  bool _loading = false;
  String? _error;
  int _request = 0;

  static Map<String, String> get _sorts => {
        'popular': tr('Mais populares', 'Most popular'),
        'rating': tr('Mais bem avaliados', 'Top rated'),
        'recent': tr('Mais recentes', 'Most recent'),
      };
  static Map<String, String> get _sources => {
        '': tr('Catálogo TMDB', 'TMDB catalogue'),
        'foryou': tr('Para ti · com base na tua biblioteca', 'For you · based on your library'),
        'trakt:trending': tr('Trakt · a ver agora', 'Trakt · watching now'),
        'trakt:popular': tr('Trakt · populares', 'Trakt · popular'),
        'trakt:anticipated': tr('Trakt · mais aguardados', 'Trakt · most anticipated'),
        'trakt:watched': tr('Trakt · mais vistos da semana', 'Trakt · most watched this week'),
      };

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _more();
    });
    _loadOptions();
    _more();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    try {
      final o = await Api.get('/api/catalog/options?type=$_type') as Map<String, dynamic>;
      if (mounted) setState(() => _options = o);
    } catch (_) {
      // Sem opções, o catálogo funciona na mesma; só ficam escondidos os filtros.
    }
  }

  /// Aplica uma alteração aos filtros e recomeça a lista do início.
  void _apply(VoidCallback change) {
    setState(() {
      change();
      _items.clear();
      _page = 0;
      _totalPages = 1;
      _total = 0;
      _error = null;
      _loading = false;
      _request++;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _more();
  }

  Future<void> _more() async {
    if (_loading || _error != null || _page >= _totalPages) return;
    final mine = _request;
    setState(() => _loading = true);
    final params = <String, String>{
      'type': _type,
      'page': '${_page + 1}',
      if (_query.isNotEmpty) 'q': _query,
      if (_query.isEmpty && _source.isNotEmpty) 'source': _source,
      if (_query.isEmpty && _source.isEmpty) 'sort': _sort,
      if (_query.isEmpty && _source.isEmpty && _provider != null) 'provider': '$_provider',
      if (_query.isEmpty && _source.isEmpty && _genre != null) 'genre': '$_genre',
      if (_query.isEmpty && _source.isEmpty && _year != null) 'year': '$_year',
    };
    try {
      final d = await Api.get('/api/catalog?${Uri(queryParameters: params).query}') as Map<String, dynamic>;
      // Se os filtros mudaram enquanto esperávamos, esta resposta já não interessa.
      if (!mounted || mine != _request) return;
      setState(() {
        _items.addAll(((d['items'] as List?) ?? const []).cast<Map<String, dynamic>>());
        _page = numOf(d['page']).toInt();
        _totalPages = numOf(d['totalPages']).toInt();
        _total = numOf(d['total']).toInt();
        _loading = false;
      });
    } catch (e) {
      if (!mounted || mine != _request) return;
      setState(() {
        _error = errorText(e);
        _loading = false;
      });
    }
  }

  String _key(Map<String, dynamic> m) => '${m['type']}-${m['tmdbId']}';
  bool _has(Map<String, dynamic> m) => m['inLibrary'] == true || _added.contains(_key(m));

  Future<void> _add(Map<String, dynamic> m) async {
    if (await addTitle(context, m) && mounted) setState(() => _added.add(_key(m)));
  }

  void _details(Map<String, dynamic> m) => push(context, TitleScreen(item: m));

  /// Folha com uma lista de opções; devolve o índice escolhido.
  Future<int?> _pick(String title, List<String> labels, int current) {
    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Align(alignment: Alignment.centerLeft, child: Text(title, style: heading(20)))),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: labels.length,
                  itemBuilder: (_, i) => ListTile(
                    title: Text(labels[i]),
                    trailing: i == current ? const Icon(Icons.check_rounded, color: C.accent) : null,
                    onTap: () => Navigator.pop(c, i),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterButton(String label, bool active, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: active ? C.accentSoft : C.card,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: active ? C.accent : const Color(0xFFC5CAD3))),
                const SizedBox(width: 4),
                Icon(Icons.expand_more_rounded, size: 18, color: active ? C.accent : C.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final providers = ((_options?['providers'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final genres = ((_options?['genres'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final hasTrakt = _options?['hasTrakt'] == true;
    final filtering = _query.isEmpty && _source.isEmpty;
    final genreName = _genre == null ? null : genres.where((g) => g['id'] == _genre).map((g) => str(g['name'])).firstOrNull;
    final sourceKeys = _sources.keys.where((k) => hasTrakt || !k.startsWith('trakt:')).toList();
    final years = [for (var y = DateTime.now().year + 1; y >= 1950; y--) y];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 0, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: Row(
              children: [
                RoundIcon(Icons.arrow_back_ios_new_rounded, tooltip: tr('Voltar', 'Back'), onTap: () => Navigator.maybePop(context)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_total > 0 ? tr('$_total títulos', _total == 1 ? '1 title' : '$_total titles') : (_sources[_source] ?? ''), style: small, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(tr('Catálogo', 'Catalogue'), style: heading(26)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: _type == 'tv' ? tr('Procurar uma série', 'Search for a series') : tr('Procurar um filme', 'Search for a movie'),
                prefixIcon: const Icon(Icons.search_rounded, color: C.muted),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: tr('Limpar pesquisa', 'Clear search'),
                        icon: const Icon(Icons.close_rounded, color: C.muted),
                        onPressed: () {
                          _search.clear();
                          _apply(() => _query = '');
                        },
                      ),
              ),
              onSubmitted: (v) => _apply(() => _query = v.trim()),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(right: 20),
              children: [
                Pill(tr('Filmes', 'Movies'), selected: _type == 'movie', onTap: () {
                  if (_type == 'movie') return;
                  _apply(() {
                    _type = 'movie';
                    _genre = null;
                    _provider = null;
                  });
                  _loadOptions();
                }),
                const SizedBox(width: 8),
                Pill(tr('Séries', 'Series'), selected: _type == 'tv', onTap: () {
                  if (_type == 'tv') return;
                  _apply(() {
                    _type = 'tv';
                    _genre = null;
                    _provider = null;
                  });
                  _loadOptions();
                }),
                const SizedBox(width: 8),
                if (filtering) ...[
                  _filterButton(genreName ?? tr('Género', 'Genre'), _genre != null, () async {
                    final i = await _pick(tr('Género', 'Genre'), [tr('Todos', 'All'), for (final g in genres) str(g['name'])], _genre == null ? 0 : genres.indexWhere((g) => g['id'] == _genre) + 1);
                    if (i != null) _apply(() => _genre = i == 0 ? null : numOf(genres[i - 1]['id']).toInt());
                  }),
                  _filterButton(_year == null ? tr('Ano', 'Year') : '$_year', _year != null, () async {
                    final i = await _pick(tr('Ano', 'Year'), [tr('Todos', 'All'), for (final y in years) '$y'], _year == null ? 0 : years.indexOf(_year!) + 1);
                    if (i != null) _apply(() => _year = i == 0 ? null : years[i - 1]);
                  }),
                  _filterButton(_sorts[_sort]!, _sort != 'popular', () async {
                    final keys = _sorts.keys.toList();
                    final i = await _pick(tr('Ordenar por', 'Sort by'), _sorts.values.toList(), keys.indexOf(_sort));
                    if (i != null) _apply(() => _sort = keys[i]);
                  }),
                ],
                if (_query.isEmpty)
                  _filterButton(_source.isEmpty ? tr('Listas', 'Lists') : _sources[_source]!, _source.isNotEmpty, () async {
                    final i = await _pick(tr('Origem da lista', 'List source'), [for (final k in sourceKeys) _sources[k]!], sourceKeys.indexOf(_source));
                    if (i != null) _apply(() => _source = sourceKeys[i]);
                  }),
              ],
            ),
          ),
          if (filtering && providers.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 20),
                itemCount: providers.length + 1,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  if (i == 0) return Pill(tr('Todas as plataformas', 'All platforms'), selected: _provider == null, onTap: () => _apply(() => _provider = null));
                  final p = providers[i - 1];
                  final id = numOf(p['id']).toInt();
                  return Pill(str(p['name']), selected: _provider == id, onTap: () => _apply(() => _provider = _provider == id ? null : id));
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tile(Map<String, dynamic> m) {
    final has = _has(m);
    final vote = numOf(m['vote']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onTap: () => _details(m),
                  child: Poster(url: str(m['poster']), title: str(m['title']), badge: vote > 0 ? vote.toStringAsFixed(1).replaceAll('.', ',') : null),
                ),
              ),
              Positioned(
                right: -4,
                bottom: -4,
                child: Container(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: has ? C.green : C.accent, border: Border.all(color: C.bg, width: 3)),
                  child: IconButton(
                    tooltip: has ? tr('${m['title']} já está na biblioteca', '${m['title']} is already in the library') : tr('Adicionar ${m['title']}', 'Add ${m['title']}'),
                    onPressed: has ? null : () => _add(m),
                    icon: Icon(has ? Icons.check_rounded : Icons.add_rounded, color: C.onAccent, size: 20),
                    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(str(m['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        Text(has ? tr('Na tua biblioteca', 'In your library') : (str(m['date']).length >= 4 ? str(m['date']).substring(0, 4) : ''), maxLines: 1, style: const TextStyle(fontSize: 11, color: C.muted)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final done = _page >= _totalPages && !_loading;
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(child: _header()),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 150, mainAxisSpacing: 14, crossAxisSpacing: 12, childAspectRatio: 0.55),
                delegate: SliverChildBuilderDelegate((_, i) => _tile(_items[i]), childCount: _items.length),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 32),
                child: _error != null
                    ? EmptyNote(_error!, action: tr('Tentar outra vez', 'Try again'), onAction: () {
                        setState(() => _error = null);
                        _more();
                      })
                    : _loading
                        ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                        : (_items.isEmpty
                            ? EmptyNote(tr('Nada encontrado com estes filtros. Experimenta outra plataforma ou tira um filtro.', 'Nothing found with these filters. Try another platform or remove a filter.'))
                            : (done ? EmptyNote(tr('Chegaste ao fim da lista.', 'You have reached the end of the list.')) : const SizedBox(height: 24))),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
