import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'api.dart';
import 'i18n.dart';

class C {
  static const bg = Color(0xFF0A0B0E);
  static const card = Color(0xFF15171C);
  static const raised = Color(0xFF20242D);
  static const line = Color(0xFF2D323D);
  static const text = Color(0xFFECEEF2);
  static const muted = Color(0xFF9AA1AD);
  static const accent = Color(0xFFF2A33A);
  static const onAccent = Color(0xFF17130A);
  static const accentSoft = Color(0xFF2B2413);
  static const blue = Color(0xFF8FC3FF);
  static const green = Color(0xFF5FD08A);
  static const red = Color(0xFFFFB4A8);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: C.bg,
    colorScheme: const ColorScheme.dark(
      primary: C.accent,
      onPrimary: C.onAccent,
      secondary: C.blue,
      surface: C.card,
      onSurface: C.text,
      error: C.red,
    ),
  );
  return base.copyWith(
    textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(bodyColor: C.text, displayColor: C.text),
    appBarTheme: const AppBarTheme(backgroundColor: C.bg, foregroundColor: C.text, elevation: 0, scrolledUnderElevation: 0),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: C.raised,
      contentTextStyle: TextStyle(color: C.text),
      behavior: SnackBarBehavior.floating,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.accent,
        foregroundColor: C.onAccent,
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.text,
        backgroundColor: C.card,
        side: const BorderSide(color: C.line),
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.card,
      hintStyle: const TextStyle(color: C.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: const BorderSide(color: C.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: const BorderSide(color: C.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: const BorderSide(color: C.accent)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: C.card, showDragHandle: true),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: C.accent),
  );
}

TextStyle heading(double size) =>
    GoogleFonts.spaceGrotesk(fontSize: size, fontWeight: FontWeight.w700, color: C.text, letterSpacing: -0.5, height: 1.1);

const TextStyle small = TextStyle(fontSize: 12, color: C.muted);

/// Espaço a deixar no fim das listas para não ficarem por baixo da barra flutuante.
const double navSpace = 110;

// ---------- formatação ----------
String str(dynamic v) => v == null ? '' : v.toString();
num numOf(dynamic v) => v is num ? v : (num.tryParse(str(v)) ?? 0);

String fmtBytes(num b) {
  if (b <= 0) return '0 MB';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var i = 0;
  var v = b.toDouble();
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  final text = v >= 100 || i < 2 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  return '${Lang.english ? text : text.replaceAll('.', ',')} ${units[i]}';
}

String fmtSpeed(num b) => '${fmtBytes(b)}/s';

String fmtEta(dynamic seconds) {
  final s = numOf(seconds).toInt();
  if (s <= 0) return '';
  if (s < 60) return '$s s';
  if (s < 3600) return '${s ~/ 60} min';
  if (s < 86400) return '${s ~/ 3600} h ${(s % 3600) ~/ 60} min';
  return '${s ~/ 86400} d';
}

List<String> get _months => Lang.english
    ? ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
    : ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
List<String> get weekdaysShort => Lang.english ? ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'] : ['SEG', 'TER', 'QUA', 'QUI', 'SEX', 'SÁB', 'DOM'];
List<String> get weekdaysLong => Lang.english
    ? ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
    : ['Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado', 'Domingo'];
List<String> get monthsLong => Lang.english
    ? ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
    : ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];

DateTime? parseDate(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

String fmtDay(dynamic v) {
  final d = v is DateTime ? v : parseDate(v);
  if (d == null) return '';
  final sameYear = d.year == DateTime.now().year;
  if (Lang.english) return '${_months[d.month - 1]} ${d.day}${sameYear ? '' : ', ${d.year}'}';
  return '${d.day} ${_months[d.month - 1]}${sameYear ? '' : ' ${d.year}'}';
}

String fmtTime(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String fmtAgo(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return tr('agora', 'now');
  if (diff.inMinutes < 60) return tr('há ${diff.inMinutes} min', '${diff.inMinutes} min ago');
  if (diff.inHours < 24) return tr('há ${diff.inHours} h', '${diff.inHours} h ago');
  if (diff.inDays == 1) return tr('ontem', 'yesterday');
  return fmtDay(d);
}

// ---------- mensagens e ações ----------
void toast(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String errorText(Object e) => e is ApiException ? e.message : tr('Algo correu mal. Tenta outra vez.', 'Something went wrong. Try again.');

/// Corre uma ação no servidor e mostra o resultado numa mensagem curta.
Future<bool> act(BuildContext context, Future<dynamic> Function() action, [String? done]) async {
  try {
    await action();
    if (done != null && context.mounted) toast(context, done);
    return true;
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
    return false;
  }
}

Future<bool> confirm(BuildContext context, String title, String text, String yes) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text(title, style: heading(20)),
      content: Text(text, style: const TextStyle(color: C.muted, height: 1.45)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancelar', 'Cancel'), style: const TextStyle(color: C.text))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
      ],
    ),
  );
  return r == true;
}

