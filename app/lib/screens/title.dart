import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../theme.dart';

/// Envia um título para a biblioteca; contas de consulta deixam um pedido para aprovação.
Future<bool> addTitle(BuildContext context, Map<String, dynamic> m) {
  return act(
    context,
    () => Api.post('/api/discover/add', {'type': m['type'], 'tmdbId': m['tmdbId'], 'title': m['title'], 'poster': m['poster']}),
    Api.canManage ? '${m['title']} adicionado e a procurar' : 'Pedido enviado para aprovação',
  );
}

String addLabel(Map<String, dynamic> m) =>
    Api.canManage ? (m['type'] == 'tv' ? 'Adicionar ao Sonarr' : 'Adicionar ao Radarr') : 'Pedir este título';

/// Ficha completa de um filme ou série: trailer, elenco, onde ver, notas, coleção e parecidos.
class TitleScreen extends StatefulWidget {
  const TitleScreen({super.key, required this.item});
  final Map<String, dynamic> item;

  @override
  State<TitleScreen> createState() => _TitleScreenState();
}

class _TitleScreenState extends State<TitleScreen> {
  final Set<int> _added = {};
  bool _addingAll = false;

  Map<String, dynamic> get item => widget.item;

  bool _has(Map<String, dynamic> m) => m['inLibrary'] == true || _added.contains(numOf(m['tmdbId']).toInt());

  Future<void> _add(Map<String, dynamic> m) async {
    if (await addTitle(context, m) && mounted) setState(() => _added.add(numOf(m['tmdbId']).toInt()));
  }

  Future<void> _addMissing(List<Map<String, dynamic>> parts) async {
    setState(() => _addingAll = true);
    var count = 0;
    for (final p in parts.where((p) => !_has(p))) {
      try {
        await Api.post('/api/discover/add', {'type': 'movie', 'tmdbId': p['tmdbId'], 'title': p['title'], 'poster': p['poster']});
        _added.add(numOf(p['tmdbId']).toInt());
        count++;
      } catch (e) {
        if (mounted) toast(context, '${p['title']}: ${errorText(e)}');
      }
    }
    if (!mounted) return;
    setState(() => _addingAll = false);
    if (count > 0) toast(context, Api.canManage ? '$count filmes adicionados' : '$count pedidos enviados');
  }

  Widget _chips(List<dynamic> list) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [for (final p in list) Tag(str(p is Map ? p['name'] : p), background: C.card)],
    );
  }

  Widget _strip(List<Map<String, dynamic>> list) {
    return SizedBox(
      height: 216,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final m = list[i];
          return SizedBox(
            width: 112,
            child: GestureDetector(
              onTap: () => push(context, TitleScreen(item: m)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: 166, child: Poster(url: str(m['poster']), title: str(m['title']), radius: 16, badge: _has(m) ? 'Tens' : null, badgeColor: C.green)),
                  const SizedBox(height: 6),
                  Text(str(m['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _body(Map<String, dynamic> d) {
    final providers = (d['providers'] as Map?) ?? const {};
    final stream = (providers['stream'] as List?) ?? const [];
    final rent = [...((providers['rent'] as List?) ?? const []), ...((providers['buy'] as List?) ?? const [])];
    final cast = ((d['cast'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final similar = ((d['similar'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final ratings = ((d['ratings'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final collection = d['collection'] as Map<String, dynamic>?;
    final parts = collection == null ? const <Map<String, dynamic>>[] : ((collection['parts'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final missing = parts.where((p) => !_has(p)).length;
    final directors = ((d['directors'] as List?) ?? const []).map(str).toList();
    final trailer = str(d['trailer']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text([
          if (str(d['certification']).isNotEmpty) str(d['certification']),
          if (numOf(d['runtime']) > 0) '${numOf(d['runtime']).toInt()} min',
          if (numOf(d['seasons']) > 0) '${numOf(d['seasons']).toInt()} temporadas',
          ...((d['genres'] as List?) ?? const []).take(3).map(str),
        ].join(' · '), style: small),
        if (ratings.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final r in ratings) Tag('${r['source']} ${str(r['value']).replaceAll('.', ',')}', background: C.card, color: C.accent)]),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: FilledButton(onPressed: _has(d) ? null : () => _add(d), child: Text(_has(d) ? 'Já está na biblioteca' : addLabel(d)))),
            if (trailer.isNotEmpty) ...[
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse(trailer), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                label: const Text('Trailer'),
              ),
            ],
          ],
        ),
        if (str(d['tagline']).isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(str(d['tagline']), style: const TextStyle(fontStyle: FontStyle.italic, color: C.muted)),
        ],
        const SizedBox(height: 10),
        Text(str(d['overview']).isEmpty ? 'Sem sinopse disponível.' : str(d['overview']), style: const TextStyle(color: Color(0xFFB4BAC5), height: 1.5)),
        if (directors.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text('${d['type'] == 'tv' ? 'Criação' : 'Realização'}: ${directors.join(', ')}', style: small)),
        if (stream.isNotEmpty) ...[const SectionLabel('Onde ver em streaming'), _chips(stream)],
        if (stream.isEmpty && rent.isNotEmpty) ...[const SectionLabel('Para alugar ou comprar'), _chips(rent)],
        if (stream.isNotEmpty || rent.isNotEmpty)
          const Padding(padding: EdgeInsets.only(top: 6), child: Text('Disponibilidade segundo o JustWatch, via TMDB.', style: TextStyle(fontSize: 11, color: C.muted))),
        if (cast.isNotEmpty) ...[
          const SectionLabel('Elenco'),
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: cast.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) => SizedBox(
                width: 78,
                child: Column(
                  children: [
                    SizedBox(width: 64, height: 64, child: Poster(url: str(cast[i]['photo']), title: str(cast[i]['name']), radius: 32, showTitle: false)),
                    const SizedBox(height: 6),
                    Text(str(cast[i]['name']), maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                    Text(str(cast[i]['character']), maxLines: 1, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: C.muted)),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (collection != null && parts.length > 1) ...[
          SectionLabel('${collection['name']} · ${parts.length - missing} de ${parts.length}'),
          _strip(parts),
          if (missing > 0)
            OutlinedButton(
              onPressed: _addingAll ? null : () => _addMissing(parts),
              child: Text(_addingAll ? 'A adicionar…' : (Api.canManage ? 'Adicionar os $missing em falta' : 'Pedir os $missing em falta')),
            ),
        ],
        if (similar.isNotEmpty) ...[const SectionLabel('Parecidos'), _strip(similar)],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final backdrop = str(item['backdrop']).isNotEmpty ? str(item['backdrop']) : str(item['poster']);
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          SizedBox(
            height: 250,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Poster(url: backdrop, title: str(item['title']), radius: 0, showTitle: false),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x330A0B0E), Color(0xFF0A0B0E)]),
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RoundIcon(Icons.arrow_back_ios_new_rounded, tooltip: 'Voltar', background: const Color(0x990A0B0E), onTap: () => Navigator.maybePop(context)),
                        const Spacer(),
                        Text(str(item['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: heading(30)),
                        const SizedBox(height: 4),
                        Text('${item['type'] == 'tv' ? 'Série' : 'Filme'}${str(item['date']).length >= 4 ? ' · ${str(item['date']).substring(0, 4)}' : ''}', style: small),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            child: Loader<Map<String, dynamic>>(
              load: () async => await Api.get('/api/title?type=${item['type']}&id=${item['tmdbId']}') as Map<String, dynamic>,
              builder: (context, d, _) => _body(d),
            ),
          ),
        ],
      ),
    );
  }
}
