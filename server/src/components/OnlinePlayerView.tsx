import React, { useEffect, useMemo, useRef, useState } from 'react';
import Hls from 'hls.js';
import {
  ArrowLeft,
  Trash2,
  RefreshCw,
  Tv,
  AlertCircle,
  Check,
  Play,
  Clock,
  CheckCheck,
  RotateCcw,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import {
  EPISODE_STATUS_COLORS,
  EPISODE_STATUS_LABELS,
  EpisodeStatus,
  STATUS_COLORS,
  STATUS_LABELS,
  WatchStatus,
  YummyVideoItem,
} from '../types';
import { isSafeHttpUrl, getErrorMessage } from '../lib/helpers';
import { ExternalPlayerMenu } from './ExternalPlayerMenu';
import { PosterImage } from './BrandMark';

export function OnlinePlayerView({
  animeId,
  title,
  posterUrl,
}: {
  animeId: number;
  title: string;
  posterUrl?: string;
}) {
  const {
    state,
    setDetail,
    updateYummyEntry,
    addYummyEntry,
    removeYummyEntry,
    setYummyEpisodeStatus,
    openSearch,
    addLog,
    showToast,
  } = useApp();

  const existingEntry = state.yummyLibrary.find((y) => y.id === animeId);
  const videoRef = useRef<HTMLVideoElement | null>(null);

  const [videos, setVideos] = useState<YummyVideoItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [selectedPlayer, setSelectedPlayer] = useState(existingEntry?.lastPlayer || '');
  const [selectedDubbing, setSelectedDubbing] = useState(existingEntry?.lastDubbing || '');
  const [selectedEpisode, setSelectedEpisode] = useState<number>(existingEntry?.lastEpisode || 1);
  const [referrerMode, setReferrerMode] = useState<'origin' | 'strict-origin-when-cross-origin' | 'no-referrer'>('origin');

  const fetchVideos = async () => {
    setLoading(true);
    setError(null);
    try {
      const qs = new URLSearchParams();
      if (title.trim()) qs.set('title', title.trim());
      const res = await fetch(`/api/yummy/anime/${animeId}/videos?${qs.toString()}`);
      const data = (await res.json()) as {
        items?: YummyVideoItem[];
        error?: string;
      };
      if (!res.ok) {
        throw new Error(data.error || 'Не удалось загрузить список серий');
      }
      const list = Array.isArray(data.items) ? data.items : [];
      setVideos(list);
      if (list.length > 0) {
        // Предпочитаем сохранённый плеер только если он доступен; иначе берём первый рабочий (Kodik / AniLiberty HLS)
        const savedAvailable =
          existingEntry?.lastPlayer &&
          list.some((v) => v.player === existingEntry.lastPlayer && !v.unavailable);
        const firstWorking = list.find((v) => !v.unavailable) ?? list[0];
        const defaultPlayer = savedAvailable ? existingEntry!.lastPlayer! : firstWorking.player;
        setSelectedPlayer(defaultPlayer);

        const byPlayer = list.filter((v) => v.player === defaultPlayer);
        const defaultDub =
          existingEntry?.lastDubbing && byPlayer.some((v) => v.dubbing === existingEntry.lastDubbing)
            ? existingEntry.lastDubbing
            : byPlayer[0].dubbing;
        setSelectedDubbing(defaultDub);

        const byDub = byPlayer.filter((v) => v.dubbing === defaultDub);
        const defaultEp =
          existingEntry?.lastEpisode && byDub.some((v) => v.episodeNumber === existingEntry.lastEpisode)
            ? existingEntry.lastEpisode
            : byDub[0].episodeNumber;
        setSelectedEpisode(defaultEp);
      }
      addLog('info', 'YummyAnime', `Загружено источников для «${title}»: ${list.length}`);
    } catch (err) {
      const msg = getErrorMessage(err);
      setError(msg);
      addLog('warn', 'YummyAnime', msg);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchVideos();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [animeId]);

  const players = useMemo(() => {
    const map = new Map<string, { name: string; unavailable: boolean; reason?: string; isHls: boolean }>();
    for (const v of videos) {
      if (!map.has(v.player)) {
        map.set(v.player, {
          name: v.player,
          unavailable: Boolean(v.unavailable),
          reason: v.unavailableReason,
          isHls: Boolean(v.isHls),
        });
      }
    }
    return Array.from(map.values());
  }, [videos]);

  const dubbings = useMemo(
    () =>
      Array.from(
        new Set(videos.filter((v) => v.player === selectedPlayer).map((v) => v.dubbing))
      ),
    [videos, selectedPlayer]
  );

  const episodes = useMemo(
    () =>
      videos
        .filter((v) => v.player === selectedPlayer && v.dubbing === selectedDubbing)
        .sort((a, b) => a.episodeNumber - b.episodeNumber),
    [videos, selectedPlayer, selectedDubbing]
  );

  const activeVideo =
    episodes.find((v) => v.episodeNumber === selectedEpisode) ?? episodes[0] ?? null;

  const workingAlternative = useMemo(
    () => players.find((p) => !p.unavailable && p.name !== selectedPlayer) ?? null,
    [players, selectedPlayer]
  );

  // Подключение прямого HLS-потока AniLiberty через hls.js
  useEffect(() => {
    if (!activeVideo?.isHls || !activeVideo.streamUrl) return;
    const video = videoRef.current;
    if (!video) return;

    let hls: Hls | null = null;
    if (Hls.isSupported()) {
      hls = new Hls({ enableWorker: true });
      hls.loadSource(activeVideo.streamUrl);
      hls.attachMedia(video);
    } else {
      video.src = activeVideo.streamUrl;
    }
    return () => {
      if (hls) hls.destroy();
    };
  }, [activeVideo]);

  const ensureEntryAndPatch = (patch: Partial<NonNullable<typeof existingEntry>>) => {
    if (existingEntry) {
      updateYummyEntry(animeId, patch);
    } else {
      addYummyEntry({
        id: animeId,
        title,
        posterUrl,
        status: 'watching',
        updatedAt: new Date().toISOString(),
        ...patch,
      });
    }
  };

  const switchToPlayer = (playerName: string) => {
    setSelectedPlayer(playerName);
    const nextDubs = videos.filter((v) => v.player === playerName);
    const d = nextDubs[0]?.dubbing || '';
    setSelectedDubbing(d);
    const ep =
      nextDubs.find((v) => v.dubbing === d && v.episodeNumber === selectedEpisode)?.episodeNumber ??
      nextDubs.find((v) => v.dubbing === d)?.episodeNumber ??
      1;
    setSelectedEpisode(ep);
    ensureEntryAndPatch({ lastPlayer: playerName, lastDubbing: d, lastEpisode: ep });
  };

  const episodeStatuses = existingEntry?.episodeStatuses || {};
  const activeEpNumber = activeVideo?.episodeNumber ?? selectedEpisode;
  const activeEpStatus = episodeStatuses[activeEpNumber] ?? null;

  const summary = useMemo(() => {
    const vals = Object.values(episodeStatuses);
    return {
      completed: vals.filter((s) => s === 'completed').length,
      watching: vals.filter((s) => s === 'watching').length,
      planned: vals.filter((s) => s === 'planned').length,
    };
  }, [episodeStatuses]);

  const markUpToCurrent = () => {
    const nextMap = { ...episodeStatuses };
    for (const ep of episodes) {
      if (ep.episodeNumber <= activeEpNumber) {
        nextMap[ep.episodeNumber] = 'completed';
      }
    }
    const completedCount = Object.values(nextMap).filter((s) => s === 'completed').length;
    ensureEntryAndPatch({ episodeStatuses: nextMap, episodesWatched: completedCount });
    showToast(`Отмечено просмотренным до ${activeEpNumber} серии`);
  };

  const markAllEpisodes = (status: EpisodeStatus | null) => {
    const nextMap: Record<number, EpisodeStatus> = {};
    if (status !== null) {
      for (const ep of episodes) {
        nextMap[ep.episodeNumber] = status;
      }
    }
    const completedCount = Object.values(nextMap).filter((s) => s === 'completed').length;
    ensureEntryAndPatch({
      episodeStatuses: nextMap,
      episodesWatched: completedCount,
      ...(status === 'completed' ? { status: 'completed' as WatchStatus } : {}),
    });
    showToast(status === null ? 'Отметки серий сброшены' : `Все серии: ${EPISODE_STATUS_LABELS[status]}`);
  };

  const renderEpIcon = (st: EpisodeStatus | undefined, size = 12) => {
    if (st === 'completed') return <Check size={size} className="text-[#29C76B]" />;
    if (st === 'watching') return <Play size={size - 1} className="text-[#3B82F6]" fill="currentColor" />;
    if (st === 'planned') return <Clock size={size} className="text-[#EB8A24]" />;
    return null;
  };

  return (
    <div className="h-full overflow-y-auto">
      <div className="max-w-[1160px] mx-auto px-6 lg:px-8 py-6 space-y-5">
        {/* Навигация и заголовок */}
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <button
              type="button"
              onClick={() => setDetail({ type: 'home' })}
              className="w-8 h-8 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] flex items-center justify-center text-[var(--text-muted)] hover:text-[var(--text-primary)] shrink-0"
              aria-label="На витрину"
            >
              <ArrowLeft size={15} />
            </button>
            <PosterImage
              src={posterUrl || existingEntry?.posterUrl}
              alt={title}
              className="w-10 h-14 rounded-md shrink-0 border border-[var(--border-subtle)]"
            />
            <div className="min-w-0">
              <h1 className="text-[19px] font-semibold text-[var(--text-primary)] truncate">
                {title}
              </h1>
              <div className="text-[12px] text-[var(--text-muted)] truncate">
                {activeVideo
                  ? `${activeVideo.player} · ${activeVideo.dubbing} · Серия ${activeVideo.episodeNumber}`
                  : 'Онлайн-плеер YummyAnime'}
              </div>
            </div>
          </div>

          <div className="flex items-center gap-2 shrink-0">
            <div className="hidden sm:flex items-center gap-1 p-1 rounded-lg bg-[var(--surface)] border border-[var(--border-subtle)]">
              {(['watching', 'planned', 'onHold', 'completed'] as WatchStatus[]).map((st) => {
                const active = (existingEntry?.status ?? 'watching') === st;
                return (
                  <button
                    key={st}
                    type="button"
                    onClick={() => ensureEntryAndPatch({ status: st })}
                    className={`px-2.5 py-1 rounded-md text-[11.5px] font-medium transition-colors whitespace-nowrap ${
                      active ? 'text-white' : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
                    }`}
                    style={active ? { backgroundColor: STATUS_COLORS[st] } : undefined}
                  >
                    {STATUS_LABELS[st]}
                  </button>
                );
              })}
            </div>

            <ExternalPlayerMenu
              title={title}
              streamUrl={activeVideo?.isHls ? activeVideo.streamUrl : undefined}
              iframeUrl={activeVideo && isSafeHttpUrl(activeVideo.iframeUrl) ? activeVideo.iframeUrl : undefined}
              compact
            />

            {existingEntry && (
              <button
                type="button"
                onClick={() => removeYummyEntry(animeId)}
                title="Удалить из списка"
                className="w-8 h-8 rounded-lg border border-red-500/25 bg-red-500/10 text-red-600 dark:text-red-400 flex items-center justify-center hover:bg-red-500/20"
              >
                <Trash2 size={14} />
              </button>
            )}
          </div>
        </div>

        {/* Предупреждение, если выбранный балансер (например Alloha) вернул 404 */}
        {activeVideo?.unavailable && (
          <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-2.5 rounded-xl bg-amber-500/10 border border-amber-500/30 text-[12.5px] text-amber-800 dark:text-amber-200">
            <span>{activeVideo.unavailableReason || `Плеер ${activeVideo.player} временно недоступен.`}</span>
            {workingAlternative && (
              <button
                type="button"
                onClick={() => switchToPlayer(workingAlternative.name)}
                className="h-7 px-3 rounded-lg bg-[var(--yummy-accent)] text-white text-[12px] font-medium whitespace-nowrap"
              >
                Переключить на {workingAlternative.name}
              </button>
            )}
          </div>
        )}

        {/* Область встроенного видеоплеера (прямой HLS для AniLiberty или iframe с Referrer origin для Kodik/Alloha) */}
        <div className="rounded-2xl overflow-hidden border border-[var(--border-subtle)] bg-[#090B10] aspect-video flex items-center justify-center relative">
          {loading ? (
            <div className="flex items-center gap-2.5 text-white/75 text-[13px]">
              <RefreshCw size={16} className="animate-spin" />
              <span>Загружаю плееры, озвучки и серии…</span>
            </div>
          ) : activeVideo?.isHls && activeVideo.streamUrl && isSafeHttpUrl(activeVideo.streamUrl) ? (
            <video
              key={activeVideo.id}
              ref={videoRef}
              controls
              playsInline
              className="w-full h-full bg-black"
            />
          ) : activeVideo && isSafeHttpUrl(activeVideo.iframeUrl) ? (
            <iframe
              key={`${activeVideo.id}-${referrerMode}`}
              src={activeVideo.iframeUrl}
              title={`${title} — серия ${activeVideo.episodeNumber}`}
              allow="autoplay *; fullscreen *; picture-in-picture *; encrypted-media *"
              allowFullScreen
              referrerPolicy={referrerMode}
              className="w-full h-full border-0"
            />
          ) : (
            <div className="max-w-md px-6 text-center text-white space-y-3">
              <div className="w-12 h-12 mx-auto rounded-xl bg-white/10 flex items-center justify-center text-[var(--yummy-accent)]">
                {error ? <AlertCircle size={24} /> : <Tv size={24} />}
              </div>
              <div className="text-[14px] font-semibold">
                {error
                  ? 'Онлайн-плеер временно недоступен'
                  : 'Для этого аниме не найдены онлайн-плееры'}
              </div>
              <p className="text-[12.5px] text-white/65 leading-relaxed">
                {error ||
                  'Повторите загрузку или найдите раздачу в пространстве «Торренты» и смотрите через TorrServer прямо в браузере.'}
              </p>
              <div className="flex items-center justify-center gap-2 pt-1">
                <button
                  type="button"
                  onClick={fetchVideos}
                  className="inline-flex items-center gap-1.5 h-8 px-3.5 rounded-lg bg-white/10 border border-white/15 text-[12px] font-medium hover:bg-white/15"
                >
                  <RefreshCw size={13} />
                  <span>Повторить</span>
                </button>
                <button
                  type="button"
                  onClick={() => openSearch('torrents')}
                  className="inline-flex items-center gap-1.5 h-8 px-3.5 rounded-lg bg-[var(--torrent-accent)] text-white text-[12px] font-medium hover:opacity-90"
                >
                  <span>Найти торрент</span>
                </button>
              </div>
            </div>
          )}
        </div>

        {/* Выбор плеера, озвучки и отметки серий */}
        {!loading && videos.length > 0 && (
          <div className="rounded-xl border border-[var(--border-subtle)] bg-[var(--surface)] p-4 space-y-4">
            <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
              <div>
                <label className="block text-[11.5px] text-[var(--text-muted)] mb-1">Плеер</label>
                <select
                  value={selectedPlayer}
                  onChange={(e) => switchToPlayer(e.target.value)}
                  className="w-full h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[13px] text-[var(--text-primary)] outline-none"
                >
                  {players.map((p) => (
                    <option key={p.name} value={p.name}>
                      {p.name}
                      {p.unavailable ? ' (недоступен)' : ''}
                    </option>
                  ))}
                </select>
              </div>

              <div>
                <label className="block text-[11.5px] text-[var(--text-muted)] mb-1">Озвучка</label>
                <select
                  value={selectedDubbing}
                  onChange={(e) => {
                    const d = e.target.value;
                    setSelectedDubbing(d);
                    const ep =
                      videos.find((v) => v.player === selectedPlayer && v.dubbing === d)
                        ?.episodeNumber ?? 1;
                    setSelectedEpisode(ep);
                    ensureEntryAndPatch({ lastDubbing: d, lastEpisode: ep });
                  }}
                  className="w-full h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[13px] text-[var(--text-primary)] outline-none"
                >
                  {dubbings.map((d) => (
                    <option key={d} value={d}>
                      {d}
                    </option>
                  ))}
                </select>
              </div>

              {!activeVideo?.isHls && (
                <div>
                  <label className="block text-[11.5px] text-[var(--text-muted)] mb-1">
                    Совместимость iframe
                  </label>
                  <select
                    value={referrerMode}
                    onChange={(e) =>
                      setReferrerMode(
                        e.target.value as 'origin' | 'strict-origin-when-cross-origin' | 'no-referrer'
                      )
                    }
                    className="w-full h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[13px] text-[var(--text-primary)] outline-none"
                  >
                    <option value="origin">Origin (для Kodik / Alloha)</option>
                    <option value="strict-origin-when-cross-origin">Strict Origin</option>
                    <option value="no-referrer">Без Referer</option>
                  </select>
                </div>
              )}
            </div>

            {/* Панель отметки текущей серии */}
            <div className="pt-3 border-t border-[var(--border-subtle)] flex flex-wrap items-center justify-between gap-3">
              <div className="flex flex-wrap items-center gap-2">
                <span className="text-[12.5px] font-medium text-[var(--text-secondary)]">
                  Серия {activeEpNumber}:
                </span>
                {(['completed', 'watching', 'planned'] as EpisodeStatus[]).map((st) => {
                  const active = activeEpStatus === st;
                  return (
                    <button
                      key={st}
                      type="button"
                      onClick={() =>
                        setYummyEpisodeStatus(
                          animeId,
                          activeEpNumber,
                          active ? null : st,
                          { title, posterUrl }
                        )
                      }
                      className={`inline-flex items-center gap-1.5 h-8 px-3 rounded-lg text-[12px] font-medium border transition-colors whitespace-nowrap ${
                        active
                          ? 'text-white border-transparent'
                          : 'bg-[var(--surface-elevated)] border-[var(--border-subtle)] text-[var(--text-primary)] hover:border-[var(--border-hover)]'
                      }`}
                      style={active ? { backgroundColor: EPISODE_STATUS_COLORS[st] } : undefined}
                    >
                      {st === 'completed' && <Check size={13} />}
                      {st === 'watching' && <Play size={11} fill="currentColor" />}
                      {st === 'planned' && <Clock size={12} />}
                      <span>{EPISODE_STATUS_LABELS[st]}</span>
                    </button>
                  );
                })}
                {activeEpStatus && (
                  <button
                    type="button"
                    onClick={() => setYummyEpisodeStatus(animeId, activeEpNumber, null, { title, posterUrl })}
                    className="h-8 px-2.5 rounded-lg text-[12px] text-[var(--text-muted)] hover:text-[var(--text-primary)]"
                  >
                    Снять
                  </button>
                )}
              </div>

              <div className="flex items-center gap-2">
                <button
                  type="button"
                  onClick={markUpToCurrent}
                  className="inline-flex items-center gap-1 h-8 px-2.5 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[11.5px] font-medium text-[var(--text-secondary)] hover:text-[var(--text-primary)] whitespace-nowrap"
                >
                  <CheckCheck size={13} />
                  <span>До текущей</span>
                </button>
                <button
                  type="button"
                  onClick={() => markAllEpisodes('completed')}
                  className="h-8 px-2.5 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[11.5px] font-medium text-[var(--text-secondary)] hover:text-[var(--text-primary)] whitespace-nowrap"
                >
                  Все посмотрел
                </button>
                <button
                  type="button"
                  onClick={() => markAllEpisodes(null)}
                  title="Сбросить отметки серий"
                  className="w-8 h-8 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] flex items-center justify-center text-[var(--text-muted)] hover:text-[var(--text-primary)]"
                >
                  <RotateCcw size={13} />
                </button>
              </div>
            </div>

            {/* Сводка и сетка серий */}
            <div className="space-y-2.5">
              <div className="flex flex-wrap items-center justify-between gap-2 text-[12px] text-[var(--text-muted)] font-mono-tabular">
                <span>
                  Серия {activeEpNumber} из {episodes.length}
                </span>
                <div className="flex items-center gap-3 font-sans">
                  <span>Посмотрел: <strong className="font-mono-tabular text-[#29C76B]">{summary.completed}</strong></span>
                  <span>Буду смотреть: <strong className="font-mono-tabular text-[#3B82F6]">{summary.watching}</strong></span>
                  <span>В планах: <strong className="font-mono-tabular text-[#EB8A24]">{summary.planned}</strong></span>
                </div>
              </div>
              <div className="flex flex-wrap gap-1.5">
                {episodes.map((ep) => {
                  const active = ep.episodeNumber === activeEpNumber;
                  const epSt = episodeStatuses[ep.episodeNumber];
                  return (
                    <button
                      key={ep.id}
                      type="button"
                      onClick={() => {
                        setSelectedEpisode(ep.episodeNumber);
                        ensureEntryAndPatch({
                          lastPlayer: selectedPlayer,
                          lastDubbing: selectedDubbing,
                          lastEpisode: ep.episodeNumber,
                        });
                      }}
                      title={
                        epSt
                          ? `Серия ${ep.episodeNumber} — ${EPISODE_STATUS_LABELS[epSt]}`
                          : `Серия ${ep.episodeNumber}`
                      }
                      className={`inline-flex items-center justify-center gap-1 h-8 min-w-[70px] px-2.5 rounded-lg text-[12px] font-mono-tabular font-medium transition-colors border ${
                        active
                          ? 'bg-[var(--yummy-accent)] border-transparent text-white'
                          : 'bg-[var(--surface-elevated)] text-[var(--text-primary)] hover:border-[var(--border-hover)]'
                      }`}
                      style={
                        !active && epSt
                          ? { borderColor: `${EPISODE_STATUS_COLORS[epSt]}80` }
                          : !active
                            ? { borderColor: 'var(--border-subtle)' }
                            : undefined
                      }
                    >
                      {!active && renderEpIcon(epSt)}
                      <span>Сер. {ep.episodeNumber}</span>
                    </button>
                  );
                })}
              </div>
            </div>
          </div>
        )}

        {/* Свободная разметка серий даже когда видео-список пуст */}
        {!loading && videos.length === 0 && (
          <div className="rounded-xl border border-[var(--border-subtle)] bg-[var(--surface)] p-4 space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="text-[13px] font-semibold text-[var(--text-primary)]">
                Отметки серий (вручную)
              </div>
              <div className="text-[12px] text-[var(--text-muted)]">
                Посмотрел: <strong className="font-mono-tabular text-[#29C76B]">{summary.completed}</strong> ·{' '}
                Буду смотреть: <strong className="font-mono-tabular text-[#3B82F6]">{summary.watching}</strong> ·{' '}
                В планах: <strong className="font-mono-tabular text-[#EB8A24]">{summary.planned}</strong>
              </div>
            </div>
            <div className="flex flex-wrap gap-1.5">
              {Array.from({ length: existingEntry?.episodesTotal || 12 }, (_, idx) => {
                const epNum = idx + 1;
                const st = episodeStatuses[epNum];
                const cycle: Array<EpisodeStatus | null> = ['completed', 'watching', 'planned', null];
                const next = cycle[(cycle.indexOf(st ?? null) + 1) % cycle.length];
                return (
                  <button
                    key={epNum}
                    type="button"
                    onClick={() => setYummyEpisodeStatus(animeId, epNum, next, { title, posterUrl })}
                    title="Нажмите, чтобы переключить: Посмотрел / Буду смотреть / В планах"
                    className="inline-flex items-center gap-1 h-8 px-2.5 rounded-lg text-[12px] font-mono-tabular font-medium border bg-[var(--surface-elevated)] text-[var(--text-primary)]"
                    style={{
                      borderColor: st ? EPISODE_STATUS_COLORS[st] : 'var(--border-subtle)',
                    }}
                  >
                    {renderEpIcon(st)}
                    <span>{epNum}</span>
                  </button>
                );
              })}
            </div>
            <p className="text-[11.5px] text-[var(--text-muted)]">
              Нажмите на номер серии для переключения: Посмотрел → Буду смотреть → В планах → Снять.
            </p>
          </div>
        )}

        {existingEntry?.description && (
          <div className="pt-1 text-[13.5px] leading-relaxed text-[var(--text-secondary)] max-w-3xl">
            {existingEntry.description}
          </div>
        )}
      </div>
    </div>
  );
}
