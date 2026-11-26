import 'package:flutter/material.dart';

import '../api.dart';
import '../i18n.dart';
import '../theme.dart';
import 'activity.dart';
import 'catalog.dart';
import 'notifications.dart';
import 'title.dart';

const _lists = ['upcoming', 'now', 'trending', 'tv'];
List<String> get _listLabels => [tr('Em breve', 'Coming soon'), tr('Já disponíveis', 'Available now'), tr('Tendências', 'Trending'), tr('Séries', 'Series')];

/// Painel: galeria de novidades e resumo do que está a acontecer no servidor.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _list = _lists.indexOf(Prefs.discoverList).clamp(0, _lists.length - 1).toInt();
  final Set<String> _added = {};
  int _round = 0;

  Future<void> _add(Map<String, dynamic> m) async {
    final key = '${m['type']}-${m['tmdbId']}';
    if (await addTitle(context, m) && mounted) setState(() => _added.add(key));
  }

  bool _has(Map<String, dynamic> m) => m['inLibrary'] == true || _added.contains('${m['type']}-${m['tmdbId']}');

  void _details(Map<String, dynamic> m) => push(context, TitleScreen(item: m));

  Widget _hero(Map<String, dynamic> m) {
    final image = str(m['backdrop']).isNotEmpty ? str(m['backdrop']) : str(m['poster']);
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        height: 232,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Poster(url: image, title: str(m['title']), radius: 0, showTitle: false),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x330A0B0E), Color(0xE60A0B0E)]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tag('${tr('EM DESTAQUE', 'FEATURED')}${str(m['date']).isNotEmpty ? ' · ${fmtDay(m['date']).toUpperCase()}' : ''}', background: const Color(0xB30A0B0E)),
                  const Spacer(),
                  Text(str(m['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: heading(30)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      FilledButton(
                        onPressed: _has(m) ? null : () => _add(m),
                        child: Text(_has(m) ? tr('Na biblioteca', 'In library') : (Api.canManage ? tr('Adicionar', 'Add') : tr('Pedir', 'Request'))),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(onPressed: () => _details(m), child: Text(tr('Detalhes', 'Details'))),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(Map<String, dynamic> m) {
    final has = _has(m);
    return SizedBox(
      width: 132,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 194,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: GestureDetector(onTap: () => _details(m), child: Poster(url: str(m['poster']), title: str(m['title']), radius: 20)),
                ),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: Container(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: has ? C.green : C.accent, border: Border.all(color: C.bg, width: 4)),
                    child: IconButton(
                      tooltip: has ? tr('${m['title']} já está na biblioteca', '${m['title']} is already in the library') : tr('Adicionar ${m['title']}', 'Add ${m['title']}'),
                      onPressed: has ? null : () => _add(m),
                      icon: Icon(has ? Icons.check_rounded : Icons.add_rounded, color: C.onAccent, size: 22),
                      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(str(m['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          Text(has ? tr('Na tua biblioteca', 'In your library') : fmtDay(m['date']), style: small),
        ],
      ),
    );
  }

  Widget _gallery() {
    return Loader<List<dynamic>>(
      key: ValueKey('discover-$_list-$_round'),
      load: () async => await Api.get('/api/discover?list=${_lists[_list]}') as List<dynamic>,
      builder: (context, items, _) {
        if (items.isEmpty) return EmptyNote(tr('Sem novidades nesta lista.', 'Nothing new in this list.'));
        final list = items.cast<Map<String, dynamic>>();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: _hero(list.first)),
            const SizedBox(height: 16),
            SizedBox(
              height: 246,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(20, 0, 24, 6),
                itemCount: list.length - 1,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, i) => _card(list[i + 1]),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(valueListenable: Live.pulse, builder: (context, dash, _) => _content(context, dash));
  }

  Widget _content(BuildContext context, Map<String, dynamic>? dash) {
    final now = DateTime.now();
    final unread = dash != null && numOf(dash['latestEvent']) > Prefs.lastSeenEvent;
    final dl = dash == null ? null : dash['downloads'] as Map<String, dynamic>?;
    final streams = dash == null ? null : dash['streams'];
    final pending = dash == null ? null : dash['pendingRequests'];
    return RefreshIndicator(
      color: C.accent,
      backgroundColor: C.raised,
      onRefresh: () async => setState(() => _round++),
      child: ListView(
        padding: const EdgeInsets.only(top: 12, bottom: navSpace),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(Lang.english ? '${weekdaysLong[now.weekday - 1]}, ${monthsLong[now.month - 1]} ${now.day}' : '${weekdaysLong[now.weekday - 1]}, ${now.day} de ${monthsLong[now.month - 1]}', style: small),
                      Text(tr('Novidades', 'What\'s new'), style: heading(28)),
                    ],
                  ),
                ),
                if (streams != null || pending != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Panel(
                      radius: 22,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onTap: () => push(context, const ActivityScreen()),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(width: 8, height: 8, decoration: BoxDecoration(color: numOf(streams) > 0 ? C.green : C.muted, shape: BoxShape.circle)),
                          const SizedBox(width: 8),
                          Text(streams != null ? tr('${numOf(streams).toInt()} a ver', '${numOf(streams).toInt()} watching') : tr('${numOf(pending).toInt()} pedidos', numOf(pending).toInt() == 1 ? '1 request' : '${numOf(pending).toInt()} requests'), style: const TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                  ),
                Stack(
                  children: [
                    RoundIcon(Icons.notifications_none_rounded, tooltip: tr('Notificações${unread ? ', há avisos por ler' : ''}', 'Notifications${unread ? ', unread alerts' : ''}'), onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NotificationsScreen()));
                      if (mounted) setState(() {});
                    }),
                    if (unread)
                      Positioned(
                        top: 9,
                        right: 9,
                        child: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle, border: Border.all(color: C.card, width: 2)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PillRow(
            labels: _listLabels,
            selected: _list,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            onSelect: (i) => setState(() {
              _list = i;
              Prefs.discoverList = _lists[i];
            }),
          ),
          const SizedBox(height: 14),
          _gallery(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
            child: OutlinedButton.icon(
              onPressed: () => push(context, const CatalogScreen()),
              icon: const Icon(Icons.travel_explore_rounded, size: 20),
              label: Text(tr('Catálogo completo · Netflix, Disney+ e outras', 'Full catalogue · Netflix, Disney+ and more')),
            ),
          ),
          if (dl != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Panel(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.download_rounded, color: C.accent, size: 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            numOf(dl['count']) == 0 ? tr('Sem downloads em curso', 'No downloads in progress') : tr('${numOf(dl['count']).toInt()} downloads · ${fmtSpeed(numOf(dl['speed']))}', '${numOf(dl['count']).toInt()} ${numOf(dl['count']).toInt() == 1 ? 'download' : 'downloads'} · ${fmtSpeed(numOf(dl['speed']))}'),
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                        if (numOf(dl['left']) > 0) Text(tr('faltam ${fmtBytes(numOf(dl['left']))}', '${fmtBytes(numOf(dl['left']))} left'), style: small),
                      ],
                    ),
                    for (final t in (dl['top'] as List? ?? const [])) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: Text(str(t['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                          const SizedBox(width: 8),
                          Text('${numOf(t['progress']).toInt()}%', style: small),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Bar(numOf(t['progress']) / 100, color: t['status'] == 'downloading' ? C.accent : C.blue),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
