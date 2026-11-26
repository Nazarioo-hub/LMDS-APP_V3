import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:local_auth/local_auth.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'config.dart';
import 'i18n.dart';
import 'screens/dashboard.dart';
import 'screens/downloads.dart';
import 'screens/library.dart';
import 'screens/pair.dart';
import 'screens/search.dart';
import 'screens/services.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Prefs.load();
  Lang.apply();
  await Api.load();
  runApp(const LmdsApp());
}

class LmdsApp extends StatelessWidget {
  const LmdsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: ValueListenableBuilder<bool>(
        valueListenable: Api.signedIn,
        builder: (_, signedIn, __) => signedIn ? const Shell() : const PairScreen(),
      ),
    );
  }
}

/// Ecrã principal: cinco separadores e a barra flutuante.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  late int _tab = Prefs.startTab.clamp(0, 4).toInt();
  late final Set<int> _opened = {_tab};
  Timer? _pulseTimer;
  StreamSubscription<String>? _events;
  bool _connecting = false;
  bool _locked = Prefs.biometric;
  DateTime? _leftAt;

  static const _icons = [Icons.dashboard_rounded, Icons.video_library_rounded, Icons.download_rounded, Icons.search_rounded, Icons.dns_rounded];
  static List<String> get _labels => [tr('Painel', 'Dashboard'), tr('Biblioteca', 'Library'), 'Downloads', tr('Pesquisa', 'Search'), tr('Serviços', 'Services')];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Live.active.value = true;
    Live.tab.value = _tab;
    _loadPulse();
    _pulseTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (Live.active.value) _loadPulse();
    });
    _connectEvents();
    if (_locked) _unlock();
    WidgetsBinding.instance.addPostFrameCallback((_) => checkForUpdate(context));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulseTimer?.cancel();
    _events?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Live.active.value = true;
      _loadPulse();
      _connectEvents();
      final left = _leftAt;
      if (Prefs.biometric && left != null && DateTime.now().difference(left) > const Duration(minutes: 1)) {
        setState(() => _locked = true);
        _unlock();
      }
      _leftAt = null;
    } else if (state == AppLifecycleState.paused) {
      // Em segundo plano: sem consultas nem ligações abertas, para poupar bateria e dados.
      Live.active.value = false;
      _leftAt = DateTime.now();
      _events?.cancel();
      _events = null;
    }
  }

  Future<void> _unlock() async {
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: tr('Desbloquear o LMDS', 'Unlock LMDS'),
        options: const AuthenticationOptions(stickyAuth: true),
      );
      if (ok && mounted) setState(() => _locked = false);
    } catch (_) {
      // Telemóvel sem bloqueio de ecrã configurado: não deixa o dono trancado fora da app.
      if (mounted) setState(() => _locked = false);
    }
  }

  Future<void> _loadPulse() async {
    try {
      Live.pulse.value = await Api.get('/api/dashboard') as Map<String, dynamic>;
    } catch (_) {
      // Fica com o último resumo; os ecrãs mostram os seus próprios erros.
    }
  }

  /// Liga-se aos avisos em tempo real do servidor e volta a tentar se a ligação cair.
  Future<void> _connectEvents() async {
    if (_events != null || _connecting || !Live.active.value) return;
    _connecting = true;
    try {
      final lines = await Api.eventStream();
      _events = lines.listen(
        (line) {
          if (!line.startsWith('data: ')) return;
          try {
            final e = jsonDecode(line.substring(6)) as Map<String, dynamic>;
            Live.lastEvent.value = e;
            _loadPulse();
            if (mounted) toast(context, '${e['title']}${str(e['text']).isEmpty ? '' : ' · ${e['text']}'}');
          } catch (_) {}
        },
        onDone: _retryEvents,
        onError: (Object _) => _retryEvents(),
        cancelOnError: true,
      );
    } catch (_) {
      _retryEvents();
    } finally {
      _connecting = false;
    }
  }

  void _retryEvents() {
    _events = null;
    Future<void>.delayed(const Duration(seconds: 10), () {
      if (mounted) _connectEvents();
    });
  }

  Widget _page(int i) {
    // Cada separador só é construído quando é aberto pela primeira vez.
    if (!_opened.contains(i)) return const SizedBox.shrink();
    switch (i) {
      case 0:
        return const DashboardScreen();
      case 1:
        return const LibraryScreen();
      case 2:
        return const DownloadsScreen();
      case 3:
        return const SearchScreen();
      default:
        return const ServicesScreen();
    }
  }

  Future<void> _askExit() async {
    final leave = await confirm(context, tr('Sair do LMDS?', 'Exit LMDS?'),
        tr('Os downloads em curso continuam no servidor. A tua sessão fica guardada para a próxima vez.', 'Ongoing downloads keep running on the server. Your session stays saved for next time.'),
        tr('Sair', 'Exit'));
    if (leave) SystemNavigator.pop();
  }

  void _select(int i) {
    setState(() {
      _tab = i;
      _opened.add(i);
    });
    Live.tab.value = i;
  }

  @override
  Widget build(BuildContext context) {
    if (_locked) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline_rounded, size: 48, color: C.accent),
              const SizedBox(height: 14),
              Text(tr('LMDS bloqueado', 'LMDS locked'), style: heading(22)),
              const SizedBox(height: 18),
              FilledButton(onPressed: _unlock, child: Text(tr('Desbloquear', 'Unlock'))),
            ],
          ),
        ),
      );
    }
    final bottom = MediaQuery.of(context).padding.bottom;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_tab != 0) {
          _select(0);
        } else {
          _askExit();
        }
      },
      child: Scaffold(
        body: Stack(
          children: [
            SafeArea(bottom: false, child: IndexedStack(index: _tab, children: [for (var i = 0; i < 5; i++) _page(i)])),
            Positioned(
              left: 20,
              right: 20,
              bottom: bottom + 14,
              child: Container(
                height: 60,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF1B1E25),
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 18, offset: Offset(0, 6))],
                ),
                child: ValueListenableBuilder<Map<String, dynamic>?>(
                  valueListenable: Live.pulse,
                  builder: (context, pulse, _) {
                    // "Pulso" do servidor: âmbar com downloads em curso, vermelho com um serviço em baixo.
                    final downloading = pulse != null && numOf((pulse['downloads'] as Map?)?['count']) > 0;
                    final down = pulse != null && numOf(pulse['servicesDown']) > 0;
                    return Row(
                      children: [
                        for (var i = 0; i < 5; i++)
                          Expanded(
                            child: Semantics(
                              selected: i == _tab,
                              button: true,
                              label: '${_labels[i]}${i == 2 && downloading ? tr(', downloads em curso', ', downloads in progress') : ''}${i == 4 && down ? tr(', há serviços sem resposta', ', some services are not responding') : ''}',
                              child: InkWell(
                                borderRadius: BorderRadius.circular(22),
                                onTap: () => _select(i),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  height: 44,
                                  decoration: BoxDecoration(color: i == _tab ? C.accent : Colors.transparent, borderRadius: BorderRadius.circular(22)),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      Icon(_icons[i], size: 22, color: i == _tab ? C.onAccent : C.muted),
                                      if ((i == 2 && downloading && i != _tab) || (i == 4 && down))
                                        Positioned(
                                          top: 9,
                                          right: 16,
                                          child: Container(
                                            width: 9,
                                            height: 9,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: i == 4 ? const Color(0xFFFF6B5A) : C.accent,
                                              border: Border.all(color: const Color(0xFF1B1E25), width: 1.5),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

int _versionNumber(String v) {
  final parts = v.replaceAll(RegExp(r'[^0-9.]'), '').split('.').map((p) => int.tryParse(p) ?? 0).toList();
  while (parts.length < 3) {
    parts.add(0);
  }
  return parts[0] * 1000000 + parts[1] * 1000 + parts[2];
}

/// Procura uma versão nova nas releases do GitHub (só Android, fora das lojas).
/// Devolve false se não houver nada novo.
Future<bool> checkForUpdate(BuildContext context, {bool manual = false}) async {
  if (!Platform.isAndroid || storeBuild || githubRepo.startsWith('UTILIZADOR')) return false;
  try {
    final info = await PackageInfo.fromPlatform();
    final res = await http
        .get(Uri.parse('https://api.github.com/repos/$githubRepo/releases/latest'), headers: {'Accept': 'application/vnd.github+json'})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) return false;
    final rel = jsonDecode(res.body) as Map<String, dynamic>;
    final tag = str(rel['tag_name']);
    if (_versionNumber(tag) <= _versionNumber(info.version)) return false;
    if (!manual && Prefs.skippedVersion == tag) return false;
    String? apk;
    for (final a in (rel['assets'] as List? ?? const [])) {
      if (str(a['name']).toLowerCase().endsWith('.apk')) apk = str(a['browser_download_url']);
    }
    final link = apk ?? str(rel['html_url']);
    if (!context.mounted) return true;
    await showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: Text(tr('Nova versão ${tag.replaceFirst('v', '')}', 'New version ${tag.replaceFirst('v', '')}'), style: heading(22))),
                  Text(tr('tens a ${info.version}', 'you have ${info.version}'), style: small),
                ],
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: SingleChildScrollView(
                  child: Text(str(rel['body']).trim().isEmpty ? tr('Sem notas para esta versão.', 'No notes for this version.') : str(rel['body']).trim(),
                      style: const TextStyle(color: Color(0xFFB4BAC5), height: 1.5)),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Prefs.skippedVersion = tag;
                        Navigator.pop(c);
                      },
                      child: Text(tr('Mais tarde', 'Later')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.pop(c);
                        launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
                      },
                      child: Text(tr('Atualizar agora', 'Update now')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}
