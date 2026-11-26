import 'package:flutter/material.dart';

import '../api.dart';
import '../i18n.dart';
import '../theme.dart';

/// Avisos registados pelo servidor: downloads, falhas e estado dos serviços.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  int _filter = 0;
  int _round = 0;
  final int _seenBefore = Prefs.lastSeenEvent;

  static List<String> get _labels => [tr('Tudo', 'All'), 'Downloads', tr('Erros', 'Errors'), tr('Sistema', 'System')];
  static const _kinds = ['', 'download', 'erro', 'sistema'];

  Color _color(String kind) => kind == 'erro' ? C.red : (kind == 'sistema' ? C.accent : C.green);

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: tr('Notificações', 'Notifications'),
      subtitle: tr('Registadas pelo teu servidor', 'Logged by your server'),
      onRefresh: () async => setState(() => _round++),
      children: [
        PillRow(labels: _labels, selected: _filter, onSelect: (i) => setState(() => _filter = i)),
        const SizedBox(height: 12),
        Loader<List<dynamic>>(
          key: ValueKey('events-$_round'),
          load: () async {
            final list = await Api.get('/api/events') as List<dynamic>;
            // Abrir este ecrã marca tudo como lido.
            if (list.isNotEmpty) Prefs.lastSeenEvent = numOf(list.first['time']).toInt();
            return list;
          },
          builder: (context, data, _) {
            var list = data.cast<Map<String, dynamic>>().toList();
            if (_filter > 0) list = list.where((e) => e['kind'] == _kinds[_filter]).toList();
            if (list.isEmpty) {
              return EmptyNote(tr('Sem notificações. Os avisos aparecem aqui enquanto o servidor estiver ligado.', 'No notifications. Alerts show up here while the server is connected.'));
            }
            return Column(
              children: [
                for (final e in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Panel(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Container(width: 10, height: 10, decoration: BoxDecoration(color: _color(str(e['kind'])), shape: BoxShape.circle)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(str(e['title']), maxLines: 1, overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 14, fontWeight: numOf(e['time']) > _seenBefore ? FontWeight.w700 : FontWeight.w500)),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(fmtAgo(DateTime.fromMillisecondsSinceEpoch(numOf(e['time']).toInt())), style: const TextStyle(fontSize: 11, color: C.muted)),
                                  ],
                                ),
                                if (str(e['text']).isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(str(e['text']), maxLines: 3, overflow: TextOverflow.ellipsis, style: small),
                                ],
                              ],
                            ),
                          ),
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
