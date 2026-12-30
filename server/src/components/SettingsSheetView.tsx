import React, { useEffect, useRef, useState } from 'react';
import {
  Palette,
  Settings,
  HardDrive,
  FileSearch,
  Server,
  Download,
  Upload,
  Trash2,
  Copy,
  RefreshCw,
  Play,
  Square,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import {
  AppState,
  AppThemeMode,
  DEFAULT_APP_STATE,
  LogLevel,
  MetadataProvider,
  PROVIDER_META,
  SettingsTab,
} from '../types';
import { downloadTextFile, generateMarkdownExport, getErrorMessage } from '../lib/helpers';

const RAM_OPTIONS = [64, 128, 256, 512];

export function SettingsSheetView() {
  const {
    state,
    updateState,
    replaceState,
    torrServerStatus,
    refreshTorrServerStatus,
    startLocalTorrServer,
    stopLocalTorrServer,
    applyTorrServerCacheSize,
    logs,
    clearLogs,
    showToast,
    addLog,
  } = useApp();

  const [tab, setTab] = useState<SettingsTab>('system');
  const [logFilter, setLogFilter] = useState<'all' | LogLevel>('all');
  const [setupGuide, setSetupGuide] = useState<{
    macOS: string;
    windows: string;
    linux: string;
  } | null>(null);
  const [updateInfo, setUpdateInfo] = useState<{
    currentVersion: string;
    latestVersion: string;
    hasUpdate: boolean;
    assetName: string;
    downloadUrl: string | null;
    isCompiledBinary: boolean;
  } | null>(null);
  const [updateBusy, setUpdateBusy] = useState<'idle' | 'checking' | 'applying'>('idle');
  const [updateMsg, setUpdateMsg] = useState<string | null>(null);

  const handleCheckUpdates = async () => {
    setUpdateBusy('checking');
    setUpdateMsg(null);
    try {
      const r = await fetch('/api/update/check');
      const d = await r.json();
      if (!r.ok) {
        setUpdateMsg(d.error || 'Ошибка проверки обновлений');
      } else {
        setUpdateInfo(d);
        setUpdateMsg(d.hasUpdate ? `Доступна версия ${d.latestVersion}` : 'У вас последняя версия');
      }
    } catch {
      setUpdateMsg('Не удалось связаться с сервером');
    } finally {
      setUpdateBusy('idle');
    }
  };

  const handleApplyUpdate = async () => {
    if (!updateInfo?.downloadUrl) return;
    setUpdateBusy('applying');
    setUpdateMsg('Скачивание и установка...');
    try {
      const r = await fetch('/api/update/apply', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          downloadUrl: updateInfo.downloadUrl,
          assetName: updateInfo.assetName,
        }),
      });
      const d = await r.json();
      if (!r.ok) {
        setUpdateMsg(d.error || 'Ошибка обновления');
        setUpdateBusy('idle');
        return;
      }
      setUpdateMsg(d.message || 'Перезапуск сервера...');
      showToast('Обновление установлено, перезапуск...');
      const timer = setInterval(async () => {
        try {
          const ping = await fetch('/api/meta/providers');
          if (ping.ok) {
            clearInterval(timer);
            window.location.reload();
          }
        } catch {
          // ждем перезапуска
        }
      }, 1500);
    } catch {
      setUpdateMsg('Ошибка запроса обновления');
      setUpdateBusy('idle');
    }
  };
  const importRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    fetch('/api/torrserver/setup-guide')
      .then((r) => r.json())
      .then((d) => setSetupGuide(d))
      .catch(() => undefined);
  }, []);

  const navItems: Array<{ id: SettingsTab; label: string; icon: React.ReactNode }> = [
    { id: 'appearance', label: 'Оформление', icon: <Palette size={15} /> },
    { id: 'system', label: 'Система', icon: <Settings size={15} /> },
    { id: 'data', label: 'Данные', icon: <HardDrive size={15} /> },
    { id: 'logs', label: 'Логи', icon: <FileSearch size={15} /> },
  ];

  const handleExportMd = () => {
    const md = generateMarkdownExport(state, state.cachedTorrents);
    downloadTextFile('animestream-history.md', md, 'text/markdown;charset=utf-8');
    showToast('Экспортировано в animestream-history.md');
  };

  const handleExportJson = () => {
    const payload = {
      version: 1,
      exportedAt: new Date().toISOString(),
      state,
    };
    downloadTextFile(
      'animestream-backup.json',
      JSON.stringify(payload, null, 2),
      'application/json;charset=utf-8'
    );
    showToast('Резервная копия сохранена');
  };

  const handleImportJson = async (file: File) => {
    try {
      const raw = await file.text();
      const parsed = JSON.parse(raw) as { version?: number; state?: AppState } | AppState;
      const candidate =
        parsed && typeof parsed === 'object' && 'state' in parsed && parsed.state
          ? parsed.state
          : (parsed as AppState);
      if (!candidate || typeof candidate !== 'object') {
        throw new Error('Файл резервной копии повреждён');
      }
      replaceState(candidate);
      addLog('info', 'Данные', `Импортирована резервная копия: ${file.name}`);
      showToast('Резервная копия успешно восстановлена');
    } catch (err) {
      showToast(`Ошибка импорта: ${getErrorMessage(err)}`, true);
    }
  };

  const filteredLogs =
    logFilter === 'all' ? logs : logs.filter((l) => l.level === logFilter);

  return (
    <div className="h-full overflow-y-auto">
      <div className="max-w-[960px] mx-auto px-6 lg:px-8 py-6 space-y-6">
        <div className="pb-4 border-b border-[var(--border-subtle)] flex flex-wrap items-center justify-between gap-4">
          <div>
            <h1 className="text-[24px] font-semibold tracking-tight text-[var(--text-primary)]">
              Настройки
            </h1>
            <p className="text-[12.5px] text-[var(--text-muted)] mt-0.5">
              Оформление, подключение TorrServer, резервные копии и журнал событий
            </p>
          </div>

          <div className="flex items-center gap-1 p-1 rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)] overflow-x-auto">
            {navItems.map((item) => (
              <button
                key={item.id}
                type="button"
                onClick={() => setTab(item.id)}
                className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-[12.5px] font-medium transition-colors whitespace-nowrap shrink-0 ${
                  tab === item.id
                    ? 'bg-[var(--surface-elevated)] text-[var(--text-primary)] border border-[var(--border-subtle)]'
                    : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
                }`}
              >
                {item.icon}
                <span>{item.label}</span>
              </button>
            ))}
          </div>
        </div>

        {/* === ОФОРМЛЕНИЕ === */}
        {tab === 'appearance' && (
          <div className="space-y-5">
            <section className="p-5 rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)] space-y-4">
              <h2 className="text-[14px] font-semibold text-[var(--text-primary)]">Тема</h2>
              <div className="grid grid-cols-3 gap-2 max-w-md">
                {([
                  ['system', 'Авто (система)'],
                  ['light', 'Светлая'],
                  ['dark', 'Тёмная'],
                ] as Array<[AppThemeMode, string]>).map(([mode, label]) => (
                  <button
                    key={mode}
                    type="button"
                    onClick={() => updateState((prev) => ({ ...prev, themeMode: mode }))}
                    className={`h-9 px-3 rounded-lg text-[12.5px] font-medium border transition-colors whitespace-nowrap ${
                      state.themeMode === mode
                        ? 'bg-[var(--torrent-accent)] border-transparent text-white'
                        : 'bg-[var(--surface-elevated)] border-[var(--border-subtle)] text-[var(--text-primary)] hover:border-[var(--border-hover)]'
                    }`}
                  >
                    {label}
                  </button>
                ))}
              </div>

              <div className="pt-3 border-t border-[var(--border-subtle)] space-y-2.5">
                {[
                  {
                    label: 'Показывать все вместе без пространств',
                    checked: state.combineWorkspaces,
                    onChange: (v: boolean) =>
                      updateState((prev) => ({ ...prev, combineWorkspaces: v })),
                  },
                  {
                    label: 'Показывать вкладку «Все» в библиотеке',
                    checked: state.showAllTab,
                    onChange: (v: boolean) => updateState((prev) => ({ ...prev, showAllTab: v })),
                  },
                  {
                    label: 'Показывать поле ручного таймкода старта',
                    checked: state.showTimecodesButton,
                    onChange: (v: boolean) =>
                      updateState((prev) => ({ ...prev, showTimecodesButton: v })),
                  },
                  {
                    label: 'Отключить анимации',
                    checked: state.disableAnimations,
                    onChange: (v: boolean) =>
                      updateState((prev) => ({ ...prev, disableAnimations: v })),
                  },
                ].map((opt) => (
                  <label
                    key={opt.label}
                    className="flex items-center justify-between gap-4 py-1 text-[13px] text-[var(--text-primary)] cursor-pointer"
                  >
                    <span>{opt.label}</span>
                    <input
                      type="checkbox"
                      checked={opt.checked}
                      onChange={(e) => opt.onChange(e.target.checked)}
                      className="w-4 h-4 accent-[var(--torrent-accent)]"
                    />
                  </label>
                ))}
              </div>
            </section>
          </div>
        )}

        {/* === СИСТЕМА === */}
        {tab === 'system' && (
          <div className="space-y-5">
            <section className="p-5 rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)] space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="flex items-center gap-2.5">
                  <Server
                    size={18}
                    className={
                      torrServerStatus.connected ? 'text-[#29B861]' : 'text-[var(--text-muted)]'
                    }
                  />
                  <div>
                    <h2 className="text-[14px] font-semibold text-[var(--text-primary)]">
                      TorrServer (потоковый просмотр в браузере)
                    </h2>
                    <p className="text-[12px] text-[var(--text-muted)]">
                      {torrServerStatus.connected
                        ? `Подключено: ${torrServerStatus.url} (${torrServerStatus.version || 'MatriX'})`
                        : torrServerStatus.error || 'Не подключено'}
                    </p>
                  </div>
                </div>

                <div className="flex items-center gap-2">
                  {torrServerStatus.binaryFound && !torrServerStatus.connected && (
                    <button
                      type="button"
                      onClick={startLocalTorrServer}
                      className="inline-flex items-center gap-1.5 h-8 px-3 rounded-lg bg-[var(--torrent-accent)] text-white text-[12px] font-medium"
                    >
                      <Play size={12} fill="currentColor" />
                      <span>Запустить</span>
                    </button>
                  )}
                  {torrServerStatus.managedPid && (
                    <button
                      type="button"
                      onClick={stopLocalTorrServer}
                      className="inline-flex items-center gap-1.5 h-8 px-3 rounded-lg bg-red-500/15 text-red-600 dark:text-red-400 text-[12px] font-medium"
                    >
                      <Square size={12} fill="currentColor" />
                      <span>Остановить</span>
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => refreshTorrServerStatus()}
                    className="inline-flex items-center gap-1.5 h-8 px-3 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[12px] font-medium text-[var(--text-primary)]"
                  >
                    <RefreshCw size={13} />
                    <span>Проверить</span>
                  </button>
                </div>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 pt-2 border-t border-[var(--border-subtle)]">
                <div>
                  <label className="block text-[12px] text-[var(--text-secondary)] mb-1">
                    Адрес локального TorrServer
                  </label>
                  <input
                    type="text"
                    value={state.torrServerUrl}
                    onChange={(e) =>
                      updateState((prev) => ({ ...prev, torrServerUrl: e.target.value }))
                    }
                    placeholder="http://127.0.0.1:18095"
                    className="w-full h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[12.5px] font-mono-tabular text-[var(--text-primary)] outline-none focus:border-[var(--torrent-accent)]"
                  />
                </div>

                <div>
                  <label className="block text-[12px] text-[var(--text-secondary)] mb-1">
                    Буфер в оперативной памяти (RAM)
                  </label>
                  <div className="flex items-center gap-1.5">
                    {RAM_OPTIONS.map((mb) => (
                      <button
                        key={mb}
                        type="button"
                        onClick={() => applyTorrServerCacheSize(mb)}
                        className={`flex-1 h-9 rounded-lg text-[12px] font-mono-tabular font-medium border transition-colors ${
                          state.cacheSizeMB === mb
                            ? 'bg-[var(--torrent-accent)] border-transparent text-white'
                            : 'bg-[var(--surface-elevated)] border-[var(--border-subtle)] text-[var(--text-primary)]'
                        }`}
                      >
                        {mb} МБ
                      </button>
                    ))}
                  </div>
                </div>
              </div>

              <div className="pt-2 space-y-2 border-t border-[var(--border-subtle)]">
                <label className="flex items-center justify-between gap-4 py-1 text-[13px] text-[var(--text-primary)] cursor-pointer">
                  <div>
                    <div>Включить Remux через ffmpeg по умолчанию</div>
                    <div className="text-[11.5px] text-[var(--text-muted)]">
                      Конвертирует аудио AC3/DTS/FLAC из MKV в AAC для воспроизведения в любом браузере
                      {torrServerStatus.ffmpegAvailable
                        ? ' (ffmpeg обнаружен в системе)'
                        : ' (ffmpeg не найден)'}
                    </div>
                  </div>
                  <input
                    type="checkbox"
                    checked={state.useFfmpegRemux}
                    onChange={(e) =>
                      updateState((prev) => ({ ...prev, useFfmpegRemux: e.target.checked }))
                    }
                    className="w-4 h-4 accent-[var(--torrent-accent)] shrink-0"
                  />
                </label>

                <label className="flex items-center justify-between gap-4 py-1 text-[13px] text-[var(--text-primary)] cursor-pointer">
                  <div>
                    <div>Лёгкий режим</div>
                    <div className="text-[11.5px] text-[var(--text-muted)]">
                      Снижает нагрузку на рендер и ограничивает тяжелые эффекты
                    </div>
                  </div>
                  <input
                    type="checkbox"
                    checked={state.lightweightMode}
                    onChange={(e) =>
                      updateState((prev) => ({ ...prev, lightweightMode: e.target.checked }))
                    }
                    className="w-4 h-4 accent-[var(--torrent-accent)] shrink-0"
                  />
                </label>
              </div>

              {setupGuide && (
                <div className="pt-3 border-t border-[var(--border-subtle)] space-y-2">
                  <div className="text-[12px] font-medium text-[var(--text-secondary)]">
                    Быстрый запуск TorrServer на вашем компьютере:
                  </div>
                  {([
                    ['macOS', setupGuide.macOS],
                    ['Windows', setupGuide.windows],
                    ['Linux', setupGuide.linux],
                  ] as const).map(([osName, cmd]) => (
                    <div
                      key={osName}
                      className="flex items-start justify-between gap-3 p-2.5 rounded-lg bg-[var(--canvas)] border border-[var(--border-subtle)] text-[11.5px] font-mono-tabular text-[var(--text-secondary)]"
                    >
                      <div className="min-w-0">
                        <div className="font-sans font-semibold text-[var(--text-primary)] mb-0.5">
                          {osName}
                        </div>
                        <pre className="whitespace-pre-wrap break-all">{cmd}</pre>
                      </div>
                      <button
                        type="button"
                        onClick={() => {
                          navigator.clipboard.writeText(cmd).catch(() => undefined);
                          showToast(`Команда для ${osName} скопирована`);
                        }}
                        className="p-1.5 rounded-md hover:bg-[var(--surface)] text-[var(--text-muted)] shrink-0"
                        title="Копировать команду"
                      >
                        <Copy size={13} />
                      </button>
                    </div>
                  ))}
                </div>
              )}
            </section>

            <section className="p-5 rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)] space-y-4">
              <h2 className="text-[14px] font-semibold text-[var(--text-primary)]">
                Каталог метаданных и поиск раздач
              </h2>
              <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
                {(['yummyanime', 'aniliberty', 'shikimori'] as MetadataProvider[]).map((prov) => {
                  const active = state.metadataProvider === prov;
                  return (
                    <button
                      key={prov}
                      type="button"
                      onClick={() => updateState((prev) => ({ ...prev, metadataProvider: prov }))}
                      className={`p-3 rounded-xl border text-left transition-colors ${
                        active
                          ? 'bg-[var(--torrent-accent)]/10 border-[var(--torrent-accent)]'
                          : 'bg-[var(--surface-elevated)] border-[var(--border-subtle)] hover:border-[var(--border-hover)]'
                      }`}
                    >
                      <div className="text-[13px] font-semibold text-[var(--text-primary)]">
                        {PROVIDER_META[prov].title}
                      </div>
                      <div className="text-[11px] text-[var(--text-muted)] mt-0.5 leading-snug">
                        {PROVIDER_META[prov].subtitle}
                      </div>
                    </button>
                  );
                })}
              </div>

              <div className="max-w-md pt-2">
                <label className="block text-[12px] text-[var(--text-secondary)] mb-1">
                  Сервер поиска раздач JacRed
                </label>
                <input
                  type="text"
                  value={state.jacredUrl}
                  onChange={(e) => updateState((prev) => ({ ...prev, jacredUrl: e.target.value }))}
                  placeholder="https://jacred.xyz"
                  className="w-full h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[12.5px] font-mono-tabular text-[var(--text-primary)] outline-none"
                />
              </div>
            </section>

            <section className="p-5 rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)] space-y-3">
              <div>
                <h2 className="text-[14px] font-semibold text-[var(--text-primary)]">
                  Обновление приложения
                </h2>
                <p className="text-[12px] text-[var(--text-muted)] mt-0.5">
                  Текущая версия: v{updateInfo?.currentVersion || '1.2.0'}. Обновление из GitHub Releases сохраняет data/state.json.
                </p>
              </div>
              {updateMsg && (
                <div className="text-[12.5px] text-[var(--text-primary)]">{updateMsg}</div>
              )}
              <div className="flex flex-wrap gap-2.5">
                <button
                  type="button"
                  onClick={handleCheckUpdates}
                  disabled={updateBusy !== 'idle'}
                  className="inline-flex items-center gap-2 h-9 px-4 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[13px] font-medium text-[var(--text-primary)] hover:border-[var(--border-hover)] disabled:opacity-60"
                >
                  <RefreshCw size={14} className={updateBusy === 'checking' ? 'animate-spin' : ''} />
                  <span>Проверить обновления</span>
                </button>
                {updateInfo?.hasUpdate && updateInfo.downloadUrl && (
                  <button
                    type="button"
                    onClick={handleApplyUpdate}
                    disabled={updateBusy !== 'idle'}
                    className="inline-flex items-center gap-2 h-9 px-4 rounded-lg bg-[var(--torrent-accent)] text-white text-[13px] font-medium hover:opacity-90 disabled:opacity-60"
                  >
                    <Download size={14} />
                    <span>Обновить до {updateInfo.latestVersion}</span>
                  </button>
                )}
              </div>
            </section>
          </div>
        )}

        {/* === ДАННЫЕ === */}
        {tab === 'data' && (
          <div className="space-y-4">
            <section className="p-5 rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)] space-y-4">
              <div>
                <h2 className="text-[14px] font-semibold text-[var(--text-primary)]">
                  Локальное хранилище data/state.json
                </h2>
                <p className="text-[12px] text-[var(--text-muted)] mt-0.5">
                  Формат совместим с резервными копиями нативного приложения macOS Savvy08/AnimeStream.
                </p>
              </div>

              <div className="flex flex-wrap gap-2.5">
                <button
                  type="button"
                  onClick={handleExportMd}
                  className="inline-flex items-center gap-2 h-9 px-4 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[13px] font-medium text-[var(--text-primary)] hover:border-[var(--border-hover)]"
                >
                  <Download size={15} />
                  <span>Экспорт истории (.md)</span>
                </button>
                <button
                  type="button"
                  onClick={handleExportJson}
                  className="inline-flex items-center gap-2 h-9 px-4 rounded-lg bg-[var(--torrent-accent)] text-white text-[13px] font-medium hover:opacity-90"
                >
                  <Download size={15} />
                  <span>Резервная копия (.json)</span>
                </button>
                <button
                  type="button"
                  onClick={() => importRef.current?.click()}
                  className="inline-flex items-center gap-2 h-9 px-4 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[13px] font-medium text-[var(--text-primary)] hover:border-[var(--border-hover)]"
                >
                  <Upload size={15} />
                  <span>Импорт (.json)</span>
                </button>
                <input
                  ref={importRef}
                  type="file"
                  accept=".json,application/json"
                  className="hidden"
                  onChange={(e) => {
                    const f = e.target.files?.[0];
                    if (f) handleImportJson(f);
                    e.target.value = '';
                  }}
                />
              </div>

              <div className="pt-4 border-t border-[var(--border-subtle)] flex flex-wrap items-center gap-2.5">
                <button
                  type="button"
                  onClick={() => {
                    replaceState(DEFAULT_APP_STATE);
                    showToast('Библиотека очищена');
                  }}
                  className="inline-flex items-center gap-1.5 h-9 px-4 rounded-lg border border-red-500/25 bg-red-500/10 text-red-600 dark:text-red-400 text-[12.5px] font-medium hover:bg-red-500/20"
                >
                  <Trash2 size={14} />
                  <span>Очистить библиотеку</span>
                </button>
              </div>
            </section>
          </div>
        )}

        {/* === ЛОГИ === */}
        {tab === 'logs' && (
          <section className="rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)] overflow-hidden">
            <div className="px-4 py-3 border-b border-[var(--border-subtle)] flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-1">
                {(['all', 'info', 'warn', 'error'] as const).map((lvl) => (
                  <button
                    key={lvl}
                    type="button"
                    onClick={() => setLogFilter(lvl)}
                    className={`px-2.5 py-1 rounded-md text-[11.5px] font-medium transition-colors ${
                      logFilter === lvl
                        ? 'bg-[var(--surface-elevated)] text-[var(--text-primary)] border border-[var(--border-subtle)]'
                        : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
                    }`}
                  >
                    {lvl === 'all' ? 'Все' : lvl}
                  </button>
                ))}
              </div>
              <div className="flex items-center gap-1.5">
                <button
                  type="button"
                  onClick={() => {
                    const text = filteredLogs
                      .map((l) => `[${l.timestamp}] [${l.level.toUpperCase()}] [${l.category}] ${l.message}`)
                      .join('\n');
                    downloadTextFile('animestream.log', text);
                  }}
                  className="h-7 px-2.5 rounded-md border border-[var(--border-subtle)] text-[11.5px] font-medium text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                >
                  Скачать .log
                </button>
                <button
                  type="button"
                  onClick={clearLogs}
                  className="h-7 px-2.5 rounded-md border border-[var(--border-subtle)] text-[11.5px] font-medium text-[var(--text-secondary)] hover:text-red-500"
                >
                  Очистить
                </button>
              </div>
            </div>

            <div className="max-h-[420px] overflow-y-auto divide-y divide-[var(--border-subtle)] font-mono-tabular text-[12px]">
              {filteredLogs.length === 0 ? (
                <div className="p-8 text-center text-[var(--text-muted)] font-sans">
                  Записей нет.
                </div>
              ) : (
                filteredLogs.map((l) => (
                  <div key={l.id} className="px-4 py-2 flex items-start gap-3">
                    <span className="text-[var(--text-muted)] shrink-0">{l.timestamp}</span>
                    <span
                      className={`shrink-0 font-semibold ${
                        l.level === 'error'
                          ? 'text-red-500'
                          : l.level === 'warn'
                            ? 'text-amber-500'
                            : 'text-[var(--torrent-accent)]'
                      }`}
                    >
                      {l.level}
                    </span>
                    <span className="text-[var(--text-secondary)] shrink-0">{l.category}</span>
                    <span className="text-[var(--text-primary)] break-words min-w-0">
                      {l.message}
                    </span>
                  </div>
                ))
              )}
            </div>
          </section>
        )}
      </div>
    </div>
  );
}
