import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import Hls from 'hls.js';
import {
  X,
  Play,
  Pause,
  Volume2,
  VolumeX,
  Maximize,
  Minimize,
  PictureInPicture2,
  SkipBack,
  SkipForward,
  RotateCcw,
  RotateCw,
  Server,
  Upload,
  Wand2,
  AlertCircle,
  Bookmark,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { formatTime } from '../lib/helpers';
import { ExternalPlayerMenu } from './ExternalPlayerMenu';

const SPEEDS = [0.75, 1, 1.25, 1.5, 2];

export function BrowserTorrServerPlayer() {
  const {
    activePlayer,
    closePlayer,
    state,
    updateState,
    torrServerStatus,
    startLocalTorrServer,
    refreshTorrServerStatus,
    updateTorrentProgress,
    addLocalVideoFiles,
    addBookmark,
    showToast,
    addLog,
  } = useApp();

  const videoRef = useRef<HTMLVideoElement | null>(null);
  const containerRef = useRef<HTMLDivElement | null>(null);
  const lastSavedRef = useRef<number>(0);

  const [playing, setPlaying] = useState(false);
  const [currentTime, setCurrentTime] = useState(0);
  const [duration, setDuration] = useState(0);
  const [bufferedEnd, setBufferedEnd] = useState(0);
  const [volume, setVolume] = useState(1);
  const [muted, setMuted] = useState(false);
  const [playbackRate, setPlaybackRate] = useState(1);
  const [isFullscreen, setIsFullscreen] = useState(false);
  const [controlsVisible, setControlsVisible] = useState(true);
  const [buffering, setBuffering] = useState(false);
  const [streamError, setStreamError] = useState<string | null>(null);
  const [remuxEnabled, setRemuxEnabled] = useState(false);
  const [setupGuide, setSetupGuide] = useState<{
    macOS: string;
    windows: string;
    linux: string;
  } | null>(null);

  const hideTimerRef = useRef<number | null>(null);

  useEffect(() => {
    if (!activePlayer) return;
    setRemuxEnabled(activePlayer.useRemux);
    setStreamError(null);
    setCurrentTime(activePlayer.startSeconds || 0);
    setDuration(0);
    setBufferedEnd(0);
  }, [activePlayer]);

  // Загружаем краткую инструкцию по TorrServer для macOS/Windows/Linux
  useEffect(() => {
    if (!activePlayer || torrServerStatus.connected || activePlayer.isDirectOrLocal) return;
    fetch('/api/torrserver/setup-guide')
      .then((r) => r.json())
      .then((d) => setSetupGuide(d))
      .catch(() => undefined);
  }, [activePlayer, torrServerStatus.connected]);

  const effectiveStreamUrl = useMemo(() => {
    if (!activePlayer) return '';
    if (activePlayer.isDirectOrLocal) return activePlayer.streamUrl;
    const base = new URL(activePlayer.streamUrl, window.location.origin);
    base.searchParams.set('remux', remuxEnabled ? '1' : '0');
    return `${base.pathname}${base.search}`;
  }, [activePlayer, remuxEnabled]);

  const currentTorrent = useMemo(
    () =>
      activePlayer
        ? state.cachedTorrents.find((t) => t.hash === activePlayer.torrentHash) ?? null
        : null,
    [activePlayer, state.cachedTorrents]
  );

  // Подключение видеопотока (HLS через hls.js либо прямой HTTP Range-поток TorrServer)
  useEffect(() => {
    if (!activePlayer || activePlayer.isDemoStream) return;
    const video = videoRef.current;
    if (!video) return;

    setStreamError(null);
    setBuffering(true);
    let hls: Hls | null = null;

    const isHls = /\.m3u8(\?|$)/i.test(effectiveStreamUrl);
    if (isHls && Hls.isSupported()) {
      hls = new Hls({ enableWorker: true });
      hls.loadSource(effectiveStreamUrl);
      hls.attachMedia(video);
      hls.on(Hls.Events.MANIFEST_PARSED, () => {
        if (activePlayer.startSeconds > 0) {
          video.currentTime = activePlayer.startSeconds;
        }
        video.play().catch(() => undefined);
      });
      hls.on(Hls.Events.ERROR, (_e, data) => {
        if (data.fatal) {
          setStreamError('Не удалось воспроизвести HLS-поток.');
          setBuffering(false);
        }
      });
    } else {
      video.src = effectiveStreamUrl;
      const onLoaded = () => {
        if (activePlayer.startSeconds > 0 && Number.isFinite(video.duration)) {
          video.currentTime = Math.min(activePlayer.startSeconds, Math.max(0, video.duration - 2));
        }
        video.play().catch(() => undefined);
      };
      video.addEventListener('loadedmetadata', onLoaded, { once: true });
    }

    return () => {
      if (hls) hls.destroy();
    };
  }, [activePlayer, effectiveStreamUrl]);

  // Автосохранение позиции каждые 5 секунд (аналог MpvIPCClient)
  const persistProgress = useCallback(
    (timeSec: number, durSec: number) => {
      if (!activePlayer) return;
      const epLenSec = activePlayer.combinedEpisodeMinutes * 60;
      const computedEp = activePlayer.isCombinedFile
        ? Math.min(
            activePlayer.combinedTotalEpisodes,
            Math.floor(timeSec / epLenSec) + 1
          )
        : activePlayer.episodeNumber;

      updateTorrentProgress(activePlayer.torrentHash, (prev) => {
        const nextWatchedFiles = new Set(prev.watchedFileIds);
        const nextWatchedEps = new Set(prev.watchedEpisodes);

        if (activePlayer.isCombinedFile) {
          const completedCount = Math.floor((timeSec + epLenSec * 0.15) / epLenSec);
          for (let i = 1; i <= Math.min(activePlayer.combinedTotalEpisodes, completedCount); i++) {
            nextWatchedEps.add(i);
          }
        } else if (durSec > 0 && timeSec / durSec >= 0.85) {
          nextWatchedFiles.add(activePlayer.fileId);
          nextWatchedEps.add(activePlayer.episodeNumber);
        }

        return {
          ...prev,
          lastFileId: activePlayer.fileId,
          lastEpisode: computedEp,
          lastPositionSeconds: Math.floor(timeSec),
          watchedFileIds: Array.from(nextWatchedFiles),
          watchedEpisodes: Array.from(nextWatchedEps).sort((a, b) => a - b),
        };
      });

      if (durSec > 0) {
        updateState((prev) => ({
          ...prev,
          fileDurations: {
            ...prev.fileDurations,
            [`${activePlayer.torrentHash}:${activePlayer.fileId}`]: Math.round(durSec),
          },
        }));
      }
    },
    [activePlayer, updateTorrentProgress, updateState]
  );

  const togglePlay = useCallback(() => {
    const v = videoRef.current;
    if (!v) return;
    if (v.paused) {
      v.play().catch(() => undefined);
    } else {
      v.pause();
    }
  }, []);

  const seekBy = useCallback((delta: number) => {
    const v = videoRef.current;
    if (!v || !Number.isFinite(v.duration)) return;
    v.currentTime = Math.max(0, Math.min(v.duration, v.currentTime + delta));
  }, []);

  const seekTo = useCallback((target: number) => {
    const v = videoRef.current;
    if (!v) return;
    v.currentTime = Math.max(0, target);
    setCurrentTime(target);
  }, []);

  const toggleFullscreen = useCallback(async () => {
    const el = containerRef.current;
    if (!el) return;
    if (document.fullscreenElement) {
      await document.exitFullscreen().catch(() => undefined);
    } else {
      await el.requestFullscreen().catch(() => undefined);
    }
  }, []);

  const togglePip = useCallback(async () => {
    const v = videoRef.current;
    if (!v || !document.pictureInPictureEnabled) return;
    try {
      if (document.pictureInPictureElement) {
        await document.exitPictureInPicture();
      } else {
        await v.requestPictureInPicture();
      }
    } catch {
      // не поддерживается
    }
  }, []);

  useEffect(() => {
    const onFs = () => setIsFullscreen(Boolean(document.fullscreenElement));
    document.addEventListener('fullscreenchange', onFs);
    return () => document.removeEventListener('fullscreenchange', onFs);
  }, []);

  // Горячие клавиши плеера
  useEffect(() => {
    if (!activePlayer) return;
    const onKey = (e: KeyboardEvent) => {
      if (
        e.target instanceof HTMLInputElement ||
        e.target instanceof HTMLTextAreaElement
      ) {
        return;
      }
      switch (e.key) {
        case 'Escape':
          if (!document.fullscreenElement) closePlayer();
          break;
        case ' ':
        case 'k':
        case 'K':
          e.preventDefault();
          togglePlay();
          break;
        case 'ArrowLeft':
          e.preventDefault();
          seekBy(-10);
          break;
        case 'ArrowRight':
          e.preventDefault();
          seekBy(10);
          break;
        case 'm':
        case 'M':
          setMuted((m) => !m);
          break;
        case 'f':
        case 'F':
          toggleFullscreen();
          break;
        default:
          break;
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [activePlayer, closePlayer, togglePlay, seekBy, toggleFullscreen]);

  const scheduleHideControls = () => {
    setControlsVisible(true);
    if (hideTimerRef.current) window.clearTimeout(hideTimerRef.current);
    hideTimerRef.current = window.setTimeout(() => {
      if (playing) setControlsVisible(false);
    }, 2800);
  };

  if (!activePlayer) return null;

  const epLenSec = activePlayer.combinedEpisodeMinutes * 60;
  const activeSegmentEp = activePlayer.isCombinedFile
    ? Math.min(activePlayer.combinedTotalEpisodes, Math.floor(currentTime / epLenSec) + 1)
    : activePlayer.episodeNumber;

  const fileList = currentTorrent?.fileStats ?? [];
  const currentIdx = fileList.findIndex((f) => f.id === activePlayer.fileId);
  const prevFile = currentIdx > 0 ? fileList[currentIdx - 1] : null;
  const nextFile =
    currentIdx >= 0 && currentIdx < fileList.length - 1 ? fileList[currentIdx + 1] : null;

  const switchEpisodeFile = (fileId: number) => {
    if (!currentTorrent) return;
    const f = currentTorrent.fileStats.find((x) => x.id === fileId);
    if (!f) return;
    setStreamError(null);
    const activeServer = torrServerStatus.url || state.torrServerUrl;
    const streamUrl = `/api/torrserver/stream?server=${encodeURIComponent(activeServer)}&link=${encodeURIComponent(currentTorrent.hash)}&index=${f.id}&remux=${remuxEnabled ? '1' : '0'}`;
    if (videoRef.current) {
      videoRef.current.src = streamUrl;
      videoRef.current.play().catch(() => undefined);
    }
    updateTorrentProgress(currentTorrent.hash, (prev) => ({
      ...prev,
      lastFileId: f.id,
      lastEpisode: f.episodeNumber ?? fileList.indexOf(f) + 1,
      lastPositionSeconds: 0,
    }));
  };

  const playlistItems = currentTorrent
    ? currentTorrent.fileStats.map((f, idx) => ({
        label: `${currentTorrent.name || currentTorrent.title} — Серия ${f.episodeNumber ?? idx + 1}`,
        url: `/api/torrserver/stream?server=${encodeURIComponent(
          torrServerStatus.url || state.torrServerUrl
        )}&link=${encodeURIComponent(currentTorrent.hash)}&index=${f.id}`,
      }))
    : undefined;

  return (
    <div
      ref={containerRef}
      onMouseMove={scheduleHideControls}
      className="fixed inset-0 z-50 bg-[#090B10] flex flex-col text-white select-none"
    >
      {/* Верхняя панель плеера */}
      <div
        className={`relative z-20 flex items-center justify-between gap-4 px-5 py-3 bg-gradient-to-b from-black/85 to-transparent transition-opacity duration-200 ${
          controlsVisible || !playing || activePlayer.isDemoStream ? 'opacity-100' : 'opacity-0 pointer-events-none'
        }`}
      >
        <div className="min-w-0">
          <div className="text-[14px] font-semibold truncate">{activePlayer.title}</div>
          <div className="text-[12px] text-white/70 truncate font-mono-tabular">
            {activePlayer.subtitle}
            {activePlayer.isCombinedFile ? ` · Серия ${activeSegmentEp}` : ''}
            {activePlayer.isDirectOrLocal
              ? ' · Локальный поток'
              : torrServerStatus.connected
                ? ` · TorrServer (${state.cacheSizeMB} МБ)`
                : ' · TorrServer не подключён'}
          </div>
        </div>

        <div className="flex items-center gap-2 shrink-0">
          {!activePlayer.isDirectOrLocal && (
            <button
              type="button"
              onClick={() => {
                const next = !remuxEnabled;
                setRemuxEnabled(next);
                addLog('info', 'Плеер', `Режим ffmpeg remux: ${next ? 'вкл' : 'выкл'}`);
                showToast(
                  next
                    ? 'Включён remux (MKV/HEVC/AC3 → MP4)'
                    : 'Прямой поток TorrServer (без remux)'
                );
              }}
              title="Если в MKV нет звука (AC3/DTS) — включите remux через ffmpeg"
              className={`inline-flex items-center gap-1.5 h-8 px-2.5 rounded-lg text-[12px] font-medium border transition-colors whitespace-nowrap ${
                remuxEnabled
                  ? 'bg-[var(--torrent-accent)] border-[var(--torrent-accent)] text-white'
                  : 'bg-white/10 border-white/15 text-white/85 hover:bg-white/15'
              }`}
            >
              <Wand2 size={13} />
              <span>Remux</span>
            </button>
          )}

          <button
            type="button"
            onClick={() =>
              addBookmark(`${activePlayer.title} — ${formatTime(currentTime)}`, {
                torrentHash: activePlayer.torrentHash,
                episode: activeSegmentEp,
                timeSeconds: Math.floor(currentTime),
                posterUrl: currentTorrent?.poster,
                note: activePlayer.subtitle,
              })
            }
            title="Сохранить закладку на текущей секунде"
            className="w-8 h-8 rounded-lg bg-white/10 border border-white/15 flex items-center justify-center hover:bg-white/15"
          >
            <Bookmark size={14} />
          </button>

          {/* Меню «⋯»: внешние плееры доступны строго здесь */}
          <div className="[&_button]:bg-white/10 [&_button]:border-white/15 [&_button]:text-white [&_button:hover]:bg-white/20">
            <ExternalPlayerMenu
              title={activePlayer.title}
              streamUrl={activePlayer.isDirectOrLocal ? activePlayer.streamUrl : effectiveStreamUrl}
              magnetUrl={activePlayer.magnetUrl}
              playlistItems={playlistItems}
              compact
            />
          </div>

          <button
            type="button"
            onClick={() => {
              persistProgress(currentTime, duration);
              closePlayer();
            }}
            aria-label="Закрыть плеер"
            className="w-8 h-8 rounded-lg bg-white/10 border border-white/15 flex items-center justify-center hover:bg-white/20"
          >
            <X size={16} />
          </button>
        </div>
      </div>

      {/* Центральная область видео */}
      <div className="relative flex-1 min-h-0 flex items-center justify-center overflow-hidden">
        {activePlayer.isDemoStream ? (
          <div className="max-w-xl mx-auto px-6 text-center space-y-5">
            <div className="w-14 h-14 mx-auto rounded-2xl bg-[var(--torrent-accent)]/20 border border-[var(--torrent-accent)]/40 flex items-center justify-center text-[var(--torrent-accent)]">
              <Server size={28} />
            </div>
            <div>
              <h2 className="text-[20px] font-semibold">
                Для потокового просмотра подключите TorrServer
              </h2>
              <p className="text-[13px] text-white/70 mt-2 leading-relaxed">
                Это демонстрационная запись из каталога. Встроенный браузерный плеер воспроизводит любые раздачи напрямую через ваш локальный TorrServer (macOS, Windows, Linux) — без выхода из окна браузера.
              </p>
            </div>

            {setupGuide && (
              <div className="text-left rounded-xl bg-white/5 border border-white/10 p-3.5 space-y-2.5 text-[11.5px] font-mono-tabular text-white/80">
                <div>
                  <div className="text-white/50 font-sans mb-0.5">macOS / Linux</div>
                  <div className="break-all">{setupGuide.macOS.split('\n')[0]}</div>
                </div>
                <div>
                  <div className="text-white/50 font-sans mb-0.5">Windows</div>
                  <div className="break-all">{setupGuide.windows.split('\n')[0]}</div>
                </div>
              </div>
            )}

            <div className="flex flex-wrap items-center justify-center gap-2.5">
              {torrServerStatus.binaryFound && (
                <button
                  type="button"
                  onClick={startLocalTorrServer}
                  className="inline-flex items-center gap-2 h-9 px-4 rounded-lg bg-[var(--torrent-accent)] text-white text-[13px] font-medium hover:opacity-90"
                >
                  <Server size={15} />
                  <span>Запустить TorrServer</span>
                </button>
              )}
              <button
                type="button"
                onClick={async () => {
                  const st = await refreshTorrServerStatus();
                  if (st.connected) {
                    showToast('TorrServer подключён!');
                  } else {
                    showToast('TorrServer пока не отвечает на порту 18095 / 8090', true);
                  }
                }}
                className="inline-flex items-center gap-2 h-9 px-4 rounded-lg bg-white/10 border border-white/15 text-[13px] font-medium hover:bg-white/15"
              >
                <span>Проверить соединение</span>
              </button>
              <label className="inline-flex items-center gap-2 h-9 px-4 rounded-lg bg-white/10 border border-white/15 text-[13px] font-medium hover:bg-white/15 cursor-pointer">
                <Upload size={15} />
                <span>Открыть локальное видео</span>
                <input
                  type="file"
                  accept="video/*,.mp4,.mkv,.webm,.mov,.m3u8"
                  className="hidden"
                  onChange={(e) => {
                    if (e.target.files) {
                      addLocalVideoFiles(e.target.files);
                      closePlayer();
                    }
                    e.target.value = '';
                  }}
                />
              </label>
            </div>
          </div>
        ) : (
          <>
            <video
              ref={videoRef}
              onClick={togglePlay}
              onDoubleClick={toggleFullscreen}
              onPlay={() => setPlaying(true)}
              onPause={() => {
                setPlaying(false);
                if (videoRef.current) {
                  persistProgress(videoRef.current.currentTime, videoRef.current.duration);
                }
              }}
              onWaiting={() => setBuffering(true)}
              onPlaying={() => {
                setBuffering(false);
                setStreamError(null);
              }}
              onLoadedMetadata={(e) => {
                const v = e.currentTarget;
                setDuration(v.duration || 0);
                setBuffering(false);
              }}
              onTimeUpdate={(e) => {
                const v = e.currentTarget;
                setCurrentTime(v.currentTime);
                if (v.buffered.length > 0) {
                  setBufferedEnd(v.buffered.end(v.buffered.length - 1));
                }
                const now = Date.now();
                if (now - lastSavedRef.current > 5000) {
                  lastSavedRef.current = now;
                  persistProgress(v.currentTime, v.duration);
                }
              }}
              onError={() => {
                setBuffering(false);
                setStreamError(
                  activePlayer.isDirectOrLocal
                    ? 'Браузер не смог декодировать этот файл. Попробуйте MP4/WebM.'
                    : 'Не удалось получить поток от TorrServer. Проверьте подключение, либо включите кнопку «Remux» для MKV/HEVC/AC3.'
                );
              }}
              muted={muted}
              className="w-full h-full object-contain bg-black"
              playsInline
            />

            {buffering && !streamError && (
              <div className="pointer-events-none absolute inset-0 flex items-center justify-center">
                <div className="px-4 py-2 rounded-xl bg-black/70 border border-white/15 text-[13px] font-medium">
                  Буферизация потока…
                </div>
              </div>
            )}

            {streamError && (
              <div className="absolute max-w-md mx-4 rounded-xl bg-[#151820]/95 border border-red-500/30 p-5 text-center space-y-3">
                <AlertCircle size={26} className="mx-auto text-red-400" />
                <div className="text-[13px] text-white/90 leading-relaxed">{streamError}</div>
                <div className="flex flex-wrap items-center justify-center gap-2">
                  {!activePlayer.isDirectOrLocal && !remuxEnabled && (
                    <button
                      type="button"
                      onClick={() => {
                        setStreamError(null);
                        setRemuxEnabled(true);
                      }}
                      className="h-8 px-3.5 rounded-lg bg-[var(--torrent-accent)] text-white text-[12px] font-medium"
                    >
                      Включить Remux (ffmpeg)
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => {
                      setStreamError(null);
                      videoRef.current?.load();
                      videoRef.current?.play().catch(() => undefined);
                    }}
                    className="h-8 px-3.5 rounded-lg bg-white/10 border border-white/15 text-[12px] font-medium"
                  >
                    Повторить
                  </button>
                </div>
              </div>
            )}
          </>
        )}
      </div>

      {/* Нижняя панель управления плеером */}
      {!activePlayer.isDemoStream && (
        <div
          className={`relative z-20 px-5 pt-4 pb-4 bg-gradient-to-t from-black/90 via-black/65 to-transparent transition-opacity duration-200 ${
            controlsVisible || !playing ? 'opacity-100' : 'opacity-0 pointer-events-none'
          }`}
        >
          {/* Таймлайн с индикатором буфера и маркерами серий для склейки */}
          <div className="relative h-5 flex items-center">
            <div className="absolute inset-x-0 h-1 rounded-full bg-white/20 overflow-hidden">
              <div
                className="absolute inset-y-0 left-0 bg-white/35"
                style={{ width: duration > 0 ? `${Math.min(100, (bufferedEnd / duration) * 100)}%` : '0%' }}
              />
              <div
                className="absolute inset-y-0 left-0 bg-[var(--torrent-accent)]"
                style={{ width: duration > 0 ? `${Math.min(100, (currentTime / duration) * 100)}%` : '0%' }}
              />
            </div>

            {activePlayer.isCombinedFile && duration > 0 && (
              <div className="pointer-events-none absolute inset-x-0 h-3 flex items-center">
                {Array.from({ length: activePlayer.combinedTotalEpisodes - 1 }, (_, i) => {
                  const sec = (i + 1) * epLenSec;
                  if (sec >= duration) return null;
                  return (
                    <div
                      key={i}
                      style={{ left: `${(sec / duration) * 100}%` }}
                      className="absolute w-0.5 h-3 bg-white/75 -translate-x-1/2"
                    />
                  );
                })}
              </div>
            )}

            <input
              type="range"
              min={0}
              max={duration || 100}
              step={0.5}
              value={Math.min(currentTime, duration || 100)}
              onChange={(e) => seekTo(Number(e.target.value))}
              aria-label="Позиция воспроизведения"
              className="player-slider relative z-10 w-full cursor-pointer"
            />
          </div>

          <div className="mt-2 flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-2">
              {prevFile && (
                <button
                  type="button"
                  onClick={() => switchEpisodeFile(prevFile.id)}
                  title="Предыдущая серия"
                  className="w-8 h-8 rounded-lg hover:bg-white/15 flex items-center justify-center"
                >
                  <SkipBack size={16} />
                </button>
              )}
              <button
                type="button"
                onClick={() => seekBy(-10)}
                title="Назад 10 сек"
                className="w-8 h-8 rounded-lg hover:bg-white/15 flex items-center justify-center"
              >
                <RotateCcw size={15} />
              </button>
              <button
                type="button"
                onClick={togglePlay}
                aria-label={playing ? 'Пауза' : 'Воспроизвести'}
                className="w-9 h-9 rounded-lg bg-[var(--torrent-accent)] hover:opacity-90 flex items-center justify-center"
              >
                {playing ? <Pause size={16} fill="currentColor" /> : <Play size={16} fill="currentColor" />}
              </button>
              <button
                type="button"
                onClick={() => seekBy(10)}
                title="Вперёд 10 сек"
                className="w-8 h-8 rounded-lg hover:bg-white/15 flex items-center justify-center"
              >
                <RotateCw size={15} />
              </button>
              {nextFile && (
                <button
                  type="button"
                  onClick={() => switchEpisodeFile(nextFile.id)}
                  title="Следующая серия"
                  className="w-8 h-8 rounded-lg hover:bg-white/15 flex items-center justify-center"
                >
                  <SkipForward size={16} />
                </button>
              )}

              <span className="ml-2 font-mono-tabular text-[12px] text-white/85 whitespace-nowrap">
                {formatTime(currentTime)} / {formatTime(duration)}
              </span>
            </div>

            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() => setMuted((m) => !m)}
                aria-label={muted ? 'Включить звук' : 'Выключить звук'}
                className="w-8 h-8 rounded-lg hover:bg-white/15 flex items-center justify-center"
              >
                {muted || volume === 0 ? <VolumeX size={16} /> : <Volume2 size={16} />}
              </button>
              <input
                type="range"
                min={0}
                max={1}
                step={0.05}
                value={muted ? 0 : volume}
                onChange={(e) => {
                  const val = Number(e.target.value);
                  setVolume(val);
                  setMuted(val === 0);
                  if (videoRef.current) videoRef.current.volume = val;
                }}
                aria-label="Громкость"
                className="player-slider w-20 hidden sm:block"
              />

              <button
                type="button"
                onClick={() => {
                  const idx = SPEEDS.indexOf(playbackRate);
                  const next = SPEEDS[(idx + 1) % SPEEDS.length];
                  setPlaybackRate(next);
                  if (videoRef.current) videoRef.current.playbackRate = next;
                }}
                title="Скорость воспроизведения"
                className="h-8 px-2.5 rounded-lg bg-white/10 hover:bg-white/15 font-mono-tabular text-[12px] font-medium"
              >
                {playbackRate}×
              </button>

              <button
                type="button"
                onClick={togglePip}
                title="Картинка в картинке"
                className="w-8 h-8 rounded-lg hover:bg-white/15 flex items-center justify-center"
              >
                <PictureInPicture2 size={15} />
              </button>

              <button
                type="button"
                onClick={toggleFullscreen}
                title={isFullscreen ? 'Выйти из полноэкранного режима' : 'На весь экран'}
                className="w-8 h-8 rounded-lg hover:bg-white/15 flex items-center justify-center"
              >
                {isFullscreen ? <Minimize size={16} /> : <Maximize size={16} />}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
