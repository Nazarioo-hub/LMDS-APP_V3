import 'package:flutter/widgets.dart';

import 'api.dart';

/// Idioma da app. A preferência 'auto' segue o telemóvel: português se estiver em português, inglês nos restantes.
class Lang {
  static bool english = false;

  static void apply() {
    final choice = Prefs.language;
    english = choice == 'en' || (choice == 'auto' && WidgetsBinding.instance.platformDispatcher.locale.languageCode != 'pt');
  }

  /// Muda o idioma e volta a construir todos os ecrãs abertos, sem perder o estado.
  static void set(String choice) {
    Prefs.language = choice;
    apply();
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(mark);
  }
}

String tr(String pt, String en) => Lang.english ? en : pt;
