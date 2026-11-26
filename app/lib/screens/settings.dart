import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../api.dart';
import '../config.dart';
import '../i18n.dart';
import '../main.dart';
import '../theme.dart';

/// Preferências guardadas neste telemóvel. O que diz respeito aos serviços muda-se no painel do servidor.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _version = '';

  static List<String> get _tabs => [tr('Painel', 'Dashboard'), tr('Biblioteca', 'Library'), 'Downloads', tr('Pesquisa', 'Search'), tr('Serviços', 'Services')];
  static Map<String, String> get _lists =>
      {'upcoming': tr('Em breve', 'Coming soon'), 'now': tr('Já disponíveis', 'Available now'), 'trending': tr('Tendências', 'Trending'), 'tv': tr('Séries', 'TV shows')};

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((i) {
      if (mounted) setState(() => _version = i.version);
    });
  }

  Future<void> _pick(String title, List<String> options, int current, ValueChanged<int> onPick) async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Align(alignment: Alignment.centerLeft, child: Text(title, style: heading(20)))),
            for (var i = 0; i < options.length; i++)
              ListTile(
                title: Text(options[i]),
                trailing: i == current ? const Icon(Icons.check_rounded, color: C.accent) : null,
                onTap: () => Navigator.pop(c, i),
              ),
          ],
        ),
      ),
    );
    if (choice != null) setState(() => onPick(choice));
  }

  Future<void> _editAlt() async {
    final ctrl = TextEditingController(text: Api.altBase);
    final value = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(tr('Segundo endereço', 'Second address'), style: heading(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('Se o endereço principal não responder, a app tenta este. Útil para ter o endereço de casa e o do Tailscale.',
                'If the main address does not respond, the app tries this one. Useful for having both your home address and the Tailscale one.'),
                style: const TextStyle(color: C.muted, height: 1.45, fontSize: 13)),
            const SizedBox(height: 12),
            TextField(controller: ctrl, keyboardType: TextInputType.url, autocorrect: false, decoration: const InputDecoration(hintText: 'http://192.168.1.20:8787')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancelar', 'Cancel'), style: const TextStyle(color: C.text))),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: Text(tr('Guardar', 'Save'))),
        ],
      ),
    );
    if (value == null) return;
    await Api.setAltBase(value);
    if (mounted) setState(() {});
  }

  Widget _row(String label, String value, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Text(label, style: const TextStyle(fontSize: 14)),
              const SizedBox(width: 12),
              Expanded(child: Text(value, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: C.muted))),
              if (onTap != null) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.chevron_right_rounded, size: 18, color: C.muted)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _group(String title, List<Widget> rows) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: C.muted)),
        ),
        Panel(padding: const EdgeInsets.symmetric(vertical: 2), child: Column(children: rows)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final listKeys = _lists.keys.toList();
    final langs = {'auto': tr('Automático (telemóvel)', 'Automatic (phone)'), 'pt': 'Português', 'en': 'English'};
    final canUpdate = Platform.isAndroid && !storeBuild && !githubRepo.startsWith('UTILIZADOR');
    return SubPage(
      title: tr('Definições', 'Settings'),
      children: [
        _group(tr('APARÊNCIA', 'APPEARANCE'), [
          _row(tr('Idioma', 'Language'), langs[Prefs.language] ?? langs['auto']!,
              () => _pick(tr('Idioma', 'Language'), langs.values.toList(), langs.keys.toList().indexOf(Prefs.language), (i) => Lang.set(langs.keys.elementAt(i)))),
          _row(tr('Ecrã inicial', 'Home screen'), _tabs[Prefs.startTab.clamp(0, 4).toInt()], () => _pick(tr('Ecrã inicial', 'Home screen'), _tabs, Prefs.startTab, (i) => Prefs.startTab = i)),
          _row(tr('Galeria de novidades', 'Discover gallery'), _lists[Prefs.discoverList] ?? tr('Em breve', 'Coming soon'),
              () => _pick(tr('Lista ao abrir', 'List on open'), _lists.values.toList(), listKeys.indexOf(Prefs.discoverList), (i) => Prefs.discoverList = listKeys[i])),
        ]),
        _group(tr('LIGAÇÃO', 'CONNECTION'), [
          _row(tr('Endereço principal', 'Main address'), Api.base, null),
          _row(tr('Segundo endereço', 'Second address'), Api.altBase.isEmpty ? tr('Não definido', 'Not set') : Api.altBase, _editAlt),
          _row(tr('Utilizador', 'User'), '${Api.user} · ${{'admin': tr('administrador', 'administrator'), 'manage': tr('gestor', 'manager'), 'view': tr('consulta', 'view only')}[Api.role] ?? Api.role}', null),
        ]),
        _group(tr('SEGURANÇA', 'SECURITY'), [
          _row(tr('Pedir biometria ao abrir', 'Require biometrics on open'), Prefs.biometric ? tr('Ligado', 'On') : tr('Desligado', 'Off'), () => setState(() => Prefs.biometric = !Prefs.biometric)),
        ]),
        _group(tr('SOBRE', 'ABOUT'), [
          _row(tr('Versão', 'Version'), _version.isEmpty ? '…' : _version, null),
          if (canUpdate)
            _row(tr('Atualizações', 'Updates'), tr('Procurar agora', 'Check now'), () async {
              final found = await checkForUpdate(context, manual: true);
              if (!found && context.mounted) toast(context, tr('Já tens a versão mais recente.', 'You already have the latest version.'));
            }),
        ]),
        const SizedBox(height: 20),
        Text(
          tr('Serviços, endereços e chaves API alteram-se no painel web do servidor, não aqui. '
              'Os avisos chegam em tempo real com a app aberta; com ela fechada, liga o ntfy ou o Telegram no painel do servidor.',
              'Services, addresses and API keys are changed in the server web panel, not here. '
              'Notices arrive in real time while the app is open; when it is closed, set up ntfy or Telegram in the server panel.'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, height: 1.5, color: C.muted),
        ),
      ],
    );
  }
}
