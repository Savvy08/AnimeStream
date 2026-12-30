import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import {
  ActivePlayerSession,
  AppState,
  DEFAULT_APP_STATE,
  DetailSection,
  EpisodeStatus,
  LibraryTab,
  LogEntry,
  LogLevel,
  PlannedAnime,
  TorrentItem,
  TorrentProgress,
  TorrServerStatus,
  WatchStatus,
  YummyLibraryEntry,
} from '../types';
import { extractEpisodeNumberFromPath, extractHashFromMagnet, getErrorMessage } from '../lib/helpers';

const DEMO_TORRENT_HASHES = new Set([
  'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678',
  'b2c3d4e5f60718293a4b5c6d7e8f90123456789a',
  'c3d4e5f60718293a4b5c6d7e8f90123456789ab1',
]);
const DEMO_YUMMY_IDS = new Set([1001, 1002, 1003, 1004]);

function stripSeededDemoItems(state: AppState): AppState {
  const cachedTorrents = state.cachedTorrents.filter(
    (t) => !t.isDemo && !DEMO_TORRENT_HASHES.has(t.hash)
  );
  const yummyLibrary = state.yummyLibrary.filter((y) => !DEMO_YUMMY_IDS.has(y.id));
  const plannedAnimes = state.plannedAnimes.filter((p) => p.id !== 'plan-1004');
  const bookmarks = state.bookmarks.filter((b) => b.id !== 'bm-1');

  const progress = { ...state.progress };
  const fileDurations = { ...state.fileDurations };
  for (const h of DEMO_TORRENT_HASHES) {
    delete progress[h];
    for (const k of Object.keys(fileDurations)) {
      if (k.startsWith(`${h}:`)) delete fileDurations[k];
    }
  }

  return {
    ...state,
    cachedTorrents,
    yummyLibrary,
    plannedAnimes,
    bookmarks,
    progress,
    fileDurations,
  };
}

const LOCAL_STORAGE_KEY = 'animestream_web_state_v1';

interface ToastMessage {
  id: string;
  text: string;
  isError?: boolean;
}

interface AppContextValue {
  state: AppState;
  detail: DetailSection;
  setDetail: (section: DetailSection) => void;
  selectedTab: LibraryTab;
  setSelectedTab: (tab: LibraryTab) => void;
  sidebarQuery: string;
  setSidebarQuery: (q: string) => void;
  searchModalOpen: boolean;
  setSearchModalOpen: (open: boolean) => void;
  searchInitialMode: 'catalog' | 'torrents' | 'direct';
  openSearch: (mode?: 'catalog' | 'torrents' | 'direct') => void;
  torrServerStatus: TorrServerStatus;
  refreshTorrServerStatus: (customUrl?: string) => Promise<TorrServerStatus>;
  startLocalTorrServer: () => Promise<boolean>;
  stopLocalTorrServer: () => Promise<void>;
  applyTorrServerCacheSize: (mb: number) => Promise<boolean>;
  activePlayer: ActivePlayerSession | null;
  openInBrowserPlayer: (torrent: TorrentItem, fileId: number, startSeconds?: number) => Promise<void>;
  closePlayer: () => void;
  updateState: (updater: (prev: AppState) => AppState) => void;
  replaceState: (next: AppState) => void;
  updateTorrentProgress: (hash: string, updater: (prev: TorrentProgress) => TorrentProgress) => void;
  setTorrentStatus: (hash: string, status: WatchStatus) => void;
  toggleWatchedFile: (hash: string, fileId: number, episodeNumber?: number) => void;
  toggleWatchedEpisode: (hash: string, episode: number) => void;
  setTorrentEpisodeStatus: (
    hash: string,
    key: string,
    status: EpisodeStatus | null,
    opts?: { fileId?: number; episodeNumber?: number }
  ) => void;
  setYummyEpisodeStatus: (
    animeId: number,
    episodeNumber: number,
    status: EpisodeStatus | null,
    meta?: { title?: string; posterUrl?: string }
  ) => void;
  markAllWatched: (torrent: TorrentItem, watched: boolean) => void;
  addOrUpdateTorrent: (torrent: TorrentItem) => void;
  removeTorrent: (hash: string) => void;
  addTorrentFromMagnet: (magnet: string, title?: string, poster?: string) => Promise<TorrentItem | null>;
  addLocalVideoFiles: (files: FileList | File[]) => void;
  addPlannedAnime: (plan: PlannedAnime) => void;
  removePlannedAnime: (id: string) => void;
  addYummyEntry: (entry: YummyLibraryEntry) => void;
  updateYummyEntry: (id: number, patch: Partial<YummyLibraryEntry>) => void;
  removeYummyEntry: (id: number) => void;
  removeBookmark: (id: string) => void;
  addBookmark: (title: string, opts?: { torrentHash?: string; animeId?: number; episode?: number; timeSeconds?: number; posterUrl?: string; note?: string }) => void;
  logs: LogEntry[];
  addLog: (level: LogLevel, category: string, message: string) => void;
  clearLogs: () => void;
  toasts: ToastMessage[];
  showToast: (text: string, isError?: boolean) => void;
  dismissToast: (id: string) => void;
  hydrated: boolean;
  localFileUrls: Record<string, string>;
}

