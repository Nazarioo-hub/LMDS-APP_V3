// Valores fixos da app.

/// Repositório de onde a versão Android vai buscar atualizações, no formato utilizador/repositório.
/// Enquanto tiver "UTILIZADOR", a procura de atualizações fica desligada.
const String githubRepo = 'UTILIZADOR/LMDS';

/// Compilar com --dart-define=STORE=true para as lojas: desliga a atualização pelo GitHub,
/// que a Play Store não permite.
const bool storeBuild = bool.fromEnvironment('STORE');

const String appName = 'LMDS';
