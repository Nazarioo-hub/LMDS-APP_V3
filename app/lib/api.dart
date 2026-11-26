import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';

class ApiException implements Exception {
  ApiException(this.message, [this.status = 0]);
  final String message;
  final int status;
  @override
  String toString() => message;
}

/// Ligação ao servidor LMDS. A app só guarda o endereço e um código de sessão;
/// as chaves dos serviços ficam no servidor.
class Api {
  static const _store = FlutterSecureStorage();
  static String base = '';
  static String altBase = '';
  static String token = '';
  static String user = '';
  static bool admin = false;
  static String role = 'manage';
  static final ValueNotifier<bool> signedIn = ValueNotifier<bool>(false);
  static final http.Client _client = http.Client();

  /// Contas de consulta só podem ver e pedir títulos; o servidor é quem faz cumprir a regra.
  static bool get canManage => role != 'view';

  static Future<void> load() async {
    try {
      base = await _store.read(key: 'base') ?? '';
      altBase = await _store.read(key: 'altBase') ?? '';
      token = await _store.read(key: 'token') ?? '';
      user = await _store.read(key: 'user') ?? '';
      admin = (await _store.read(key: 'admin')) == '1';
      role = await _store.read(key: 'role') ?? 'manage';
    } catch (_) {
      // Armazenamento ilegível (por exemplo depois de restaurar um backup): pede novo emparelhamento.
      token = '';
    }
    signedIn.value = base.isNotEmpty && token.isNotEmpty;
  }

  static String clean(String url) {
    var u = url.trim();
    if (u.isEmpty) return u;
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'http://$u';
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  static String get _device => Platform.isIOS ? 'iPhone' : 'Android';

  static Future<void> _open(String server, Map<String, dynamic> data) async {
    base = server;
    token = data['token'] as String;
    user = (data['user'] ?? '').toString();
    admin = data['admin'] == true;
    role = (data['role'] ?? (admin ? 'admin' : 'manage')).toString();
    await _store.write(key: 'role', value: role);
    await _store.write(key: 'base', value: base);
    await _store.write(key: 'token', value: token);
    await _store.write(key: 'user', value: user);
    await _store.write(key: 'admin', value: admin ? '1' : '0');
    signedIn.value = true;
  }

  static Future<void> login(String server, String name, String pass) async {
    final s = clean(server);
    final data = await _raw('POST', '$s/api/login', {'user': name, 'pass': pass, 'device': _device});
    await _open(s, data as Map<String, dynamic>);
  }

  /// O código QR traz {"u": endereço, "c": código de uso único}.
  static Future<void> pair(String qrText) async {
    Map<String, dynamic> qr;
    try {
      qr = jsonDecode(qrText) as Map<String, dynamic>;
    } catch (_) {
      throw ApiException(tr('Este código não é do LMDS', 'This code is not from LMDS'));
    }
    final s = clean((qr['u'] ?? '').toString());
    if (s.isEmpty || qr['c'] == null) throw ApiException(tr('Este código não é do LMDS', 'This code is not from LMDS'));
    final data = await _raw('POST', '$s/api/pair', {'code': qr['c'], 'device': _device});
    await _open(s, data as Map<String, dynamic>);
  }

  static Future<void> setAltBase(String url) async {
    altBase = clean(url);
    await _store.write(key: 'altBase', value: altBase);
  }

  static Future<void> logout({bool tellServer = true}) async {
    if (tellServer && token.isNotEmpty) {
      try {
        await post('/api/logout');
      } catch (_) {}
    }
    token = '';
    await _store.delete(key: 'token');
    signedIn.value = false;
  }

  static Future<dynamic> get(String path) => _send('GET', path);
  static Future<dynamic> post(String path, [Object? body]) => _send('POST', path, body);
  static Future<dynamic> put(String path, Object body) => _send('PUT', path, body);
  static Future<dynamic> delete(String path) => _send('DELETE', path);
  static Future<dynamic> patch(String path, [Object? body]) => _send('PATCH', path, body);

  /// Abre o fluxo de avisos em tempo real; devolve as linhas à medida que chegam.
  static Future<Stream<String>> eventStream() async {
    final req = http.Request('GET', Uri.parse('$base/api/events/stream'));
    req.headers['Authorization'] = 'Bearer $token';
    req.headers['Accept'] = 'text/event-stream';
    final res = await _client.send(req).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw ApiException(tr('Sem avisos em tempo real', 'No real-time notices'), res.statusCode);
    return res.stream.transform(utf8.decoder).transform(const LineSplitter());
  }

  /// Caminho para a API de um serviço através do servidor.
  static String px(String service, String path) => '/api/proxy/$service$path';

  static Future<dynamic> _send(String method, String path, [Object? body]) async {
    // Com segundo endereço definido, desiste depressa do primeiro para a app não parecer parada.
    final quick = altBase.isNotEmpty ? const Duration(seconds: 8) : const Duration(seconds: 60);
    try {
      return await _raw(method, base + path, body, quick);
    } on _Offline catch (e) {
      // Sem resposta no endereço atual: tenta o outro (casa / fora de casa) e fica com o que responder.
      if (altBase.isEmpty) throw ApiException(tr('Sem ligação ao servidor', 'No connection to the server'));
      // Um pedido que altera dados e ficou sem resposta pode ter chegado ao servidor: repeti-lo duplicava a ação.
      if (method != 'GET' && e.maybeDelivered) throw ApiException(tr('O servidor demorou a responder. Confirma se a ação ficou feita antes de repetir.', 'The server took too long to respond. Check whether the action went through before repeating it.'));
      try {
        final result = await _raw(method, altBase + path, body, const Duration(seconds: 60));
        final old = base;
        base = altBase;
        altBase = old;
        await _store.write(key: 'base', value: base);
        await _store.write(key: 'altBase', value: altBase);
        return result;
      } on _Offline {
        throw ApiException(tr('Sem ligação ao servidor', 'No connection to the server'));
      }
    }
  }

  static Future<dynamic> _raw(String method, String url, [Object? body, Duration timeout = const Duration(seconds: 60)]) async {
    http.Response res;
    try {
      final req = http.Request(method, Uri.parse(url));
      req.headers['Accept'] = 'application/json';
      // Os títulos do TMDB vêm no idioma da app; em português vale o idioma definido no painel.
      if (Lang.english) req.headers['X-Lang'] = 'en-US';
      if (token.isNotEmpty) req.headers['Authorization'] = 'Bearer $token';
      if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      final streamed = await _client.send(req).timeout(timeout);
      res = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 90));
    } on SocketException {
      throw _Offline(false);
    } on TimeoutException {
      throw _Offline(true);
    } on http.ClientException {
      throw _Offline(false);
    } on FormatException {
      throw ApiException(tr('Endereço do servidor inválido', 'Invalid server address'));
    } on ArgumentError {
      throw ApiException(tr('Endereço do servidor inválido', 'Invalid server address'));
    }
    dynamic data;
    final text = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (text.isNotEmpty) {
      try {
        data = jsonDecode(text);
      } catch (_) {
        data = null;
      }
    }
    if (res.statusCode == 401 && token.isNotEmpty && url.startsWith(base) && !url.contains('/api/proxy/')) {
      await logout(tellServer: false);
      throw ApiException(tr('A sessão terminou. Volta a ligar a app ao servidor.', 'Your session has ended. Connect the app to the server again.'), 401);
    }
    if (res.statusCode >= 400) {
      var msg = '${tr('Erro', 'Error')} ${res.statusCode}';
      if (data is Map && data['error'] != null) msg = data['error'].toString();
      if (data is Map && data['message'] != null) msg = data['message'].toString();
      if (data is List && data.isNotEmpty && data.first is Map && data.first['errorMessage'] != null) {
        msg = data.first['errorMessage'].toString();
      }
      throw ApiException(msg, res.statusCode);
    }
    return data;
  }
}

