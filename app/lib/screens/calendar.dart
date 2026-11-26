import 'package:flutter/material.dart';

import '../api.dart';
import '../i18n.dart';
import '../theme.dart';

/// Lançamentos da semana em todas as bibliotecas (filmes, séries, música e livros).
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime _weekStart;
  late DateTime _day;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _day = DateTime(now.year, now.month, now.day);
    _weekStart = _day.subtract(Duration(days: _day.weekday - 1));
  }

  void _moveWeek(int weeks) {
    setState(() {
      _weekStart = DateTime(_weekStart.year, _weekStart.month, _weekStart.day + 7 * weeks);
      _day = _weekStart;
    });
  }

  bool _same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  static const _typeColor = {'radarr': C.accent, 'sonarr': C.blue, 'lidarr': C.green, 'readarr': C.red};

  @override
  Widget build(BuildContext context) {
    final end = DateTime(_weekStart.year, _weekStart.month, _weekStart.day + 7);
    final days = [for (var i = 0; i < 7; i++) DateTime(_weekStart.year, _weekStart.month, _weekStart.day + i)];
    return SubPage(
      title: tr('Calendário', 'Calendar'),
      subtitle: Lang.english ? '${monthsLong[_weekStart.month - 1]} ${_weekStart.year}' : '${monthsLong[_weekStart.month - 1]} de ${_weekStart.year}',
      actions: [
        RoundIcon(Icons.chevron_left_rounded, tooltip: tr('Semana anterior', 'Previous week'), onTap: () => _moveWeek(-1)),
        const SizedBox(width: 6),
        RoundIcon(Icons.chevron_right_rounded, tooltip: tr('Semana seguinte', 'Next week'), onTap: () => _moveWeek(1)),
      ],
      children: [
        Loader<List<dynamic>>(
          key: ValueKey('cal-${_weekStart.toIso8601String()}'),
          load: () async => await Api.get(
              '/api/calendar?start=${Uri.encodeQueryComponent(_weekStart.toUtc().toIso8601String())}&end=${Uri.encodeQueryComponent(end.toUtc().toIso8601String())}') as List<dynamic>,
          builder: (context, data, _) {
            final all = data.cast<Map<String, dynamic>>();
            bool onDay(Map<String, dynamic> e, DateTime d) {
              final when = parseDate(e['date']);
              return when != null && _same(when, d);
            }

            final today = all.where((e) => onDay(e, _day)).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
                          child: Material(
                            color: _same(days[i], _day) ? C.accent : C.card,
                            borderRadius: BorderRadius.circular(18),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => setState(() => _day = days[i]),
                              child: SizedBox(
                                height: 68,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(weekdaysShort[i], style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: _same(days[i], _day) ? C.onAccent : C.muted)),
                                    Text('${days[i].day}', style: heading(18).copyWith(color: _same(days[i], _day) ? C.onAccent : C.text)),
                                    Container(
                                      width: 5,
                                      height: 5,
                                      margin: const EdgeInsets.only(top: 2),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: all.any((e) => onDay(e, days[i])) ? (_same(days[i], _day) ? C.onAccent : C.accent) : Colors.transparent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                SectionLabel(Lang.english
                    ? '${today.isEmpty ? 'No releases' : (today.length == 1 ? '1 release' : '${today.length} releases')} · ${weekdaysLong[_day.weekday - 1]}, ${monthsLong[_day.month - 1]} ${_day.day}'
                    : '${today.isEmpty ? 'Sem lançamentos' : '${today.length} lançamentos'} · ${weekdaysLong[_day.weekday - 1].toLowerCase()}, ${_day.day} de ${monthsLong[_day.month - 1]}'),
                for (final e in today)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Panel(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          SizedBox(width: 50, height: 72, child: Poster(url: str(e['poster']), title: str(e['title']), radius: 12, showTitle: false)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(str(e['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                                const SizedBox(height: 3),
                                Text('${str(e['subtitle'])}${e['service'] == 'sonarr' && parseDate(e['date']) != null ? ' · ${fmtTime(parseDate(e['date'])!)}' : ''}',
                                    maxLines: 2, overflow: TextOverflow.ellipsis, style: small),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Tag(
                            e['hasFile'] == true ? tr('Na biblioteca', 'In library') : (e['monitored'] == true ? tr('Monitorizado', 'Monitored') : tr('Por monitorizar', 'Unmonitored')),
                            color: e['hasFile'] == true ? C.green : (e['monitored'] == true ? (_typeColor[str(e['service'])] ?? C.accent) : C.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (all.isNotEmpty) ...[
                  SectionLabel(tr('Toda a semana', 'All week')),
                  for (final e in all)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          SizedBox(width: 62, child: Text(fmtDay(e['date']), style: small)),
                          Expanded(child: Text('${str(e['title'])} · ${str(e['subtitle'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                        ],
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}
