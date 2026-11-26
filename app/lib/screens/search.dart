import 'package:flutter/material.dart';

import '../api.dart';
import '../i18n.dart';
import '../theme.dart';

/// Pesquisa em todos os indexadores (Prowlarr e Jackett) de uma vez.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  String _term = '';
  int _filter = 0;
  int _sort = 0;
  final Set<String> _sent = {};

  static List<String> get _filters => [tr('Tudo', 'All'), 'Usenet', 'Torrent'];
  static List<String> get _sorts => [tr('Mais recentes', 'Newest'), tr('Maiores', 'Largest'), tr('Mais seeds', 'Most seeds')];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _grab(Map<String, dynamic> r) async {
    try {
      final res = await Api.post('/api/search/grab', {'id': r['id']}) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => _sent.add(str(r['id'])));
      toast(context, tr('Enviado para ${str(res['sentTo'])}', 'Sent to ${str(res['sentTo'])}'));
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  List<Map<String, dynamic>> _arrange(List<dynamic> data) {
    var list = data.cast<Map<String, dynamic>>().toList();
    if (_filter == 1) list = list.where((r) => r['protocol'] == 'usenet').toList();
    if (_filter == 2) list = list.where((r) => r['protocol'] == 'torrent').toList();
    switch (_sort) {
      case 0:
        list.sort((a, b) => numOf(a['ageDays'] ?? 99999).compareTo(numOf(b['ageDays'] ?? 99999)));
      case 1:
        list.sort((a, b) => numOf(b['size']).compareTo(numOf(a['size'])));
      default:
        list.sort((a, b) => numOf(b['seeders']).compareTo(numOf(a['seeders'])));
    }
    return list;
  }

  Widget _tile(Map<String, dynamic> r) {
    final torrent = r['protocol'] == 'torrent';
    final sent = _sent.contains(str(r['id']));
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
                        fmtBytes(numOf(r['size'])),
                        if (torrent && r['seeders'] != null) '${numOf(r['seeders']).toInt()} seeds',
                        if (r['ageDays'] != null) '${numOf(r['ageDays']).toInt()} ${numOf(r['ageDays']).toInt() == 1 ? tr('dia', 'day') : tr('dias', 'days')}',
                        str(r['indexer']),
                      ].where((s) => s.isNotEmpty).join(' · '), style: small),
                    ],
                  ),
                ],
              ),
            ),
            RoundIcon(sent ? Icons.check_rounded : Icons.download_rounded,
                tooltip: sent ? tr('Já enviado', 'Already sent') : tr('Enviar para download', 'Send to download'),
                background: C.raised,
                color: sent ? C.green : C.accent,
                onTap: sent ? null : () => _grab(r)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, navSpace),
      children: [
        Text(tr('Prowlarr e Jackett', 'Prowlarr and Jackett'), style: small),
        Text(tr('Pesquisa', 'Search'), style: heading(28)),
        const SizedBox(height: 12),
        TextField(
          controller: _ctrl,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: tr('Procurar em todos os indexadores', 'Search all indexers'),
            prefixIcon: const Icon(Icons.search_rounded, color: C.muted),
            suffixIcon: _term.isEmpty
                ? null
                : IconButton(
                    tooltip: tr('Limpar pesquisa', 'Clear search'),
                    icon: const Icon(Icons.close_rounded, color: C.muted),
                    onPressed: () => setState(() {
                      _ctrl.clear();
                      _term = '';
                    }),
                  ),
          ),
          onSubmitted: (v) => setState(() {
            _term = v.trim();
            _sent.clear();
          }),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: PillRow(labels: _filters, selected: _filter, onSelect: (i) => setState(() => _filter = i))),
            PopupMenuButton<int>(
              tooltip: tr('Ordenar resultados', 'Sort results'),
              color: C.raised,
              initialValue: _sort,
              onSelected: (v) => setState(() => _sort = v),
              itemBuilder: (_) => [for (var i = 0; i < _sorts.length; i++) PopupMenuItem<int>(value: i, child: Text(_sorts[i]))],
              child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.sort_rounded, color: C.text)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_term.isEmpty)
          EmptyNote(tr('Escreve um título e carrega em procurar. Os resultados vêm de todos os indexadores configurados no servidor.', 'Type a title and press search. Results come from all indexers configured on the server.'))
        else
          Loader<List<dynamic>>(
            key: ValueKey('search-$_term'),
            load: () async => await Api.get('/api/search?q=${Uri.encodeQueryComponent(_term)}') as List<dynamic>,
            builder: (context, data, _) {
              final list = _arrange(data);
              if (list.isEmpty) return EmptyNote(tr('Sem resultados para "$_term".', 'No results for "$_term".'));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('${list.length} ${list.length == 1 ? tr('resultado', 'result') : tr('resultados', 'results')} · ${_sorts[_sort].toLowerCase()}', style: small)),
                  for (final r in list.take(150)) _tile(r),
                ],
              );
            },
          ),
      ],
    );
  }
}
