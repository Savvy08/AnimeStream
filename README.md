# AnimeStream

Потоковый просмотр аниме в 4K через торренты и онлайн-просмотр через YummyAnime в одном окне: нативный клиент для macOS, Android-приложение и кроссплатформенный веб-сервер.

<p align="center">
  <img src="docs/screenshots/torrents.png" width="49%" alt="Пространство Торренты" />
  <img src="docs/screenshots/yummyanime.png" width="49%" alt="Пространство YummyAnime" />
</p>

## Скачать

- <img src="docs/icons/macos.svg" width="16" height="16" align="absmiddle" /> **macOS (нативный клиент)** - [AnimeStream-v1.1.0-macOS.zip](https://github.com/Savvy08/AnimeStream/releases/download/v1.1.0/AnimeStream-v1.1.0-macOS.zip)
- <img src="docs/icons/android.svg" width="16" height="16" align="absmiddle" /> **Android (APK)** - [AnimeStream-v1.0-android-debug.apk](https://github.com/Savvy08/AnimeStream/releases/download/android-v1.0/AnimeStream-v1.0-android-debug.apk)
- <img src="docs/icons/macos.svg" width="16" height="16" align="absmiddle" /> **Сервер для macOS (arm64)** - [AnimeStream-Web-macOS.zip](https://github.com/Savvy08/AnimeStream/releases/download/web-v1.0/AnimeStream-Web-macOS.zip)
- <img src="docs/icons/linux.svg" width="16" height="16" align="absmiddle" /> **Сервер для Linux (x64)** - [AnimeStream-Web-Linux.tar.gz](https://github.com/Savvy08/AnimeStream/releases/download/web-v1.0/AnimeStream-Web-Linux.tar.gz)
- <img src="docs/icons/windows.svg" width="16" height="16" align="absmiddle" /> **Сервер для Windows (x64)** - [AnimeStream-Web-Windows.zip](https://github.com/Savvy08/AnimeStream/releases/download/web-v1.0/AnimeStream-Web-Windows.zip)

## Два пространства

- <img src="docs/icons/torrent.svg" width="16" height="16" align="absmiddle" /> **Торренты** - поиск раздач (NNM-Club, Rutor, Nyaa, JacRed), стриминг напрямую в IINA, разбивка длинных склеек (2-3 часа) по сериям, автотрекинг просмотренных серий и точки остановки.
- <img src="docs/icons/yummyanime.svg" width="16" height="16" align="absmiddle" /> **YummyAnime** - каталог, обложки, синхронизация профиля (`Смотрю`, `Просмотрено`, `Планы`, `Отложено`) без пароля по нику/ID или по аккаунту/токену, встроенный онлайн-плеер (Kodik, Alloha, CVH) с выбором русской озвучки и серий.

## Как работает и на чем держится

- **macOS (SwiftUI, macOS 13+)** - нативный интерфейс без Electron, встроенный **TorrServer MatriX.153** на `127.0.0.1:18095` с буфером только в RAM, плеер **IINA + mpv IPC** (автотрекинг серий, «Легкий режим»), кэш обложек и `~/Library/Application Support/AnimeStream/state.json`.
- **Android (`android/`)** - Kotlin, Jetpack Compose, Material 3, Media3 (ExoPlayer), Room, OkHttp/Moshi, Coil и блокировщик рекламы для онлайн-плееров.
- **Сервер (`server/`)** - standalone-сборка (Express + React 19 + Tailwind v4 + hls.js, Node.js не требуется) для macOS, Linux и Windows с локальным `data/state.json` и поиском локальных `torrserver`/`ffmpeg`.
- **Каталоги и плееры** - `api.yani.tv` (основной), `aniliberty.top` и `shikimori.io` (на выбор в Настройках). Онлайн-плееры открываются во встроенном `iframe`.

## Установка

- **macOS:** распакуй `AnimeStream-v1.1.0-macOS.zip`, перетащи `AnimeStream.app` в `/Applications`. Для 4K-торрентов нужен [IINA](https://iina.io/) в `/Applications/IINA.app`.
- **Android:** скачай `AnimeStream-v1.0-android-debug.apk` и установи на устройство (debug-подпись).
- **Сервер:** распакуй архив под свою ОС, запусти `animestream-server` (на Windows `animestream-server.exe`) и открой `http://localhost:3000`. На macOS при первом запуске может понадобиться снять карантин (`xattr -cr animestream-server`).