class _Offline implements Exception {
  _Offline(this.maybeDelivered);

  /// Verdadeiro quando o pedido pode ter chegado ao servidor (esgotou o tempo à espera da resposta).
  final bool maybeDelivered;
}

/// Estado partilhado entre ecrãs, para só haver consultas ao servidor quando fazem falta.
class Live {
  /// Falso com a app em segundo plano: nada de consultas nem de ligações abertas.
  static final ValueNotifier<bool> active = ValueNotifier<bool>(true);

  /// Separador visível na barra de navegação.
  static final ValueNotifier<int> tab = ValueNotifier<int>(0);

  /// Resumo do servidor (downloads, sessões, serviços em baixo), atualizado pelo ecrã principal.
  static final ValueNotifier<Map<String, dynamic>?> pulse = ValueNotifier<Map<String, dynamic>?>(null);

  /// Último aviso recebido em tempo real.
  static final ValueNotifier<Map<String, dynamic>?> lastEvent = ValueNotifier<Map<String, dynamic>?>(null);
}

/// Preferências simples guardadas no telemóvel.
class Prefs {
  static late SharedPreferences _p;
  static Future<void> load() async => _p = await SharedPreferences.getInstance();

  static int get startTab => _p.getInt('startTab') ?? 0;
  static set startTab(int v) => _p.setInt('startTab', v);

  static String get discoverList => _p.getString('discoverList') ?? 'upcoming';
  static set discoverList(String v) => _p.setString('discoverList', v);

  static int get lastSeenEvent => _p.getInt('lastSeenEvent') ?? 0;
  static set lastSeenEvent(int v) => _p.setInt('lastSeenEvent', v);

  static bool get biometric => _p.getBool('biometric') ?? false;
  static set biometric(bool v) => _p.setBool('biometric', v);

  static String get language => _p.getString('language') ?? 'auto';
  static set language(String v) => _p.setString('language', v);

  static String get skippedVersion => _p.getString('skippedVersion') ?? '';
  static set skippedVersion(String v) => _p.setString('skippedVersion', v);
}
