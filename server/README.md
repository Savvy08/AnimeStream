# AnimeStream Web

Кроссплатформенный веб-клиент AnimeStream для macOS, Linux и Windows (Express + Vite + React 19 + Tailwind v4 + hls.js).

## Запуск

1. Установить зависимости: `npm install`
2. Режим разработки: `npm run dev`
3. Продакшн-сборка и запуск:
   - `npm run build`
   - macOS / Linux: `NODE_ENV=production npm start`
   - Windows (PowerShell): `$env:NODE_ENV="production"; npm start`

По умолчанию сервер слушает порт `3000` (переменная `PORT`).

## Хранилище

- `data/state.example.json` - пример структуры локального состояния.
- `data/state.json` создается автоматически при первом сохранении и добавлен в `.gitignore`.

## TorrServer и ffmpeg

`server.ts` ищет локальные бинарники `torrserver` и `ffmpeg` с учетом ОС (`which` на macOS/Linux, `where` на Windows) и поддерживает запуск/проксирование TorrServer через `/api/torrserver/*`.
