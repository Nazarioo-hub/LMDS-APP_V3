import 'package:flutter/material.dart';

import '../api.dart';
import '../i18n.dart';
import '../theme.dart';
import 'activity.dart';
import 'automation.dart';
import 'calendar.dart';
import 'settings.dart';

/// Estado de todos os serviços ligados ao servidor.
class ServicesScreen extends StatefulWidget {
  const ServicesScreen({super.key});

  @override
  State<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends State<ServicesScreen> {
  int _round = 0;

  void _open(Map<String, dynamic> s) {
    if (s['enabled'] != true) {
      toast(context, tr('${s['name']} ainda não está configurado no painel do servidor.', '${s['name']} is not configured in the server panel yet.'));
      return;
    }
    switch (str(s['kind'])) {
      case 'subs':
        push(context, const BazarrScreen());
      case 'server':
        push(context, const UnraidScreen());
      case 'activity':
      case 'requests':
      case 'media':
        push(context, const ActivityScreen());
      case 'arr':
        push(context, const CalendarScreen());
      default:
        toast(context, s['ok'] == true ? tr('${s['name']} está a responder.', '${s['name']} is responding.') : str(s['error']));
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: C.accent,
      backgroundColor: C.raised,
      onRefresh: () async => setState(() => _round++),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, navSpace),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Text('${tr('Servidor', 'Server')} ${Uri.tryParse(Api.base)?.host ?? ''}', style: small, maxLines: 1, overflow: TextOverflow.ellipsis), Text(tr('Serviços', 'Services'), style: heading(28))],
                ),
              ),
              RoundIcon(Icons.tune_rounded, tooltip: tr('Definições', 'Settings'), onTap: () => push(context, const SettingsScreen())),
            ],
          ),
          const SizedBox(height: 12),
          Panel(
            color: C.accentSoft,
            child: Row(
              children: [
                const Icon(Icons.lock_outline_rounded, color: C.accent, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(tr('Endereços e chaves API vivem no servidor. Aqui vês o estado de cada serviço.', 'Addresses and API keys live on the server. Here you see the status of each service.'),
                      style: const TextStyle(fontSize: 12, height: 1.45, color: Color(0xFFF4E3C3))),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Loader<List<dynamic>>(
            key: ValueKey('services-$_round'),
            load: () async => await Api.get('/api/services${_round > 0 ? '?fresh=1' : ''}') as List<dynamic>,
            builder: (context, data, _) {
              final list = data.cast<Map<String, dynamic>>();
              final on = list.where((s) => s['enabled'] == true).length;
              final bad = list.where((s) => s['enabled'] == true && s['ok'] != true).length;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(tr('$on ligados · $bad sem resposta · ${list.length - on} por configurar', '$on connected · $bad not responding · ${list.length - on} to set up'), style: small),
                  ),
                  GridView.count(
                    crossAxisCount: MediaQuery.of(context).size.width > 600 ? 4 : 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 3.1,
                    children: [
                      for (final s in list)
                        Panel(
                          radius: 16,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          onTap: () => _open(s),
                          child: Row(
                            children: [
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: s['enabled'] != true ? const Color(0xFF4A5060) : (s['ok'] == true ? C.green : C.red),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(str(s['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                    Text(s['enabled'] != true ? tr('Por configurar', 'Not set up') : (s['ok'] == true ? tr('Ligado', 'Connected') : tr('Sem resposta', 'Not responding')),
                                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: C.muted)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => push(context, const AutomationScreen()),
            icon: const Icon(Icons.auto_mode_rounded, size: 20),
            label: Text(tr('Automação e espaço em disco', 'Automation and disk space')),
          ),
          const SizedBox(height: 12),
          Panel(
            radius: 24,
            padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
            child: Row(
              children: [
                Expanded(child: Text(tr('Sessão: ${Api.user} · este telemóvel', 'Session: ${Api.user} · this phone'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                TextButton(
                  onPressed: () async {
                    if (await confirm(context, tr('Terminar sessão?', 'Sign out?'), tr('Para voltar a usar a app tens de a ligar outra vez ao servidor.', 'To use the app again you have to reconnect it to the server.'), tr('Terminar', 'Sign out'))) {
                      await Api.logout();
                    }
                  },
                  child: Text(tr('Terminar', 'Sign out'), style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Legendas em falta (Bazarr).
class BazarrScreen extends StatefulWidget {
  const BazarrScreen({super.key});

  @override
  State<BazarrScreen> createState() => _BazarrScreenState();
}

class _BazarrScreenState extends State<BazarrScreen> {
  int _tab = 0;

  String _langs(Map<String, dynamic> m) =>
      ((m['missing_subtitles'] as List?) ?? const []).map((l) => l is Map ? str(l['code2']).toUpperCase() : str(l)).join(' · ');

  @override
  Widget build(BuildContext context) {
    final movies = _tab == 0;
    return SubPage(
      title: tr('Legendas', 'Subtitles'),
      subtitle: tr('Bazarr · em falta', 'Bazarr · missing'),
      children: [
        PillRow(labels: [tr('Filmes', 'Movies'), tr('Episódios', 'Episodes')], selected: _tab, onSelect: (i) => setState(() => _tab = i)),
        const SizedBox(height: 12),
        Loader<Map<String, dynamic>>(
          key: ValueKey('bazarr-$_tab'),
          load: () async => await Api.get(Api.px('bazarr', '/api/${movies ? 'movies' : 'episodes'}/wanted?start=0&length=50')) as Map<String, dynamic>,
          builder: (context, data, reload) {
            final list = ((data['data'] as List?) ?? const []).cast<Map<String, dynamic>>();
            if (list.isEmpty) return EmptyNote(tr('Não há legendas em falta.', 'No missing subtitles.'));
            return Column(
              children: [
                for (final m in list)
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
                                Text(movies ? str(m['title']) : '${str(m['seriesTitle'])} · ${str(m['episode_number'])}',
                                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                                Text('${tr('Falta', 'Missing')}: ${_langs(m)}', style: small),
                              ],
                            ),
                          ),
                          RoundIcon(Icons.search_rounded, tooltip: tr('Procurar legendas agora', 'Search for subtitles now'), background: C.raised, color: C.accent, onTap: () async {
                            final path = movies
                                ? '/api/movies?radarrid=${m['radarrId']}&action=search-missing'
                                : '/api/series?seriesid=${m['sonarrSeriesId']}&action=search-missing';
                            await act(context, () => Api.patch(Api.px('bazarr', path)), tr('Pesquisa de legendas iniciada', 'Subtitle search started'));
                          }),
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

/// Estado do servidor Unraid: carga, discos e contentores Docker.
class UnraidScreen extends StatelessWidget {
  const UnraidScreen({super.key});

  Widget _tile(String label, dynamic value, String unit, Color color) {
    final has = value != null;
    return Expanded(
      child: Panel(
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: C.muted)),
            Text(has ? '${numOf(value).round()}$unit' : '—', style: heading(20)),
            const SizedBox(height: 6),
            Bar(has ? numOf(value) / 100 : 0, color: color, height: 4),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: tr('Servidor', 'Server'),
      subtitle: 'Unraid',
      children: [
        Loader<Map<String, dynamic>>(
          every: const Duration(seconds: 8),
          load: () async => await Api.get('/api/unraid') as Map<String, dynamic>,
          builder: (context, d, reload) => _body(context, d, reload),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, Map<String, dynamic> d, Future<void> Function() reload) {
        final disks = ((d['disks'] as List?) ?? const []).cast<Map<String, dynamic>>();
        final containers = ((d['containers'] as List?) ?? const []).cast<Map<String, dynamic>>();
        final cap = d['capacity'] as Map<String, dynamic>?;
        final running = containers.where((c) => c['running'] == true).length;
        final temps = disks.map((x) => numOf(x['temp'])).where((t) => t > 0).toList();
        final hottest = temps.isEmpty ? null : temps.reduce((a, b) => a > b ? a : b);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('${str(d['hostname']).isEmpty ? tr('Servidor', 'Server') : str(d['hostname'])} · array ${str(d['arrayState']).toLowerCase()}', style: small),
            ),
            Row(
              children: [
                _tile('CPU', d['cpu'], '%', C.accent),
                const SizedBox(width: 8),
                _tile(tr('Memória', 'Memory'), d['memory'], '%', C.blue),
                const SizedBox(width: 8),
                _tile(tr('Disco mais quente', 'Hottest disk'), hottest, ' °C', C.green),
              ],
            ),
            const SizedBox(height: 10),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(tr('Discos', 'Disks'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                      if (cap != null) Text('${fmtBytes(numOf(cap['usedKb']) * 1024)} ${tr('de', 'of')} ${fmtBytes(numOf(cap['totalKb']) * 1024)}', style: small),
                    ],
                  ),
                  if (disks.isEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('Sem dados dos discos.', 'No disk data.'), style: small)),
                  for (final x in disks) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: Text('${str(x['name'])} · ${str(x['kind'])}', style: const TextStyle(fontSize: 12))),
                        Text([
                          if (x['usedKb'] != null) '${fmtBytes(numOf(x['usedKb']) * 1024)} ${tr('de', 'of')} ${fmtBytes(numOf(x['sizeKb']) * 1024)}' else fmtBytes(numOf(x['sizeKb']) * 1024),
                          if (numOf(x['temp']) > 0) '${numOf(x['temp']).toInt()} °C',
                        ].join(' · '), style: small),
                      ],
                    ),
                    if (x['usedKb'] != null && numOf(x['sizeKb']) > 0) ...[
                      const SizedBox(height: 5),
                      Bar(numOf(x['usedKb']) / numOf(x['sizeKb']), height: 5, color: numOf(x['usedKb']) / numOf(x['sizeKb']) > 0.9 ? C.red : C.accent),
                    ],
                  ],
                ],
              ),
            ),
            SectionLabel(tr('Docker · $running de ${containers.length} a correr', 'Docker · $running of ${containers.length} running')),
            for (final c in containers)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  radius: 18,
                  padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
                  child: Row(
                    children: [
                      Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: c['running'] == true ? C.green : const Color(0xFF4A5060))),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(str(c['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                            Text(c['running'] == true ? str(c['status']) : tr('Parado', 'Stopped'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: C.muted)),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final stop = c['running'] == true;
                          if (stop && !await confirm(context, tr('Parar ${c['name']}?', 'Stop ${c['name']}?'), tr('O contentor deixa de responder até o voltares a iniciar.', 'The container stops responding until you start it again.'), tr('Parar', 'Stop'))) return;
                          if (!context.mounted) return;
                          if (await act(context, () => Api.post('/api/unraid/action', {'action': stop ? 'stop' : 'start', 'id': c['id']}), stop ? tr('Parado', 'Stopped') : tr('Iniciado', 'Started'))) reload();
                        },
                        child: Text(c['running'] == true ? tr('Parar', 'Stop') : tr('Iniciar', 'Start'), style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
  }
}
