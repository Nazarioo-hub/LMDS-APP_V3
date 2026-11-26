import 'package:flutter/material.dart';

import '../api.dart';
import '../i18n.dart';
import '../theme.dart';

/// Regras que o servidor aplica sozinho e o espaço em disco, com previsão de quando enche.
class AutomationScreen extends StatefulWidget {
  const AutomationScreen({super.key});

  @override
  State<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends State<AutomationScreen> {
  Map<String, dynamic>? _auto;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final a = await Api.get('/api/automation') as Map<String, dynamic>;
      if (mounted) setState(() => _auto = a);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _set(Map<String, dynamic> change) async {
    try {
      final a = await Api.put('/api/automation', change) as Map<String, dynamic>;
      if (mounted) setState(() => _auto = a);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<int?> _pickNumber(String title, List<int> values, String Function(int) label, int current) {
    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Align(alignment: Alignment.centerLeft, child: Text(title, style: heading(20)))),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final v in values)
                      ListTile(title: Text(label(v)), trailing: v == current ? const Icon(Icons.check_rounded, color: C.accent) : null, onTap: () => Navigator.pop(c, v)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rule(String title, String text, bool value, ValueChanged<bool>? onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeThumbColor: C.accent,
          title: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          subtitle: Text(text, style: small),
          value: value,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _disks() {
    return Loader<List<dynamic>>(
      load: () async => await Api.get('/api/stats/disk') as List<dynamic>,
      builder: (context, data, _) {
        final list = data.cast<Map<String, dynamic>>();
        if (list.isEmpty) return EmptyNote(tr('Sem dados de disco. É preciso o Radarr ou o Sonarr configurados.', 'No disk data. Radarr or Sonarr must be configured.'));
        return Column(
          children: [
            for (final d in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(str(d['path']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                          Text('${fmtBytes(numOf(d['total']) - numOf(d['free']))} ${tr('de', 'of')} ${fmtBytes(numOf(d['total']))}', style: small),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Bar(numOf(d['total']) > 0 ? 1 - numOf(d['free']) / numOf(d['total']) : 0,
                          color: numOf(d['total']) > 0 && numOf(d['free']) / numOf(d['total']) < 0.1 ? C.red : C.accent),
                      const SizedBox(height: 8),
                      Text(
                        d['daysLeft'] == null
                            ? tr('Livres ${fmtBytes(numOf(d['free']))}. A previsão aparece ao fim de dois dias de registos.', '${fmtBytes(numOf(d['free']))} free. The forecast appears after two days of records.')
                            : tr('Livres ${fmtBytes(numOf(d['free']))}. A este ritmo enche em cerca de ${numOf(d['daysLeft']).toInt()} dias.', '${fmtBytes(numOf(d['free']))} free. At this rate it fills up in about ${numOf(d['daysLeft']).toInt()} ${numOf(d['daysLeft']).toInt() == 1 ? 'day' : 'days'}.'),
                        style: small,
                      ),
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
    final a = _auto;
    final schedule = a == null ? const <String, dynamic>{} : (a['schedule'] as Map<String, dynamic>? ?? const <String, dynamic>{});
    final canEdit = Api.admin;
    final hours = [for (var h = 0; h < 24; h++) h];
    return SubPage(
      title: tr('Automação', 'Automation'),
      subtitle: tr('O servidor trata disto sozinho', 'The server handles this on its own'),
      children: [
        if (a == null && _error == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
        if (_error != null) EmptyNote(_error!),
        if (a != null) ...[
          if (!canEdit) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(tr('Só um administrador pode alterar estas regras.', 'Only an administrator can change these rules.'), style: small)),
          _rule(tr('Pausar downloads enquanto alguém vê', 'Pause downloads while someone is watching'), tr('Evita que a reprodução engasgue; retoma quando acabar.', 'Keeps playback from stuttering; resumes when it ends.'), a['pauseOnStream'] == true,
              canEdit ? (v) => _set({'pauseOnStream': v}) : null),
          _rule(tr('Voltar a procurar o que falhou', 'Search again for failed items'), tr('Bloqueia o resultado mau e procura outro, até duas vezes.', 'Blocks the bad result and looks for another, up to twice.'), a['retryFailed'] == true,
              canEdit ? (v) => _set({'retryFailed': v}) : null),
          _rule(tr('Limitar a velocidade por horário', 'Limit speed on a schedule'), tr('Das ${schedule['from']}h às ${schedule['to']}h, no máximo ${schedule['limitMb']} MB/s.', 'From ${schedule['from']}:00 to ${schedule['to']}:00, at most ${schedule['limitMb']} MB/s.'), schedule['on'] == true,
              canEdit ? (v) => _set({'schedule': {...schedule, 'on': v}}) : null),
          if (canEdit)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final v = await _pickNumber(tr('Começa às', 'Starts at'), hours, (h) => tr('${h}h', '$h:00'), numOf(schedule['from']).toInt());
                      if (v != null) _set({'schedule': {...schedule, 'from': v}});
                    },
                    child: Text(tr('Das ${schedule['from']}h', 'From ${schedule['from']}:00')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final v = await _pickNumber(tr('Acaba às', 'Ends at'), hours, (h) => tr('${h}h', '$h:00'), numOf(schedule['to']).toInt());
                      if (v != null) _set({'schedule': {...schedule, 'to': v}});
                    },
                    child: Text(tr('Às ${schedule['to']}h', 'To ${schedule['to']}:00')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final v = await _pickNumber(tr('Limite', 'Limit'), const [1, 2, 5, 10, 20, 50], (m) => '$m MB/s', numOf(schedule['limitMb']).toInt());
                      if (v != null) _set({'schedule': {...schedule, 'limitMb': v}});
                    },
                    child: Text('${schedule['limitMb']} MB/s'),
                  ),
                ),
              ],
            ),
        ],
        SectionLabel(tr('Espaço em disco', 'Disk space')),
        _disks(),
      ],
    );
  }
}
