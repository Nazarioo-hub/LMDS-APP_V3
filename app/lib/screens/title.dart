import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../i18n.dart';
import '../theme.dart';

/// Os perfis que o Radarr/Sonarr trazem de origem ficam de fora; só aparecem se não houver outros.
List<Map<String, dynamic>> ownProfiles(List<Map<String, dynamic>> profiles) {
  const builtIn = {'any', 'sd', 'hd-720p', 'hd-1080p', 'ultra-hd', 'hd - 720p/1080p'};
  final own = profiles.where((p) => !builtIn.contains(str(p['name']).toLowerCase())).toList();
  return own.isEmpty ? profiles : own;
}

/// Perfil de download do Radarr (filmes) ou Sonarr (séries). Devolve null se o utilizador cancelar
/// e 0 quando não há escolha a fazer (o servidor usa então o primeiro perfil).
Future<int?> pickProfile(BuildContext context, String type, String title) async {
  if (!Api.canManage) return 0;
  List<Map<String, dynamic>> profiles;
  try {
    profiles = (await Api.get(Api.px(type == 'tv' ? 'sonarr' : 'radarr', '/api/v3/qualityprofile')) as List).cast<Map<String, dynamic>>();
  } catch (_) {
    return 0;
  }
  profiles = ownProfiles(profiles);
  if (profiles.length == 1) return numOf(profiles.first['id']).toInt();
  if (profiles.isEmpty || !context.mounted) return 0;
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
              child: Text(tr('Perfil de download', 'Download profile'), style: heading(20)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(title, style: small, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in profiles)
                    ListTile(
                      title: Text(str(p['name'])),
                      trailing: const Icon(Icons.chevron_right_rounded, color: C.muted),
                      onTap: () => Navigator.pop(c, numOf(p['id']).toInt()),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Envia um título para a biblioteca; contas de consulta deixam um pedido para aprovação.
Future<bool> addTitle(BuildContext context, Map<String, dynamic> m) async {
  final profile = await pickProfile(context, str(m['type']), str(m['title']));
  if (profile == null || !context.mounted) return false;
  return act(
    context,
    () => Api.post('/api/discover/add', {'type': m['type'], 'tmdbId': m['tmdbId'], 'title': m['title'], 'poster': m['poster'], if (profile > 0) 'qualityProfileId': profile}),
    Api.canManage ? tr('${m['title']} adicionado e a procurar', '${m['title']} added and searching') : tr('Pedido enviado para aprovação', 'Request sent for approval'),
  );
}

String addLabel(Map<String, dynamic> m) =>
    Api.canManage ? (m['type'] == 'tv' ? tr('Adicionar ao Sonarr', 'Add to Sonarr') : tr('Adicionar ao Radarr', 'Add to Radarr')) : tr('Pedir este título', 'Request this title');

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
    final profile = await pickProfile(context, 'movie', str(item['title']));
    if (profile == null || !mounted) return;
    setState(() => _addingAll = true);
    var count = 0;
    for (final p in parts.where((p) => !_has(p))) {
      try {
        await Api.post('/api/discover/add', {'type': 'movie', 'tmdbId': p['tmdbId'], 'title': p['title'], 'poster': p['poster'], if (profile > 0) 'qualityProfileId': profile});
        _added.add(numOf(p['tmdbId']).toInt());
        count++;
      } catch (e) {
        if (mounted) toast(context, '${p['title']}: ${errorText(e)}');
      }
    }
    if (!mounted) return;
    setState(() => _addingAll = false);
    if (count > 0) toast(context, Api.canManage ? tr('$count filmes adicionados', count == 1 ? '1 movie added' : '$count movies added') : tr('$count pedidos enviados', count == 1 ? '1 request sent' : '$count requests sent'));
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
                  SizedBox(height: 166, child: Poster(url: str(m['poster']), title: str(m['title']), radius: 16, badge: _has(m) ? tr('Tens', 'Owned') : null, badgeColor: C.green)),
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
          if (numOf(d['seasons']) > 0) tr('${numOf(d['seasons']).toInt()} temporadas', numOf(d['seasons']).toInt() == 1 ? '1 season' : '${numOf(d['seasons']).toInt()} seasons'),
          ...((d['genres'] as List?) ?? const []).take(3).map(str),
        ].join(' · '), style: small),
        if (ratings.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final r in ratings) Tag('${r['source']} ${str(r['value']).replaceAll('.', ',')}', background: C.card, color: C.accent)]),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: FilledButton(onPressed: _has(d) ? null : () => _add(d), child: Text(_has(d) ? tr('Já está na biblioteca', 'Already in library') : addLabel(d)))),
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
        Text(str(d['overview']).isEmpty ? tr('Sem sinopse disponível.', 'No synopsis available.') : str(d['overview']), style: const TextStyle(color: Color(0xFFB4BAC5), height: 1.5)),
        if (directors.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text('${d['type'] == 'tv' ? tr('Criação', 'Created by') : tr('Realização', 'Directed by')}: ${directors.join(', ')}', style: small)),
        if (stream.isNotEmpty) ...[SectionLabel(tr('Onde ver em streaming', 'Where to stream')), _chips(stream)],
        if (stream.isEmpty && rent.isNotEmpty) ...[SectionLabel(tr('Para alugar ou comprar', 'Rent or buy')), _chips(rent)],
        if (stream.isNotEmpty || rent.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('Disponibilidade segundo o JustWatch, via TMDB.', 'Availability according to JustWatch, via TMDB.'), style: const TextStyle(fontSize: 11, color: C.muted))),
        if (cast.isNotEmpty) ...[
          SectionLabel(tr('Elenco', 'Cast')),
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
          SectionLabel('${collection['name']} · ${tr('${parts.length - missing} de ${parts.length}', '${parts.length - missing} of ${parts.length}')}'),
          _strip(parts),
          if (missing > 0)
            OutlinedButton(
              onPressed: _addingAll ? null : () => _addMissing(parts),
              child: Text(_addingAll ? tr('A adicionar…', 'Adding…') : (Api.canManage ? tr('Adicionar os $missing em falta', 'Add the $missing missing') : tr('Pedir os $missing em falta', 'Request the $missing missing'))),
            ),
        ],
        if (similar.isNotEmpty) ...[SectionLabel(tr('Parecidos', 'Similar')), _strip(similar)],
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
                        RoundIcon(Icons.arrow_back_ios_new_rounded, tooltip: tr('Voltar', 'Back'), background: const Color(0x990A0B0E), onTap: () => Navigator.maybePop(context)),
                        const Spacer(),
                        Text(str(item['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: heading(30)),
                        const SizedBox(height: 4),
                        Text('${item['type'] == 'tv' ? tr('Série', 'Series') : tr('Filme', 'Movie')}${str(item['date']).length >= 4 ? ' · ${str(item['date']).substring(0, 4)}' : ''}', style: small),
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