// ---------- peças de interface ----------
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color = C.card, this.onTap, this.radius = 20});
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

class Bar extends StatelessWidget {
  const Bar(this.value, {super.key, this.color = C.accent, this.height = 6});
  final num value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: LinearProgressIndicator(value: value.toDouble().clamp(0.0, 1.0).toDouble(), minHeight: height, color: color, backgroundColor: const Color(0xFF262A33)),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? C.text : C.card,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: selected ? C.bg : const Color(0xFFC5CAD3))),
        ),
      ),
    );
  }
}

/// Fila de etiquetas com deslocamento horizontal.
class PillRow extends StatelessWidget {
  const PillRow({super.key, required this.labels, required this.selected, required this.onSelect, this.padding = EdgeInsets.zero});
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: labels.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => Pill(labels[i], selected: i == selected, onTap: () => onSelect(i)),
      ),
    );
  }
}

class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.color = C.text, this.background = C.raised});
  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(10)),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
    );
  }
}

class RoundIcon extends StatelessWidget {
  const RoundIcon(this.icon, {super.key, required this.tooltip, required this.onTap, this.color = C.text, this.background = C.card});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(backgroundColor: background, foregroundColor: color, fixedSize: const Size(44, 44)),
    );
  }
}

const _posterColors = [
  Color(0xFF3B2F4A), Color(0xFF1F3D4A), Color(0xFF4A3320), Color(0xFF263F33),
  Color(0xFF4A2630), Color(0xFF2A3350), Color(0xFF44401F), Color(0xFF353A44),
];

/// Cartaz com imagem; sem imagem mostra um bloco de cor com o título.
class Poster extends StatelessWidget {
  const Poster({super.key, this.url, required this.title, this.radius = 18, this.badge, this.badgeColor = C.text, this.showTitle = true});
  final String? url;
  final String title;
  final double radius;
  final String? badge;
  final Color badgeColor;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final color = _posterColors[title.hashCode.abs() % _posterColors.length];
    final fallback = Container(
      color: color,
      padding: const EdgeInsets.all(9),
      alignment: Alignment.bottomLeft,
      child: showTitle ? Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, style: heading(13)) : null,
    );
    final hasUrl = url != null && url!.isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasUrl)
            // Guardado em disco e descodificado em tamanho reduzido: menos dados, menos memória.
            CachedNetworkImage(imageUrl: url!, fit: BoxFit.cover, memCacheWidth: 500, fadeInDuration: const Duration(milliseconds: 150),
                placeholder: (_, __) => Container(color: color), errorWidget: (_, __, ___) => fallback)
          else
            fallback,
          if (badge != null && badge!.isNotEmpty)
            Positioned(top: 8, right: 8, child: Tag(badge!, color: badgeColor, background: const Color(0xD90A0B0E))),
        ],
      ),
    );
  }
}

class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: C.muted, height: 1.45)),
          if (action != null) ...[
            const SizedBox(height: 14),
            OutlinedButton(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    );
  }
}

/// Carrega dados do servidor, mostra o estado (a carregar, erro, pronto) e permite atualizar.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.every});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  final Duration? every;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  T? _data;
  String? _error;
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
    final every = widget.every;
    if (every != null) {
      _timer = Timer.periodic(every, (_) {
        if (Live.active.value) _reload(silent: true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool _english = Lang.english;

  Future<void> _reload({bool silent = false}) async {
    if (_busy) return;
    _busy = true;
    _english = Lang.english;
    try {
      final d = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (silent && _data != null) return;
      setState(() => _error = errorText(e));
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Mudou o idioma: os títulos do TMDB vêm do servidor, por isso volta a pedi-los.
    if (_english != Lang.english) Future.microtask(() => _reload(silent: true));
    final data = _data;
    if (_error != null && data == null) {
      return EmptyNote(_error!, action: tr('Tentar outra vez', 'Try again'), onAction: () {
        setState(() => _error = null);
        _reload();
      });
    }
    if (data == null) {
      return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    }
    return widget.builder(context, data, _reload);
  }
}

/// Estrutura comum dos ecrãs secundários: botão de voltar, título e conteúdo com deslocamento.
class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.title, this.subtitle, required this.children, this.actions = const [], this.onRefresh});
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final List<Widget> actions;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Row(
          children: [
            RoundIcon(Icons.arrow_back_ios_new_rounded, tooltip: tr('Voltar', 'Back'), onTap: () => Navigator.maybePop(context)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (subtitle != null) Text(subtitle!, style: small, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(title, style: heading(26), maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            ...actions,
          ],
        ),
        const SizedBox(height: 14),
        ...children,
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, color: C.accent, backgroundColor: C.raised, child: list),
      ),
    );
  }
}

/// Título de secção dentro de uma lista.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.muted))),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

void push(BuildContext context, Widget page) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
}