const AppContext = createContext<AppContextValue | null>(null);

function loadLocalMirror(): AppState {
  try {
    const raw = localStorage.getItem(LOCAL_STORAGE_KEY);
    if (!raw) return DEFAULT_APP_STATE;
    const parsed = JSON.parse(raw) as Partial<AppState>;
    return stripSeededDemoItems({
      ...DEFAULT_APP_STATE,
      ...parsed,
      yummyProfile: {
        ...DEFAULT_APP_STATE.yummyProfile,
        ...(parsed.yummyProfile || {}),
      },
    });
  } catch {
    return DEFAULT_APP_STATE;
  }
}

export function AppProvider({ children }: { children: React.ReactNode }) {
  const [state, setState] = useState<AppState>(() => loadLocalMirror());
  const [hydrated, setHydrated] = useState(false);
  const [detail, setDetail] = useState<DetailSection>({ type: 'home' });
  const [selectedTab, setSelectedTab] = useState<LibraryTab>('watching');
  const [sidebarQuery, setSidebarQuery] = useState('');
  const [searchModalOpen, setSearchModalOpen] = useState(false);
  const [searchInitialMode, setSearchInitialMode] = useState<'catalog' | 'torrents' | 'direct'>('torrents');
  const [activePlayer, setActivePlayer] = useState<ActivePlayerSession | null>(null);
  const [localFileUrls, setLocalFileUrls] = useState<Record<string, string>>({});
  const [logs, setLogs] = useState<LogEntry[]>([
    {
      id: 'boot-1',
      timestamp: new Date().toLocaleTimeString('ru-RU'),
      level: 'info',
      category: 'Система',
      message: 'AnimeStream Web запущен (встроенный браузерный плеер + мост TorrServer).',
    },
  ]);
  const [toasts, setToasts] = useState<ToastMessage[]>([]);
  const [torrServerStatus, setTorrServerStatus] = useState<TorrServerStatus>({
    connected: false,
    url: 'http://127.0.0.1:18095',
    checkedAt: new Date().toISOString(),
  });

  const saveTimerRef = useRef<number | null>(null);
  const mountedRef = useRef(true);

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
    };
  }, []);

  const addLog = useCallback((level: LogLevel, category: string, message: string) => {
    const entry: LogEntry = {
      id: `${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      timestamp: new Date().toLocaleTimeString('ru-RU'),
      level,
      category,
      message,
    };
    setLogs((prev) => [entry, ...prev].slice(0, 300));
  }, []);

  const showToast = useCallback((text: string, isError = false) => {
    const id = `${Date.now()}-${Math.random().toString(36).slice(2, 6)}`;
    setToasts((prev) => [...prev.slice(-3), { id, text, isError }]);
    window.setTimeout(() => {
      setToasts((prev) => prev.filter((t) => t.id !== id));
    }, 3600);
  }, []);

  const dismissToast = useCallback((id: string) => {
    setToasts((prev) => prev.filter((t) => t.id !== id));
  }, []);

  // Загрузка state.json с локального сервера
  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        const res = await fetch('/api/state');
        if (!res.ok) return;
        const data = (await res.json()) as { exists: boolean; state: Partial<AppState> | null };
        if (!cancelled && data.exists && data.state) {
          const merged = stripSeededDemoItems({
            ...DEFAULT_APP_STATE,
            ...data.state,
            yummyProfile: {
              ...DEFAULT_APP_STATE.yummyProfile,
              ...(data.state.yummyProfile || {}),
            },
          });
          setState(merged);
          localStorage.setItem(LOCAL_STORAGE_KEY, JSON.stringify(merged));
          addLog('info', 'Хранилище', 'Состояние загружено из локального data/state.json.');
        } else if (!cancelled) {
          await fetch('/api/state', {
            method: 'PUT',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(DEFAULT_APP_STATE),
          }).catch(() => undefined);
          addLog('info', 'Хранилище', 'Инициализирован чистый файл data/state.json.');
        }
      } catch {
        addLog('warn', 'Хранилище', 'Используется резервная копия localStorage.');
      } finally {
        if (!cancelled) setHydrated(true);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [addLog]);

  // Автосохранение в localStorage + data/state.json с дебаунсом
  const persistState = useCallback((next: AppState) => {
    try {
      localStorage.setItem(LOCAL_STORAGE_KEY, JSON.stringify(next));
    } catch {
      // квота хранилища
    }
    if (saveTimerRef.current) window.clearTimeout(saveTimerRef.current);
    saveTimerRef.current = window.setTimeout(() => {
      fetch('/api/state', {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(next),
      }).catch(() => undefined);
    }, 350);
  }, []);

  const updateState = useCallback(
    (updater: (prev: AppState) => AppState) => {
      setState((prev) => {
        const next = updater(prev);
        persistState(next);
        return next;
      });
    },
    [persistState]
  );

  const replaceState = useCallback(
    (next: AppState) => {
      const merged: AppState = {
        ...DEFAULT_APP_STATE,
        ...next,
        yummyProfile: {
          ...DEFAULT_APP_STATE.yummyProfile,
          ...(next.yummyProfile || {}),
        },
      };
      setState(merged);
      persistState(merged);
    },
    [persistState]
  );

  // Синхронизация светлой / темной / системной темы на <html>
  useEffect(() => {
    const root = document.documentElement;
    const apply = () => {
      const prefersDark = window.matchMedia('(prefers-color-scheme: dark)').matches;
      const shouldDark =
        state.themeMode === 'dark' || (state.themeMode === 'system' && prefersDark);
      root.classList.toggle('dark', shouldDark);
    };
    apply();
    if (state.themeMode === 'system') {
      const mql = window.matchMedia('(prefers-color-scheme: dark)');
      mql.addEventListener('change', apply);
      return () => mql.removeEventListener('change', apply);
    }
  }, [state.themeMode]);

  // Отключение анимаций
  useEffect(() => {
    document.documentElement.classList.toggle('no-animations', state.disableAnimations);
  }, [state.disableAnimations]);

  // Проверка TorrServer
  const refreshTorrServerStatus = useCallback(
    async (customUrl?: string): Promise<TorrServerStatus> => {
      const target = customUrl || state.torrServerUrl;
      try {
        const res = await fetch(
          `/api/torrserver/status?url=${encodeURIComponent(target)}`
        );
        const data = (await res.json()) as TorrServerStatus;
        if (mountedRef.current) {
          setTorrServerStatus(data);
        }
        return data;
      } catch (err) {
        const fallback: TorrServerStatus = {
          connected: false,
          url: target,
          error: getErrorMessage(err),
          checkedAt: new Date().toISOString(),
        };
        if (mountedRef.current) setTorrServerStatus(fallback);
        return fallback;
      }
    },
    [state.torrServerUrl]
  );

  useEffect(() => {
    refreshTorrServerStatus();
  }, [refreshTorrServerStatus]);

  const startLocalTorrServer = useCallback(async () => {
    try {
      let port = 18095;
      try {
        const parsed = new URL(state.torrServerUrl);
        if (parsed.port) port = Number(parsed.port);
      } catch {
        // default
      }
      const res = await fetch('/api/torrserver/start', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ port }),
      });
      const data = (await res.json()) as { ok?: boolean; url?: string; error?: string };
      if (!res.ok || !data.ok) {
        addLog('error', 'TorrServer', data.error || 'Не удалось запустить TorrServer');
        showToast(data.error || 'Бинарник TorrServer не найден', true);
        return false;
      }
      addLog('info', 'TorrServer', `Запущен локальный процесс TorrServer (${data.url}).`);
      showToast('TorrServer запускается…');
      await new Promise((r) => setTimeout(r, 900));
      const status = await refreshTorrServerStatus(data.url);
      if (status.connected && data.url && data.url !== state.torrServerUrl) {
        updateState((prev) => ({ ...prev, torrServerUrl: data.url! }));
      }
      return status.connected;
    } catch (err) {
      showToast(getErrorMessage(err), true);
      return false;
    }
  }, [state.torrServerUrl, addLog, showToast, refreshTorrServerStatus, updateState]);

  const stopLocalTorrServer = useCallback(async () => {
    await fetch('/api/torrserver/stop', { method: 'POST' }).catch(() => undefined);
    addLog('info', 'TorrServer', 'Управляемый процесс TorrServer остановлен.');
    showToast('TorrServer остановлен');
    await refreshTorrServerStatus();
  }, [addLog, showToast, refreshTorrServerStatus]);

  const applyTorrServerCacheSize = useCallback(
    async (mb: number) => {
      updateState((prev) => ({ ...prev, cacheSizeMB: mb }));
      try {
        const res = await fetch('/api/torrserver/settings', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ url: torrServerStatus.url || state.torrServerUrl, cacheSizeMB: mb }),
        });
        if (!res.ok) {
          addLog('warn', 'TorrServer', `Размер буфера ${mb} МБ сохранён (применится при подключении).`);
          return false;
        }
        addLog('info', 'TorrServer', `Буфер RAM установлен: ${mb} МБ.`);
        showToast(`Буфер TorrServer: ${mb} МБ`);
        return true;
      } catch {
        return false;
      }
    },
    [state.torrServerUrl, torrServerStatus.url, updateState, addLog, showToast]
  );

  const openSearch = useCallback((mode: 'catalog' | 'torrents' | 'direct' = 'torrents') => {
    setSearchInitialMode(mode);
    setSearchModalOpen(true);
  }, []);

  const updateTorrentProgress = useCallback(
    (hash: string, updater: (prev: TorrentProgress) => TorrentProgress) => {
      updateState((prev) => {
        const current: TorrentProgress = prev.progress[hash] ?? {
          status: 'watching',
          watchedFileIds: [],
          watchedEpisodes: [],
          updatedAt: new Date().toISOString(),
        };
        const updated = {
          ...updater(current),
          updatedAt: new Date().toISOString(),
        };
        return {
          ...prev,
          progress: {
            ...prev.progress,
            [hash]: updated,
          },
        };
      });
    },
    [updateState]
  );

  const setTorrentStatus = useCallback(
    (hash: string, status: WatchStatus) => {
      updateTorrentProgress(hash, (prev) => ({ ...prev, status }));
      showToast('Статус обновлён');
    },
    [updateTorrentProgress, showToast]
  );

  const toggleWatchedFile = useCallback(
    (hash: string, fileId: number, episodeNumber?: number) => {
      updateTorrentProgress(hash, (prev) => {
        const exists = prev.watchedFileIds.includes(fileId);
        const watchedFileIds = exists
          ? prev.watchedFileIds.filter((id) => id !== fileId)
          : [...prev.watchedFileIds, fileId];
        const watchedEpisodes =
          episodeNumber !== undefined
            ? exists
              ? prev.watchedEpisodes.filter((e) => e !== episodeNumber)
              : Array.from(new Set([...prev.watchedEpisodes, episodeNumber]))
            : prev.watchedEpisodes;
        const episodeStatuses = { ...(prev.episodeStatuses || {}) };
        const key = String(fileId);
        if (exists) {
          delete episodeStatuses[key];
        } else {
          episodeStatuses[key] = 'completed';
        }
        return { ...prev, watchedFileIds, watchedEpisodes, episodeStatuses };
      });
    },
    [updateTorrentProgress]
  );

  const toggleWatchedEpisode = useCallback(
    (hash: string, episode: number) => {
      updateTorrentProgress(hash, (prev) => {
        const exists = prev.watchedEpisodes.includes(episode);
        const watchedEpisodes = exists
          ? prev.watchedEpisodes.filter((e) => e !== episode)
          : [...prev.watchedEpisodes, episode].sort((a, b) => a - b);
        const episodeStatuses = { ...(prev.episodeStatuses || {}) };
        const key = `ep:${episode}`;
        if (exists) {
          delete episodeStatuses[key];
        } else {
          episodeStatuses[key] = 'completed';
        }
        return { ...prev, watchedEpisodes, episodeStatuses };
      });
    },
    [updateTorrentProgress]
  );

  const setTorrentEpisodeStatus = useCallback(
    (
      hash: string,
      key: string,
      status: EpisodeStatus | null,
      opts?: { fileId?: number; episodeNumber?: number }
    ) => {
      updateTorrentProgress(hash, (prev) => {
        const episodeStatuses = { ...(prev.episodeStatuses || {}) };
        if (status === null) {
          delete episodeStatuses[key];
        } else {
          episodeStatuses[key] = status;
        }
        let watchedFileIds = [...prev.watchedFileIds];
        let watchedEpisodes = [...prev.watchedEpisodes];

        if (opts?.fileId !== undefined) {
          watchedFileIds = watchedFileIds.filter((id) => id !== opts.fileId);
          if (status === 'completed') watchedFileIds.push(opts.fileId);
        }
        if (opts?.episodeNumber !== undefined) {
          watchedEpisodes = watchedEpisodes.filter((e) => e !== opts.episodeNumber);
          if (status === 'completed') {
            watchedEpisodes.push(opts.episodeNumber);
            watchedEpisodes.sort((a, b) => a - b);
          }
        }
        return { ...prev, episodeStatuses, watchedFileIds, watchedEpisodes };
      });
    },
    [updateTorrentProgress]
  );

  const setYummyEpisodeStatus = useCallback(
    (
      animeId: number,
      episodeNumber: number,
      status: EpisodeStatus | null,
      meta?: { title?: string; posterUrl?: string }
    ) => {
      updateState((prev) => {
        const exists = prev.yummyLibrary.some((y) => y.id === animeId);
        const applyToEntry = (entry: YummyLibraryEntry): YummyLibraryEntry => {
          const episodeStatuses = { ...(entry.episodeStatuses || {}) };
          if (status === null) {
            delete episodeStatuses[episodeNumber];
          } else {
            episodeStatuses[episodeNumber] = status;
          }
          const completedCount = Object.values(episodeStatuses).filter(
            (s) => s === 'completed'
          ).length;
          return {
            ...entry,
            episodeStatuses,
            episodesWatched: completedCount,
            updatedAt: new Date().toISOString(),
          };
        };

        if (exists) {
          return {
            ...prev,
            yummyLibrary: prev.yummyLibrary.map((y) => (y.id === animeId ? applyToEntry(y) : y)),
          };
        }
        const created = applyToEntry({
          id: animeId,
          title: meta?.title || `Аниме #${animeId}`,
          posterUrl: meta?.posterUrl,
          status: 'watching',
          updatedAt: new Date().toISOString(),
        });
        return { ...prev, yummyLibrary: [created, ...prev.yummyLibrary] };
      });
    },
    [updateState]
  );

  const markAllWatched = useCallback(
    (torrent: TorrentItem, watched: boolean) => {
      updateTorrentProgress(torrent.hash, (prev) => {
        if (!watched) {
          return {
            ...prev,
            watchedFileIds: [],
            watchedEpisodes: [],
            episodeStatuses: {},
            status: 'watching',
          };
        }
        const allIds = torrent.fileStats.map((f) => f.id);
        const allEps = torrent.fileStats.map((f, idx) => f.episodeNumber ?? idx + 1);
        const episodeStatuses: Record<string, EpisodeStatus> = {};
        for (const f of torrent.fileStats) episodeStatuses[String(f.id)] = 'completed';
        if (prev.customEpisodeCount) {
          for (let i = 1; i <= prev.customEpisodeCount; i++) {
            episodeStatuses[`ep:${i}`] = 'completed';
          }
        }
        return {
          ...prev,
          watchedFileIds: allIds,
          watchedEpisodes: prev.customEpisodeCount
            ? Array.from({ length: prev.customEpisodeCount }, (_, i) => i + 1)
            : allEps,
          episodeStatuses,
          status: 'completed',
        };
      });
      showToast(watched ? 'Все серии отмечены просмотренными' : 'Отметки сброшены');
    },
    [updateTorrentProgress, showToast]
  );

  const addOrUpdateTorrent = useCallback(
    (torrent: TorrentItem) => {
      updateState((prev) => {
        const exists = prev.cachedTorrents.some((t) => t.hash === torrent.hash);
        const cachedTorrents = exists
          ? prev.cachedTorrents.map((t) => (t.hash === torrent.hash ? { ...t, ...torrent } : t))
          : [torrent, ...prev.cachedTorrents];
        const progress = prev.progress[torrent.hash]
          ? prev.progress
          : {
              ...prev.progress,
              [torrent.hash]: {
                status: 'watching' as WatchStatus,
                watchedFileIds: [],
                watchedEpisodes: [],
                lastEpisode: 1,
                lastFileId: torrent.fileStats[0]?.id ?? 1,
                updatedAt: new Date().toISOString(),
              },
            };
        return { ...prev, cachedTorrents, progress };
      });
    },
    [updateState]
  );

  const removeTorrent = useCallback(
    (hash: string) => {
      updateState((prev) => ({
        ...prev,
        cachedTorrents: prev.cachedTorrents.filter((t) => t.hash !== hash),
      }));
      if (detail.type === 'torrent' && detail.hash === hash) {
        setDetail({ type: 'home' });
      }
      if (torrServerStatus.connected) {
        fetch('/api/torrserver/torrents', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            url: torrServerStatus.url,
            payload: { action: 'rem', hash },
          }),
        }).catch(() => undefined);
      }
      showToast('Раздача удалена из библиотеки');
    },
    [updateState, detail, torrServerStatus, showToast]
  );

  const addTorrentFromMagnet = useCallback(
    async (magnet: string, title?: string, poster?: string): Promise<TorrentItem | null> => {
      const hash = extractHashFromMagnet(magnet);
      if (!hash) {
        showToast('Не удалось распознать hash в magnet-ссылке', true);
        return null;
      }

      let serverFiles: TorrentItem['fileStats'] = [];
      let resolvedTitle = title?.trim() || `Раздача ${hash.slice(0, 8)}`;
      let statString = 'Ожидает подключения TorrServer';

      // Если TorrServer подключен — сразу регистрируем magnet в нём
      if (torrServerStatus.connected) {
        try {
          const res = await fetch('/api/torrserver/torrents', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              url: torrServerStatus.url,
              payload: {
                action: 'add',
                link: magnet,
                title: resolvedTitle,
                poster: poster || '',
                save_to_db: true,
              },
            }),
          });
          const json = (await res.json()) as { ok?: boolean; data?: any };
          if (json.ok && json.data) {
            resolvedTitle = json.data.title || resolvedTitle;
            statString = json.data.stat_string || 'Подключено к TorrServer';
            const rawStats = Array.isArray(json.data.file_stats) ? json.data.file_stats : [];
            serverFiles = rawStats
              .filter((f: any) => /\.(mkv|mp4|webm|avi|mov|m4v|ts)$/i.test(String(f.path || '')))
              .map((f: any, idx: number) => ({
                id: Number(f.id ?? idx + 1),
                path: String(f.path || `episode_${idx + 1}.mkv`),
                length: Number(f.length || 0),
                episodeNumber: extractEpisodeNumberFromPath(String(f.path || ''), idx),
              }));
            addLog('info', 'TorrServer', `Раздача «${resolvedTitle}» добавлена в TorrServer.`);
          }
        } catch (err) {
          addLog('warn', 'TorrServer', `Не удалось добавить magnet в TorrServer: ${getErrorMessage(err)}`);
        }
      }

      const item: TorrentItem = {
        hash,
        title: resolvedTitle,
        poster,
        torrentSize: serverFiles.reduce((acc, f) => acc + f.length, 0),
        statString,
        timestamp: Math.floor(Date.now() / 1000),
        sourceLabel: torrServerStatus.connected ? 'TorrServer' : 'Magnet',
        fileStats:
          serverFiles.length > 0
            ? serverFiles
            : [{ id: 1, path: `${resolvedTitle}.mkv`, length: 0, episodeNumber: 1 }],
      };

      addOrUpdateTorrent(item);
      setDetail({ type: 'torrent', hash: item.hash });
      updateState((prev) => ({ ...prev, activeWorkspace: 'torrents' }));
      showToast(
        torrServerStatus.connected
          ? 'Раздача добавлена в TorrServer'
          : 'Раздача добавлена — подключите TorrServer для просмотра'
      );
      return item;
    },
    [torrServerStatus, addOrUpdateTorrent, addLog, showToast, updateState]
  );

  const addLocalVideoFiles = useCallback(
    (files: FileList | File[]) => {
      const list = Array.from(files).filter(
        (f) => f.type.startsWith('video/') || /\.(mp4|mkv|webm|mov|m4v|m3u8)$/i.test(f.name)
      );
      if (list.length === 0) {
        showToast('Не найдено подходящих видеофайлов (.mp4, .mkv, .webm, .mov)', true);
        return;
      }

      const hash = `local-${Date.now().toString(36)}`;
      const newUrls: Record<string, string> = {};
      const fileStats: TorrentItem['fileStats'] = list.map((f, idx) => {
        const id = idx + 1;
        const objectUrl = URL.createObjectURL(f);
        newUrls[`${hash}:${id}`] = objectUrl;
        return {
          id,
          path: f.name,
          length: f.size,
          episodeNumber: extractEpisodeNumberFromPath(f.name, idx),
          directUrl: objectUrl,
        };
      });

      setLocalFileUrls((prev) => ({ ...prev, ...newUrls }));

      const baseTitle =
        list.length === 1
          ? list[0].name.replace(/\.[^.]+$/, '')
          : `${list[0].name.replace(/\.[^.]+$/, '')} (${list.length} ф.)`;

      const item: TorrentItem = {
        hash,
        title: baseTitle,
        torrentSize: list.reduce((acc, f) => acc + f.size, 0),
        statString: 'Локальные файлы (сессия браузера)',
        timestamp: Math.floor(Date.now() / 1000),
        sourceLabel: 'Локальный файл',
        isLocalFile: true,
        fileStats,
      };

      addOrUpdateTorrent(item);
      setDetail({ type: 'torrent', hash });
      updateState((prev) => ({ ...prev, activeWorkspace: 'torrents' }));
      addLog('info', 'Плеер', `Добавлено локальных файлов: ${list.length}`);
      showToast(`Добавлено в библиотеку: ${list.length} ф.`);
    },
    [addOrUpdateTorrent, addLog, showToast, updateState]
  );

  // Главная функция запуска просмотра ИСКЛЮЧИТЕЛЬНО в браузере (TorrServer Range-прокси / локальный файл / прямой URL)
  const openInBrowserPlayer = useCallback(
    async (torrent: TorrentItem, fileId: number, startSeconds = 0) => {
      const file =
        torrent.fileStats.find((f) => f.id === fileId) ?? torrent.fileStats[0];
      if (!file) return;

      const prog = state.progress[torrent.hash];
      const epNum = file.episodeNumber ?? (torrent.fileStats.indexOf(file) + 1);
      const duration = state.fileDurations[`${torrent.hash}:${file.id}`];
      const isCombined =
        Boolean(prog?.customEpisodeCount && prog.customEpisodeCount > 1) ||
        /склейк|combined|ep\d+-\d+/i.test(file.path) ||
        Boolean(duration && duration > 3900);

      // 1. Локальный файл или прямой URL
      const sessionLocalUrl = localFileUrls[`${torrent.hash}:${file.id}`] || file.directUrl;
      if (sessionLocalUrl) {
        setActivePlayer({
          title: torrent.title,
          subtitle: file.path.split('/').pop() || `Серия ${epNum}`,
          torrentHash: torrent.hash,
          fileId: file.id,
          filePath: file.path,
          fileLength: file.length,
          episodeNumber: epNum,
          startSeconds,
          streamUrl: sessionLocalUrl,
          isCombinedFile: isCombined,
          combinedEpisodeMinutes: prog?.episodeLengthMinutes || 24,
          combinedTotalEpisodes: prog?.customEpisodeCount || 6,
          useRemux: false,
          isDirectOrLocal: true,
        });
        updateTorrentProgress(torrent.hash, (prev) => ({
          ...prev,
          lastFileId: file.id,
          lastEpisode: epNum,
        }));
        return;
      }

      // 2. Поток через серверный Range-прокси к TorrServer
      const activeServer = torrServerStatus.url || state.torrServerUrl;
      const magnet = `magnet:?xt=urn:btih:${torrent.hash}`;
      const streamUrl = `/api/torrserver/stream?server=${encodeURIComponent(activeServer)}&link=${encodeURIComponent(torrent.hash)}&index=${file.id}&remux=${state.useFfmpegRemux ? '1' : '0'}`;
      const rawTorrServerUrl = `${activeServer}/stream?link=${encodeURIComponent(torrent.hash)}&index=${file.id}&play=1`;

      setActivePlayer({
        title: torrent.title,
        subtitle: file.path.split('/').pop() || `Серия ${epNum}`,
        torrentHash: torrent.hash,
        fileId: file.id,
        filePath: file.path,
        fileLength: file.length,
        episodeNumber: epNum,
        startSeconds,
        streamUrl,
        rawTorrServerUrl,
        magnetUrl: magnet,
        isCombinedFile: isCombined,
        combinedEpisodeMinutes: prog?.episodeLengthMinutes || 24,
        combinedTotalEpisodes: prog?.customEpisodeCount || 6,
        useRemux: state.useFfmpegRemux,
        isDirectOrLocal: false,
        isDemoStream: Boolean(torrent.isDemo && !torrServerStatus.connected),
      });

      updateTorrentProgress(torrent.hash, (prev) => ({
        ...prev,
        lastFileId: file.id,
        lastEpisode: epNum,
      }));
      addLog(
        'info',
        'Плеер',
        `Открытие в браузере через TorrServer: ${file.path} (индекс ${file.id})`
      );
    },
    [state, localFileUrls, torrServerStatus, updateTorrentProgress, addLog]
  );

  const closePlayer = useCallback(() => setActivePlayer(null), []);

  const addPlannedAnime = useCallback(
    (plan: PlannedAnime) => {
      updateState((prev) => ({
        ...prev,
        plannedAnimes: prev.plannedAnimes.some((p) => p.id === plan.id)
          ? prev.plannedAnimes
          : [plan, ...prev.plannedAnimes],
      }));
      showToast(`«${plan.title}» добавлено в планы`);
    },
    [updateState, showToast]
  );

  const removePlannedAnime = useCallback(
    (id: string) => {
      updateState((prev) => ({
        ...prev,
        plannedAnimes: prev.plannedAnimes.filter((p) => p.id !== id),
      }));
    },
    [updateState]
  );

  const addYummyEntry = useCallback(
    (entry: YummyLibraryEntry) => {
      updateState((prev) => {
        const exists = prev.yummyLibrary.some((y) => y.id === entry.id);
        return {
          ...prev,
          yummyLibrary: exists
            ? prev.yummyLibrary.map((y) => (y.id === entry.id ? { ...y, ...entry } : y))
            : [entry, ...prev.yummyLibrary],
        };
      });
      showToast(`«${entry.title}» сохранено в YummyAnime`);
    },
    [updateState, showToast]
  );

  const updateYummyEntry = useCallback(
    (id: number, patch: Partial<YummyLibraryEntry>) => {
      updateState((prev) => ({
        ...prev,
        yummyLibrary: prev.yummyLibrary.map((y) =>
          y.id === id ? { ...y, ...patch, updatedAt: new Date().toISOString() } : y
        ),
      }));
    },
    [updateState]
  );

  const removeYummyEntry = useCallback(
    (id: number) => {
      updateState((prev) => ({
        ...prev,
        yummyLibrary: prev.yummyLibrary.filter((y) => y.id !== id),
      }));
      if (detail.type === 'online' && detail.animeId === id) {
        setDetail({ type: 'home' });
      }
      showToast('Тайтл удалён из списка YummyAnime');
    },
    [updateState, detail, showToast]
  );

  const addBookmark = useCallback(
    (
      title: string,
      opts?: {
        torrentHash?: string;
        animeId?: number;
        episode?: number;
        timeSeconds?: number;
        posterUrl?: string;
        note?: string;
      }
    ) => {
      updateState((prev) => ({
        ...prev,
        bookmarks: [
          {
            id: `bm-${Date.now()}`,
            title,
            createdAt: new Date().toISOString(),
            ...opts,
          },
          ...prev.bookmarks,
        ],
      }));
      showToast('Закладка сохранена');
    },
    [updateState, showToast]
  );

  const removeBookmark = useCallback(
    (id: string) => {
      updateState((prev) => ({
        ...prev,
        bookmarks: prev.bookmarks.filter((b) => b.id !== id),
      }));
    },
    [updateState]
  );

  const clearLogs = useCallback(() => setLogs([]), []);

  const value = useMemo<AppContextValue>(
    () => ({
      state,
      detail,
      setDetail,
      selectedTab,
      setSelectedTab,
      sidebarQuery,
      setSidebarQuery,
      searchModalOpen,
      setSearchModalOpen,
      searchInitialMode,
      openSearch,
      torrServerStatus,
      refreshTorrServerStatus,
      startLocalTorrServer,
      stopLocalTorrServer,
      applyTorrServerCacheSize,
      activePlayer,
      openInBrowserPlayer,
      closePlayer,
      updateState,
      replaceState,
      updateTorrentProgress,
      setTorrentStatus,
      toggleWatchedFile,
      toggleWatchedEpisode,
      setTorrentEpisodeStatus,
      setYummyEpisodeStatus,
      markAllWatched,
      addOrUpdateTorrent,
      removeTorrent,
      addTorrentFromMagnet,
      addLocalVideoFiles,
      addPlannedAnime,
      removePlannedAnime,
      addYummyEntry,
      updateYummyEntry,
      removeYummyEntry,
      removeBookmark,
      addBookmark,
      logs,
      addLog,
      clearLogs,
      toasts,
      showToast,
      dismissToast,
      hydrated,
      localFileUrls,
    }),
    [
      state,
      detail,
      selectedTab,
      sidebarQuery,
      searchModalOpen,
      searchInitialMode,
      openSearch,
      torrServerStatus,
      refreshTorrServerStatus,
      startLocalTorrServer,
      stopLocalTorrServer,
      applyTorrServerCacheSize,
      activePlayer,
      openInBrowserPlayer,
      closePlayer,
      updateState,
      replaceState,
      updateTorrentProgress,
      setTorrentStatus,
      toggleWatchedFile,
      toggleWatchedEpisode,
      setTorrentEpisodeStatus,
      setYummyEpisodeStatus,
      markAllWatched,
      addOrUpdateTorrent,
      removeTorrent,
      addTorrentFromMagnet,
      addLocalVideoFiles,
      addPlannedAnime,
      removePlannedAnime,
      addYummyEntry,
      updateYummyEntry,
      removeYummyEntry,
      removeBookmark,
      addBookmark,
      logs,
      addLog,
      clearLogs,
      toasts,
      showToast,
      dismissToast,
      hydrated,
      localFileUrls,
    ]
  );

  return <AppContext.Provider value={value}>{children}</AppContext.Provider>;
}

export function useApp(): AppContextValue {
  const ctx = useContext(AppContext);
  if (!ctx) throw new Error('useApp должен вызываться внутри AppProvider');
  return ctx;
}
