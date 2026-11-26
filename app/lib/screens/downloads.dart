import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../i18n.dart';
import '../theme.dart';

const _limits = [0, 1048576, 5242880, 10485760];
List<String> get _limitLabels => [tr('Sem limite', 'No limit'), '1 MB/s', '5 MB/s', '10 MB/s'];

/// Fila de downloads de todos os clientes (Usenet e torrents) num só ecrã.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  List<Map<String, dynamic>>? _clients;
  String? _error;
  int _client = 0;
  Map<String, dynamic>? _data;
  final List<double> _speeds = [];
  Timer? _timer;
  String? _loading;

  @override
  void initState() {
    super.initState();
    _loadClients();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      // Só consulta com a app à frente e este separador visível.
      if (Live.active.value && Live.tab.value == 2) _loadQueue();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String get _id => str(_clients![_client]['id']);

  Future<void> _loadClients() async {
    try {
      final list = (await Api.get('/api/downloads') as List).cast<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        _clients = list;
        _error = null;
        if (_client >= list.length) _client = 0;
      });
      _loadQueue();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _loadQueue() async {
    final clients = _clients;
    if (clients == null || clients.isEmpty) return;
    final asked = _id;
    // Um pedido em curso para outro cliente não trava este.
    if (_loading == asked) return;
    _loading = asked;
    try {
      final d = await Api.get('/api/downloads/$asked') as Map<String, dynamic>;
      // Se o utilizador mudou de cliente entretanto, esta resposta já não interessa.
      if (!mounted || asked != _id) return;
      setState(() {
        _data = d;
        _error = null;
        _speeds.add(numOf(d['speed']).toDouble());
        if (_speeds.length > 20) _speeds.removeAt(0);
      });
    } catch (e) {
      if (mounted && _data == null) setState(() => _error = errorText(e));
    } finally {
      if (_loading == asked) _loading = null;
    }
  }

  Future<void> _do(Map<String, dynamic> body, [String? done]) async {
    if (await act(context, () => Api.post('/api/downloads/$_id/action', body), done)) _loadQueue();
  }

  Future<void> _addUrl() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(tr('Adicionar por endereço', 'Add by URL'), style: heading(20)),
        content: TextField(controller: ctrl, autofocus: true, keyboardType: TextInputType.url, decoration: InputDecoration(hintText: tr('https://… ou magnet:…', 'https://… or magnet:…'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancelar', 'Cancel'), style: const TextStyle(color: C.text))),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: Text(tr('Adicionar', 'Add'))),
        ],
      ),
    );
    if (url != null && url.isNotEmpty) _do({'action': 'addUrl', 'url': url}, tr('Adicionado à fila', 'Added to queue'));
  }

  static const _fileClients = {'qbittorrent', 'deluge', 'transmission'};

  Future<void> _addFile() async {
    final picked = await FilePicker.pickFiles(withData: true);
    final f = picked?.files.single;
    if (f == null || !mounted) return;
    final bytes = f.bytes;
    if (!f.name.toLowerCase().endsWith('.torrent') || bytes == null) {
      toast(context, tr('Escolhe um ficheiro .torrent.', 'Pick a .torrent file.'));
      return;
    }
    _do({'action': 'addFile', 'name': f.name, 'file': base64Encode(bytes)}, tr('Adicionado à fila', 'Added to queue'));
  }

  void _itemMenu(Map<String, dynamic> it) {
    final paused = it['status'] == 'paused';
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(str(it['name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            ListTile(
              leading: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
              title: Text(paused ? tr('Retomar', 'Resume') : tr('Pausar', 'Pause')),
              onTap: () {
                Navigator.pop(c);
                _do({'action': paused ? 'resume' : 'pause', 'id': it['id']});
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: C.red),
              title: Text(tr('Apagar com os ficheiros', 'Delete with files'), style: const TextStyle(color: C.red)),
              onTap: () async {
                Navigator.pop(c);
                if (await confirm(context, tr('Apagar este download?', 'Delete this download?'), tr('Os ficheiros já descarregados também são apagados.', 'Files already downloaded are deleted too.'), tr('Apagar', 'Delete'))) {
                  _do({'action': 'delete', 'id': it['id']}, tr('Apagado', 'Deleted'));
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _spark() {
    final max = _speeds.fold<double>(1, (a, b) => b > a ? b : a);
    return Semantics(
      label: tr('Velocidade no último minuto', 'Speed over the last minute'),
      child: SizedBox(
        height: 44,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in _speeds.length > 12 ? _speeds.sublist(_speeds.length - 12) : _speeds)
              Container(
                width: 7,
                height: 4 + 40 * (s / max),
                margin: const EdgeInsets.only(left: 4),
                decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(4)),
              ),
          ],
        ),
      ),
    );
  }

  static Map<String, String> get _statusText => {
        'downloading': tr('A descarregar', 'Downloading'),
        'paused': tr('Em pausa', 'Paused'),
        'queued': tr('Em espera', 'Queued'),
        'seeding': tr('A semear', 'Seeding'),
        'done': tr('Concluído', 'Completed'),
        'error': tr('Com erro', 'Error'),
      };

  Widget _item(Map<String, dynamic> it) {
    final status = str(it['status']);
    final color = status == 'error' ? C.red : (status == 'downloading' ? C.accent : (status == 'done' || status == 'seeding' ? C.green : C.blue));
    final eta = fmtEta(it['eta']);
    final paused = status == 'paused';
    Widget hint(IconData icon, String label, Alignment side, Color c) => Container(
          alignment: side,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(color: C.raised, borderRadius: BorderRadius.circular(18)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: c, size: 20), const SizedBox(width: 6), Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w600))]),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Dismissible(
        key: ValueKey('dl-$_client-${it['id']}'),
        // Deslizar para a direita pausa ou retoma; para a esquerda apaga (com confirmação). O menu faz o mesmo.
        background: hint(paused ? Icons.play_arrow_rounded : Icons.pause_rounded, paused ? tr('Retomar', 'Resume') : tr('Pausar', 'Pause'), Alignment.centerLeft, C.accent),
        secondaryBackground: hint(Icons.delete_outline_rounded, tr('Apagar', 'Delete'), Alignment.centerRight, C.red),
        confirmDismiss: (dir) async {
          if (dir == DismissDirection.startToEnd) {
            _do({'action': paused ? 'resume' : 'pause', 'id': it['id']});
          } else if (await confirm(context, tr('Apagar este download?', 'Delete this download?'), tr('Os ficheiros já descarregados também são apagados.', 'Files already downloaded are deleted too.'), tr('Apagar', 'Delete'))) {
            _do({'action': 'delete', 'id': it['id']}, tr('Apagado', 'Deleted'));
          }
          return false;
        },
        child: Panel(
        radius: 18,
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(str(it['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 7),
                  Bar(numOf(it['progress']) / 100, color: color, height: 5),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: Text('${str(it['category']).isEmpty ? '' : '${it['category']} · '}${numOf(it['progress']).toInt()}% · ${_statusText[status] ?? status}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                      ),
                      Text('${fmtBytes(numOf(it['size']) - numOf(it['left']))} ${tr('de', 'of')} ${fmtBytes(numOf(it['size']))}${eta.isEmpty ? '' : ' · $eta'}', style: small),
                    ],
                  ),
                ],
              ),
            ),
            RoundIcon(Icons.more_vert_rounded, tooltip: tr('Opções: pausar ou apagar', 'Options: pause or delete'), background: C.raised, onTap: () => _itemMenu(it)),
          ],
        ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final clients = _clients;
    final d = _data;
    final items = d == null ? const <Map<String, dynamic>>[] : ((d['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final history = d == null ? const <Map<String, dynamic>>[] : ((d['history'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final paused = d != null && d['paused'] == true;
    final left = items.fold<num>(0, (a, i) => a + numOf(i['left']));
    final limit = d == null ? 0 : numOf(d['limit']).toInt();
    return RefreshIndicator(
      color: C.accent,
      backgroundColor: C.raised,
      onRefresh: _loadClients,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, navSpace),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d == null ? tr('Usenet e torrents', 'Usenet and torrents') : '${items.length} ${tr('na fila', 'in queue')} · ${fmtBytes(left)} ${tr('por descarregar', 'left to download')}', style: small),
                    Text('Downloads', style: heading(28)),
                  ],
                ),
              ),
              if (d != null) ...[
                RoundIcon(Icons.add_link_rounded, tooltip: tr('Adicionar por endereço', 'Add by URL'), onTap: _addUrl),
                const SizedBox(width: 8),
                if (_fileClients.contains(_id)) ...[
                  RoundIcon(Icons.upload_file_rounded, tooltip: tr('Adicionar ficheiro .torrent', 'Add .torrent file'), onTap: _addFile),
                  const SizedBox(width: 8),
                ],
                OutlinedButton(
                  onPressed: () => _do({'action': paused ? 'resumeAll' : 'pauseAll'}),
                  child: Text(paused ? tr('Retomar tudo', 'Resume all') : tr('Pausar tudo', 'Pause all')),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (clients == null && _error == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (_error != null && d == null) EmptyNote(_error!, action: tr('Tentar outra vez', 'Try again'), onAction: _loadClients),
          if (clients != null && clients.isEmpty)
            EmptyNote(tr('Nenhum cliente de downloads configurado. Ativa o SABnzbd, NZBGet ou um cliente de torrents no painel do servidor.', 'No download client configured. Enable SABnzbd, NZBGet or a torrent client in the server panel.')),
          if (clients != null && clients.length > 1) ...[
            PillRow(
              labels: [for (final c in clients) str(c['name'])],
              selected: _client,
              onSelect: (i) {
                setState(() {
                  _client = i;
                  _data = null;
                  _speeds.clear();
                });
                _loadQueue();
              },
            ),
            const SizedBox(height: 12),
          ],
          if (clients != null && clients.isNotEmpty && d == null && _error == null)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (d != null) ...[
            Panel(
              radius: 24,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(paused ? tr('Em pausa', 'Paused') : str(d['name']), style: small),
                            Text(fmtSpeed(numOf(d['speed'])), style: heading(30)),
                          ],
                        ),
                      ),
                      _spark(),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        Center(child: Padding(padding: const EdgeInsets.only(right: 8), child: Text(tr('Limite', 'Limit'), style: small))),
                        for (var i = 0; i < _limits.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              label: Text(_limitLabels[i], style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: limit == _limits[i] ? C.accent : const Color(0xFFC5CAD3))),
                              backgroundColor: limit == _limits[i] ? C.accentSoft : C.raised,
                              side: BorderSide.none,
                              shape: const StadiumBorder(),
                              padding: EdgeInsets.zero,
                              onPressed: () => _do({'action': 'setLimit', 'value': _limits[i]}, tr('Limite alterado', 'Limit changed')),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (items.isEmpty) EmptyNote(tr('A fila está vazia.', 'The queue is empty.')),
            for (final it in items) _item(it),
            if (history.isNotEmpty) ...[
              SectionLabel(tr('Histórico recente', 'Recent history')),
              for (final h in history)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    radius: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        Expanded(child: Text(str(h['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                        const SizedBox(width: 10),
                        Text(h['ok'] == true ? '${tr('Concluído', 'Completed')} · ${fmtBytes(numOf(h['size']))}' : tr('Falhou', 'Failed'),
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: h['ok'] == true ? C.green : C.red)),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
