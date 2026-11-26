import 'package:flutter/material.dart';

import '../api.dart';
import '../i18n.dart';
import '../theme.dart';

/// Quem está a ver o quê (Tautulli) e pedidos por aprovar (Overseerr).
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  int _round = 0;

  Widget _stat(String label, String value, String unit) {
    return Expanded(
      child: Panel(
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: C.muted)),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(value, style: heading(18)),
                const SizedBox(width: 4),
                Flexible(child: Text(unit, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: C.muted))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _streams() {
    return Loader<Map<String, dynamic>>(
      key: ValueKey('act-$_round'),
      every: const Duration(seconds: 10),
      load: () async => await Api.get('/api/activity') as Map<String, dynamic>,
      builder: (context, d, _) {
        final sessions = ((d['sessions'] as List?) ?? const []).cast<Map<String, dynamic>>();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _stat(tr('Hoje', 'Today'), d['playsToday'] == null ? '—' : '${numOf(d['playsToday']).toInt()}', tr('reprod.', 'plays')),
                const SizedBox(width: 8),
                _stat(tr('Largura de banda', 'Bandwidth'), (numOf(d['bandwidth']) / 1000).toStringAsFixed(1).replaceAll('.', ','), 'Mbps'),
                const SizedBox(width: 8),
                _stat(tr('Sessões', 'Sessions'), '${sessions.length}', tr('ativas', 'active')),
              ],
            ),
            SectionLabel(tr('Em reprodução', 'Now playing')),
            if (sessions.isEmpty) EmptyNote(d['hasSource'] == false ? tr('Liga o Tautulli, Jellyfin, Emby ou Plex no painel do servidor para ver quem está a assistir.', 'Connect Tautulli, Jellyfin, Emby or Plex in the server dashboard to see who is watching.') : tr('Ninguém está a ver nada neste momento.', 'Nobody is watching anything right now.')),
            for (final s in sessions)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(str(s['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                          const SizedBox(width: 8),
                          Text(str(s['decision']), style: small),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text([str(s['user']), str(s['player']), str(s['quality']), str(s['server']), if (numOf(s['bandwidth']) > 0) '${(numOf(s['bandwidth']) / 1000).toStringAsFixed(1).replaceAll('.', ',')} Mbps']
                          .where((x) => x.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                      const SizedBox(height: 9),
                      Bar(numOf(s['progress']) / 100, height: 5, color: s['state'] == 'paused' ? C.muted : C.accent),
                    ],
                  ),
                ),
              ),
            if (((d['recent'] as List?) ?? const []).isNotEmpty) ...[
              SectionLabel(tr('Adicionados recentemente', 'Recently added')),
              for (final r in ((d['recent'] as List?) ?? const []).take(8))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Expanded(child: Text(str(r['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                      const SizedBox(width: 8),
                      Text([str(r['subtitle']), str(r['year']), str(r['server'])].where((x) => x.isNotEmpty).join(' · '), style: small),
                    ],
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _requests() {
    return Loader<List<dynamic>>(
      key: ValueKey('req-$_round'),
      load: () async => await Api.get('/api/requests') as List<dynamic>,
      builder: (context, data, reload) {
        final list = data.cast<Map<String, dynamic>>();
        if (list.isEmpty) return EmptyNote(tr('Sem pedidos por aprovar.', 'No requests to approve.'));
        return Column(
          children: [
            for (final r in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      SizedBox(width: 42, height: 60, child: Poster(url: str(r['poster']), title: str(r['title']), radius: 10, showTitle: false)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${str(r['title'])}${str(r['year']).isEmpty ? '' : ' (${r['year']})'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                            const SizedBox(height: 3),
                            Text('${r['type'] == 'tv' ? tr('Série', 'Series') : tr('Filme', 'Movie')} · ${str(r['user'])} · ${fmtDay(r['created'])} · ${str(r['source'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                          ],
                        ),
                      ),
                      RoundIcon(Icons.close_rounded, tooltip: tr('Recusar pedido', 'Decline request'), background: C.raised, onTap: () async {
                        if (await act(context, () => Api.post('/api/requests/${r['id']}/decline'), tr('Pedido recusado', 'Request declined'))) reload();
                      }),
                      const SizedBox(width: 6),
                      RoundIcon(Icons.check_rounded, tooltip: tr('Aprovar pedido', 'Approve request'), background: C.accent, color: C.onAccent, onTap: () async {
                        if (await act(context, () => Api.post('/api/requests/${r['id']}/approve'), tr('Pedido aprovado', 'Request approved'))) reload();
                      }),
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
    return SubPage(
      title: tr('Atividade', 'Activity'),
      onRefresh: () async => setState(() => _round++),
      children: [
        _streams(),
        SectionLabel(tr('Pedidos por aprovar', 'Requests to approve')),
        _requests(),
      ],
    );
  }
}
