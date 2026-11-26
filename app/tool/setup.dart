// Prepara o projeto para compilar: cria as pastas android/ e ios/, aplica as permissões
// de que a app precisa e gera os ícones. Correr uma vez, dentro da pasta app:
//
//   dart tool/setup.dart
//
import 'dart:io';

Future<void> run(String cmd, List<String> args) async {
  stdout.writeln('\n> $cmd ${args.join(' ')}');
  final p = await Process.start(cmd, args, mode: ProcessStartMode.inheritStdio, runInShell: true);
  final code = await p.exitCode;
  if (code != 0) {
    stderr.writeln('O comando falhou (código $code). Corrige o erro acima e volta a correr este script.');
    exit(code);
  }
}

void copyDir(Directory from, Directory to) {
  to.createSync(recursive: true);
  for (final e in from.listSync()) {
    final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (e is Directory) {
      copyDir(e, Directory('${to.path}/$name'));
    } else if (e is File) {
      e.copySync('${to.path}/$name');
    }
  }
}

void patch(String path, String Function(String) change) {
  final f = File(path);
  if (!f.existsSync()) {
    stdout.writeln('  (não encontrei $path, passo à frente)');
    return;
  }
  final before = f.readAsStringSync();
  final after = change(before);
  if (after != before) {
    f.writeAsStringSync(after);
    stdout.writeln('  atualizado: $path');
  }
}

Future<void> main() async {
  if (!File('pubspec.yaml').existsSync() || !Directory('lib').existsSync()) {
    stderr.writeln('Corre este script dentro da pasta "app" (onde está o pubspec.yaml).');
    exit(1);
  }

  // O "flutter create" pode reescrever ficheiros: guarda os nossos e repõe-nos a seguir.
  final keep = Directory('.lmds_keep');
  if (keep.existsSync()) keep.deleteSync(recursive: true);
  copyDir(Directory('lib'), Directory('${keep.path}/lib'));
  File('pubspec.yaml').copySync('${keep.path}/pubspec.yaml');

  await run('flutter', ['create', '--project-name', 'lmds', '--org', 'pt.lmds', '--platforms', 'android,ios', '.']);

  Directory('lib').deleteSync(recursive: true);
  copyDir(Directory('${keep.path}/lib'), Directory('lib'));
  File('${keep.path}/pubspec.yaml').copySync('pubspec.yaml');
  keep.deleteSync(recursive: true);
  final sample = File('test/widget_test.dart');
  if (sample.existsSync()) sample.deleteSync();

  stdout.writeln('\nA aplicar permissões…');
  // Android: internet, câmara (código QR) e HTTP simples, porque o servidor em casa não usa HTTPS.
  patch('android/app/src/main/AndroidManifest.xml', (s) {
    if (!s.contains('android.permission.CAMERA')) {
      s = s.replaceFirst('<application',
          '<uses-permission android:name="android.permission.INTERNET"/>\n    <uses-permission android:name="android.permission.CAMERA"/>\n    <application');
    }
    if (!s.contains('USE_BIOMETRIC')) {
      s = s.replaceFirst('<application', '<uses-permission android:name="android.permission.USE_BIOMETRIC"/>\n    <application');
    }
    if (!s.contains('usesCleartextTraffic')) {
      s = s.replaceFirst('<application', '<application\n        android:usesCleartextTraffic="true"');
    }
    return s.replaceFirst('android:label="lmds"', 'android:label="LMDS"');
  });
  for (final gradle in ['android/app/build.gradle.kts', 'android/app/build.gradle']) {
    patch(gradle, (s) => s.replaceAll('flutter.minSdkVersion', '24'));
  }
  // O desbloqueio por biometria precisa de uma FragmentActivity no Android.
  final main = Directory('android/app/src/main');
  if (main.existsSync()) {
    for (final f in main.listSync(recursive: true).whereType<File>()) {
      if (f.path.endsWith('MainActivity.kt') || f.path.endsWith('MainActivity.java')) {
        patch(f.path, (s) => s.contains('FlutterFragmentActivity') ? s : s.replaceAll('FlutterActivity', 'FlutterFragmentActivity'));
      }
    }
  }
  // iOS: texto do pedido da câmara, acesso à rede local e HTTP simples.
  patch('ios/Runner/Info.plist', (s) {
    if (!s.contains('NSCameraUsageDescription')) {
      const extra = '\t<key>NSCameraUsageDescription</key>\n'
          '\t<string>A câmara serve para ler o código QR que liga a app ao teu servidor.</string>\n'
          '\t<key>NSFaceIDUsageDescription</key>\n'
          '\t<string>O Face ID serve para desbloquear o LMDS.</string>\n'
          '\t<key>NSPhotoLibraryUsageDescription</key>\n'
          '\t<string>O LMDS só abre ficheiros que escolhes, como um .torrent.</string>\n'
          '\t<key>NSLocalNetworkUsageDescription</key>\n'
          '\t<string>A app liga-se ao servidor LMDS na tua rede.</string>\n'
          '\t<key>NSAppTransportSecurity</key>\n'
          '\t<dict>\n\t\t<key>NSAllowsArbitraryLoads</key>\n\t\t<true/>\n\t</dict>\n';
      final end = s.lastIndexOf('</dict>');
      if (end > 0) s = s.substring(0, end) + extra + s.substring(end);
    }
    return s.replaceFirstMapped(RegExp(r'(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)'), (m) => '${m[1]}LMDS${m[2]}');
  });

  await run('flutter', ['pub', 'get']);
  await run('dart', ['run', 'flutter_launcher_icons']);

  stdout.writeln('\nPronto. Para compilar:');
  stdout.writeln('  flutter build apk --release        (Android)');
  stdout.writeln('  flutter build ios --release        (iOS, num Mac com Xcode)');
}
