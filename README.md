# LMDS 0.3.0

Gestor do servidor multimédia de casa, em duas partes:

- **server/**: servidor Node.js (Docker) que guarda as chaves API e fala com os serviços.
- **app/**: app Flutter para Android e iOS. Só guarda o endereço do servidor e um código de sessão.

## 1. Servidor

Na máquina onde correm os serviços (ou outra na mesma rede):

```
cd server
docker compose up -d --build
```

Abre `http://IP-DA-MAQUINA:8787` no browser:

1. Cria a conta de administrador. O painel pede um **código de instalação**, que aparece nos registos do contentor: `docker logs lmds`. Em alternativa, define `ADMIN_USER` e `ADMIN_PASS` no `docker-compose.yml` antes do primeiro arranque.
2. Em **Serviços**, ativa cada serviço, indica o endereço e a chave, e carrega em **Testar**.
3. Em **Definições**, indica o endereço público (por exemplo o nome Tailscale da máquina) e a chave do TMDB, necessária para a galeria de novidades e para o catálogo. A chave é gratuita em themoviedb.org. O campo **País** define as plataformas de streaming que aparecem nos filtros.
   Opcional: o Client ID do Trakt (regista uma aplicação em trakt.tv/oauth/applications) junta as listas "a ver agora", "populares", "mais aguardados" e "mais vistos da semana".
4. Em **Ligar um telemóvel**, gera o código QR.

Pedir o código QR por um bot (opcional): define `PAIR_SECRET` no ambiente do contentor. Um programa na mesma máquina faz `POST /api/bot/paircode` com o cabeçalho `X-Pair-Secret` e recebe o QR em PNG (base64), válido 5 minutos e para uma só utilização. Sem `PAIR_SECRET`, esta rota não existe.

A configuração fica num volume do Docker (`lmds-data`). Para a guardar ou mudar de máquina, usa **Cópia de segurança** no painel: o ficheiro contém as chaves, não o partilhes.

### Vens da 0.2.0?

A 0.2.0 guardava os dados na pasta `server/data`. Antes de atualizar, copia o `config.json` dessa pasta; depois de arrancar a 0.3.0, copia-o para o volume com `docker cp config.json lmds:/data/config.json` e reinicia com `docker restart lmds`. As contas antigas mantêm-se: administradores continuam administradores e as restantes passam a gestores.

### Avisos e automação

- **Tempo real:** em **Avisos**, copia o endereço do webhook para o Radarr, Sonarr, Lidarr e Readarr (Settings › Connect › Webhook). A app aberta recebe os avisos no instante.
- **Com a app fechada:** indica um tópico do ntfy ou um bot do Telegram no mesmo sítio e carrega em **Enviar teste**.
- **Automação:** pausar downloads enquanto alguém vê, limitar a velocidade por horário e voltar a procurar o que falhou. Também se liga na app, em Serviços › Automação.
- **Papéis:** Consulta (vê e pede títulos), Gestor (adiciona, apaga, controla downloads) e Administrador (também mexe no painel).

Sem Docker: `npm install` e `npm start` dentro de `server/` (Node 20 ou superior).

## 2. App

Precisas do Flutter instalado (3.24 ou superior).

```
cd app
dart tool/setup.dart
flutter build apk --release
```

O script `tool/setup.dart` corre uma vez: cria as pastas `android/` e `ios/`, aplica as permissões (internet, câmara, HTTP na rede local) e gera os ícones.

- APK: `app/build/app/outputs/flutter-apk/app-release.apk`
- iOS: `flutter build ios --release` num Mac com Xcode, depois de escolheres a tua equipa de assinatura no Xcode.
- Para testar no telemóvel ligado por cabo: `flutter run`.

### Atualização pelo GitHub (Android)

Em `app/lib/config.dart`, troca `UTILIZADOR/LMDS` pelo teu repositório. A app compara a versão instalada com a última release e abre o download do ficheiro `.apk` anexado a essa release. A tag da release tem de ser o número da versão (`0.2.0` ou `v0.2.0`).

Para publicar nas lojas, compila com `--dart-define=STORE=true`, que desliga esta procura (a Play Store não a permite).

## O que está incluído

| Área | Serviços | Funções |
|---|---|---|
| Biblioteca | Radarr, Sonarr, Lidarr, Readarr | Grelha de cartazes, filtro, em falta, fila, adicionar, monitorizar, apagar, pesquisa automática e manual, temporadas e episódios |
| Downloads | SABnzbd, NZBGet, qBittorrent, Deluge, Transmission, rTorrent | Fila, velocidade, pausar/retomar, apagar, limite, adicionar por endereço, histórico |
| Pesquisa | Prowlarr, Jackett | Pesquisa em todos os indexadores e envio para download |
| Atividade | Tautulli, Overseerr | Sessões em curso, pedidos por aprovar ou recusar |
| Legendas | Bazarr | Legendas em falta e pesquisa |
| Servidor | Unraid | CPU, memória, discos, contentores Docker (iniciar/parar) |
| Catálogo | TMDB, Trakt | Todos os filmes e séries do TMDB com pesquisa e filtros por plataforma (Netflix, Disney+, Prime Video e as restantes do teu país), género, ano e ordenação; listas do Trakt; adicionar com um toque |
| Ficha do título | TMDB, OMDb | Trailer, elenco, classificação etária, onde ver em streaming, notas (IMDb, Rotten Tomatoes e Metacritic com chave OMDb), coleções com "adicionar os que faltam", títulos parecidos |
| Diagnóstico | Radarr, Sonarr | "Porque não descarregou?": junta monitorização, disponibilidade, fila, histórico, avisos do serviço, espaço em disco e clientes de download |
| Multimédia | Jellyfin, Emby, Plex, Jellyseerr | Quem está a ver, adicionados recentemente, pedidos |
| Família | LMDS | Papéis por utilizador, pedidos com aprovação, registo de quem fez o quê |
| Automação | LMDS | Regras automáticas, previsão de disco, resumo semanal, "Para ti" no catálogo |
| Geral | TMDB | Galeria de novidades, calendário, avisos em tempo real, bloqueio por biometria, definições |

## Limites desta versão

- Com a app fechada, os avisos chegam pelo ntfy ou pelo Telegram, não como notificação da própria app (isso exige Firebase e uma conta Apple Developer).
- Wake-on-LAN e widgets não estão incluídos.
- O servidor foi testado com serviços simulados. A app não foi compilada antes da entrega: se `flutter analyze` ou a compilação apontarem erros, envia a saída para serem corrigidos.
- As chamadas ao Bazarr e ao Unraid seguem a documentação pública, sem teste contra instalações reais.
- O catálogo foi testado com respostas simuladas do TMDB e do Trakt, não com as APIs reais. O filtro por plataforma depende dos dados de disponibilidade do TMDB para o país escolhido.
- As ligações a Jellyfin, Emby e Plex também só foram testadas com respostas simuladas (o Plex e o Emby nem isso: seguem a documentação).
- A regra "voltar a procurar o que falhou" apaga o download falhado da fila e bloqueia esse resultado. Liga-a só se for esse o comportamento que queres.

## Por fazer

Ideias da revisão que ficaram para as próximas versões, por ordem sugerida:

1. Notificações da própria app com ela fechada (Firebase/APNs com um pequeno serviço intermédio).
2. Várias instâncias do mesmo serviço (por exemplo Radarr 1080p e 4K).
3. Partilhar para a app (links magnet, ficheiros .nzb e .torrent), widgets, atalhos e mosaico de definições rápidas.
4. Importação manual de downloads presos e gestão de ficheiros.
5. Tema claro, layout para tablets, painel personalizável, cor do cartaz no detalhe, esqueletos de carregamento.
6. Limpeza inteligente (o que já foi visto), watchlist, filtros avançados do catálogo, filmografia por pessoa.
7. Mais integrações: Portainer/Docker, Glances, Autobrr, Tdarr, Maintainerr, Proxmox, TrueNAS, Synology/QNAP.
8. Importar serviços a partir do Prowlarr, imagem Docker publicada, modelo para Unraid, testes automáticos.
9. Cache local e modo offline, fontes incluídas na app, HTTPS no servidor.
10. Preparação para a Play Store e a App Store (ficou de fora a teu pedido).

## Segurança

- As chaves API nunca saem do servidor. O proxy só deixa passar as partes da API de cada serviço que a app usa.
- O servidor usa HTTP simples: usa-o dentro de casa ou por Tailscale, não o exponhas diretamente à internet.
- Cada telemóvel tem a sua sessão, que podes revogar no painel. As sessões caducam ao fim de 30 dias sem uso (12 horas no painel).
- Se o `config.json` ficar ilegível, o servidor recusa arrancar em vez de reabrir a instalação; repõe a cópia `config.bak.json` que fica ao lado.
- Atrás de um reverse proxy teu, define `TRUST_PROXY=1` para o limite de tentativas de login contar o endereço real.
