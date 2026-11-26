import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../api.dart';
import '../theme.dart';

/// Primeiro ecrã: ligar a app ao servidor por código QR ou com utilizador e palavra-passe.
class PairScreen extends StatefulWidget {
  const PairScreen({super.key});

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  final _server = TextEditingController(text: Api.base);
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  bool _camera = false;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onScan(BarcodeCapture capture) {
    if (_busy || capture.barcodes.isEmpty) return;
    final text = capture.barcodes.first.rawValue;
    if (text == null || text.isEmpty) return;
    setState(() => _camera = false);
    _run(() => Api.pair(text));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
          children: [
            Row(
              children: [
                const Icon(Icons.cell_tower_rounded, color: C.accent, size: 28),
                const SizedBox(width: 10),
                Text('LMDS', style: heading(20)),
              ],
            ),
            const SizedBox(height: 22),
            Text('Ligar ao teu servidor', style: heading(28)),
            const SizedBox(height: 8),
            const Text(
              'Abre o painel do LMDS no servidor, gera um código e aponta-lhe a câmara. '
              'As chaves do Radarr, Sonarr e restantes serviços ficam lá, nunca neste telemóvel.',
              style: TextStyle(color: C.muted, height: 1.5),
            ),
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 230,
                child: _camera
                    ? MobileScanner(onDetect: _onScan)
                    : Material(
                        color: C.card,
                        child: InkWell(
                          onTap: _busy ? null : () => setState(() => _camera = true),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.qr_code_scanner_rounded, size: 54, color: C.accent),
                              const SizedBox(height: 10),
                              Text(_busy ? 'A ligar…' : 'Tocar para ler o código QR', style: const TextStyle(fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: C.red)),
            ],
            const SizedBox(height: 18),
            const Row(
              children: [
                Expanded(child: Divider(color: C.line)),
                Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('ou entra manualmente', style: small)),
                Expanded(child: Divider(color: C.line)),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _server,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Endereço do servidor', hintText: 'http://pc-casa:8787'),
            ),
            const SizedBox(height: 10),
            TextField(controller: _user, autocorrect: false, decoration: const InputDecoration(labelText: 'Utilizador')),
            const SizedBox(height: 10),
            TextField(
              controller: _pass,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Palavra-passe'),
              onSubmitted: (_) => _run(() => Api.login(_server.text, _user.text, _pass.text)),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : () => _run(() => Api.login(_server.text, _user.text, _pass.text)),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              child: Text(_busy ? 'A ligar…' : 'Entrar'),
            ),
            const SizedBox(height: 18),
            const Text(
              'A app guarda só um código de sessão, que podes revogar no servidor a qualquer momento.',
              textAlign: TextAlign.center,
              style: small,
            ),
          ],
        ),
      ),
    );
  }
}
