import React, { useMemo, useState } from 'react';
import {
  Play,
  Check,
  Trash2,
  ArrowLeft,
  Clock,
  Scissors,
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
} from '../types';
import {
  buildMagnetUrl,
  extractQualityTags,
  formatBytes,
  formatTime,
  isCombinedVideoFile,
  parseTimeString,
} from '../lib/helpers';
import { PosterImage } from './BrandMark';
import { ExternalPlayerMenu } from './ExternalPlayerMenu';

export function TorrentDetailView({ hash }: { hash: string }) {
  const {
    state,
    setDetail,
    torrServerStatus,
    openInBrowserPlayer,
    setTorrentStatus,
    setTorrentEpisodeStatus,
    markAllWatched,
    removeTorrent,
    updateTorrentProgress,
    localFileUrls,
  } = useApp();

  const [customTimeInput, setCustomTimeInput] = useState('');
  const [showSplitter, setShowSplitter] = useState(false);

  const torrent = state.cachedTorrents.find((t) => t.hash === hash);
  const prog = state.progress[hash];
  const status: WatchStatus = prog?.status ?? 'watching';

  const qualityTags = useMemo(
    () => (torrent ? extractQualityTags(torrent.title) : []),
    [torrent]
  );

  const summary = useMemo(() => {
    const map = prog?.episodeStatuses || {};
    const vals = Object.values(map);
    const completedFromLegacy =
      vals.length === 0 ? prog?.watchedFileIds.length || prog?.watchedEpisodes.length || 0 : 0;
    return {
      completed: vals.filter((s) => s === 'completed').length || completedFromLegacy,
      watching: vals.filter((s) => s === 'watching').length,
      planned: vals.filter((s) => s === 'planned').length,
    };
  }, [prog]);

  if (!torrent) {
    return (
      <div className="h-full flex flex-col items-center justify-center p-8 text-center">
        <p className="text-[14px] text-[var(--text-muted)]">Раздача не найдена в библиотеке.</p>
        <button
          type="button"
          onClick={() => setDetail({ type: 'home' })}
          className="mt-4 h-9 px-4 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[13px] font-medium"
        >
          Вернуться на витрину
        </button>
      </div>
    );
  }

  const activeServer = torrServerStatus.url || state.torrServerUrl;
  const magnetUrl = buildMagnetUrl(torrent.hash, torrent.title);

  const getFileStreamUrl = (fileId: number) =>
    localFileUrls[`${torrent.hash}:${fileId}`] ||
    `/api/torrserver/stream?server=${encodeURIComponent(activeServer)}&link=${encodeURIComponent(torrent.hash)}&index=${fileId}`;

  const continueFile =
    torrent.fileStats.find((f) => f.id === prog?.lastFileId) ?? torrent.fileStats[0];

  const playlistItems = torrent.fileStats.map((f, idx) => ({
    label: `${torrent.name || torrent.title} — Серия ${f.episodeNumber ?? idx + 1}`,
    url: getFileStreamUrl(f.id),
  }));

  const firstDuration = continueFile
    ? state.fileDurations[`${torrent.hash}:${continueFile.id}`]
    : undefined;
  const hasCombined =
    Boolean(prog?.customEpisodeCount && prog.customEpisodeCount > 1) ||
    torrent.fileStats.some((f) => isCombinedVideoFile(f.path, firstDuration));

  const epLengthMin = prog?.episodeLengthMinutes ?? 24;
  const totalSplitEps = prog?.customEpisodeCount ?? 6;
  const customStart = parseTimeString(customTimeInput) ?? undefined;
  const epStatuses = prog?.episodeStatuses || {};

  const renderStatusButtons = (
    current: EpisodeStatus | null,
    onSelect: (next: EpisodeStatus | null) => void,
    compact = false
  ) => (
    <div className="inline-flex items-center gap-1 p-0.5 rounded-lg bg-[var(--canvas)] border border-[var(--border-subtle)] shrink-0">
      {([
        ['completed', Check, 'Посмотрел'],
        ['watching', Play, 'Буду смотреть'],
        ['planned', Clock, 'В планах'],
      ] as const).map(([st, Icon, label]) => {
        const active = current === st;
        return (
          <button
            key={st}
            type="button"
            onClick={() => onSelect(active ? null : st)}
            title={active ? `Снять «${label}»` : label}
            aria-label={label}
            className={`inline-flex items-center justify-center gap-1 rounded-md text-[11px] font-medium transition-colors whitespace-nowrap ${
              compact ? 'w-6 h-6' : 'h-7 px-2'
            } ${
              active
                ? 'text-white'
                : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
            }`}
            style={active ? { backgroundColor: EPISODE_STATUS_COLORS[st] } : undefined}
          >
            <Icon size={compact ? 11 : 12} fill={st === 'watching' && active ? 'currentColor' : 'none'} />
            {!compact && <span className="hidden lg:inline">{label}</span>}
          </button>
        );
      })}
    </div>
  );

  return (
    <div className="h-full overflow-y-auto">
      <div className="max-w-[1060px] mx-auto px-6 lg:px-8 py-6 space-y-6">
        <button
          type="button"
          onClick={() => setDetail({ type: 'home' })}
          className="inline-flex items-center gap-1.5 text-[12.5px] font-medium text-[var(--text-muted)] hover:text-[var(--text-primary)] transition-colors"
        >
          <ArrowLeft size={14} />
          <span>На витрину</span>
        </button>

        {/* Заголовок карточки торрента */}
        <div className="flex flex-col sm:flex-row gap-6 pb-6 border-b border-[var(--border-subtle)]">
          <PosterImage
            src={torrent.poster || state.torrentPosters[torrent.hash]}
            alt={torrent.title}
            className="w-[140px] h-[196px] rounded-xl shrink-0 border border-[var(--border-subtle)]"
          />

          <div className="min-w-0 flex-1 flex flex-col justify-between gap-4">
            <div className="space-y-2.5">
              <h1 className="text-[22px] font-semibold tracking-tight text-[var(--text-primary)] leading-snug">
                {torrent.title}
              </h1>

              <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-[12.5px] text-[var(--text-muted)] font-mono-tabular">
                {qualityTags.length > 0 && (
                  <>
                    <span className="text-[var(--text-secondary)] font-medium">
                      {qualityTags.join(' · ')}
                    </span>
                    <span aria-hidden="true">·</span>
                  </>
                )}
                <span>{formatBytes(torrent.torrentSize)}</span>
                <span aria-hidden="true">·</span>
                <span>{torrent.fileStats.length} ф.</span>
                {torrent.connectedSeeders !== undefined && (
                  <>
                    <span aria-hidden="true">·</span>
                    <span>Сиды: {torrent.connectedSeeders}</span>
                  </>
                )}
                {torrent.sourceLabel && (
                  <>
                    <span aria-hidden="true">·</span>
                    <span className="font-sans">{torrent.sourceLabel}</span>
                  </>
                )}
              </div>

              {torrent.statString && (
                <div className="text-[12px] text-[var(--text-muted)]">{torrent.statString}</div>
              )}

              {/* Статус тайтла */}
              <div className="flex flex-wrap items-center gap-1.5 pt-1">
                {(['watching', 'planned', 'onHold', 'completed'] as WatchStatus[]).map((st) => {
                  const active = status === st;
                  return (
                    <button
                      key={st}
                      type="button"
                      onClick={() => setTorrentStatus(torrent.hash, st)}
                      className={`h-7 px-3 rounded-md text-[12px] font-medium transition-colors border whitespace-nowrap ${
                        active
                          ? 'text-white border-transparent'
                          : 'bg-[var(--surface)] border-[var(--border-subtle)] text-[var(--text-secondary)] hover:border-[var(--border-hover)]'
                      }`}
                      style={active ? { backgroundColor: STATUS_COLORS[st] } : undefined}
                    >
                      {STATUS_LABELS[st]}
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Основные действия: просмотр в браузере + меню «⋯» */}
            <div className="flex flex-wrap items-center gap-2.5">
              {continueFile && (
                <button
                  type="button"
                  onClick={() =>
                    openInBrowserPlayer(
                      torrent,
                      continueFile.id,
                      customStart ?? prog?.lastPositionSeconds ?? 0
                    )
                  }
                  className="inline-flex items-center gap-2 h-10 px-5 rounded-lg bg-[var(--torrent-accent)] text-white text-[13px] font-semibold hover:opacity-90 transition-opacity whitespace-nowrap"
                >
                  <Play size={15} fill="currentColor" />
                  <span>
                    {prog?.lastPositionSeconds && prog.lastPositionSeconds > 0
                      ? `Продолжить (${formatTime(prog.lastPositionSeconds)})`
                      : 'Смотреть в браузере'}
                  </span>
                </button>
              )}

              {state.showTimecodesButton && (
                <div className="inline-flex items-center h-10 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] gap-2">
                  <Clock size={14} className="text-[var(--text-muted)]" />
                  <input
                    type="text"
                    value={customTimeInput}
                    onChange={(e) => setCustomTimeInput(e.target.value)}
                    placeholder="мм:сс"
                    aria-label="Начать с таймкода"
                    className="w-16 bg-transparent text-[12.5px] font-mono-tabular text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none"
                  />
                </div>
              )}

              {hasCombined && (
                <button
                  type="button"
                  onClick={() => setShowSplitter((v) => !v)}
                  className="inline-flex items-center gap-1.5 h-10 px-3.5 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[12.5px] font-medium text-[var(--text-primary)] hover:border-[var(--border-hover)] whitespace-nowrap"
                >
                  <Scissors size={14} />
                  <span>Разбивка серий</span>
                </button>
              )}

              <ExternalPlayerMenu
                title={torrent.title}
                streamUrl={continueFile ? getFileStreamUrl(continueFile.id) : undefined}
                magnetUrl={torrent.isLocalFile ? undefined : magnetUrl}
                playlistItems={playlistItems}
              />

              <button
                type="button"
                onClick={() => removeTorrent(torrent.hash)}
                title="Удалить из библиотеки"
                aria-label="Удалить из библиотеки"
                className="w-10 h-10 rounded-lg border border-red-500/25 bg-red-500/10 text-red-600 dark:text-red-400 flex items-center justify-center hover:bg-red-500/20 transition-colors"
              >
                <Trash2 size={15} />
              </button>
            </div>
          </div>
        </div>

        {/* Разбивка длинной склейки по сериям */}
        {(hasCombined || showSplitter) && (
          <section className="p-4 rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)] space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div>
                <h2 className="text-[14px] font-semibold text-[var(--text-primary)]">
                  Разбивка склейки по сериям
                </h2>
                <p className="text-[12px] text-[var(--text-muted)]">
                  Помечайте каждую серию: Посмотрел · Буду смотреть · В планах
                </p>
              </div>
              <div className="flex items-center gap-3 text-[12px]">
                <label className="flex items-center gap-1.5 text-[var(--text-secondary)]">
                  <span>Серий:</span>
                  <input
                    type="number"
                    min={1}
                    max={100}
                    value={totalSplitEps}
                    onChange={(e) => {
                      const val = Math.max(1, Math.min(100, Number(e.target.value) || 1));
                      updateTorrentProgress(torrent.hash, (prev) => ({
                        ...prev,
                        customEpisodeCount: val,
                      }));
                    }}
                    className="w-14 h-7 px-2 rounded-md bg-[var(--input)] border border-[var(--border-subtle)] font-mono-tabular text-[var(--text-primary)]"
                  />
                </label>
                <label className="flex items-center gap-1.5 text-[var(--text-secondary)]">
                  <span>Мин/сер:</span>
                  <input
                    type="number"
                    min={5}
                    max={120}
                    value={epLengthMin}
                    onChange={(e) => {
                      const val = Math.max(5, Math.min(120, Number(e.target.value) || 24));
                      updateTorrentProgress(torrent.hash, (prev) => ({
                        ...prev,
                        episodeLengthMinutes: val,
                      }));
                    }}
                    className="w-14 h-7 px-2 rounded-md bg-[var(--input)] border border-[var(--border-subtle)] font-mono-tabular text-[var(--text-primary)]"
                  />
                </label>
              </div>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2.5">
              {Array.from({ length: totalSplitEps }, (_, i) => {
                const epNum = i + 1;
                const startSec = i * epLengthMin * 60;
                const key = `ep:${epNum}`;
                const st: EpisodeStatus | null =
                  epStatuses[key] ??
                  (prog?.watchedEpisodes.includes(epNum) ? 'completed' : null);

                return (
                  <div
                    key={epNum}
                    className="flex items-center justify-between gap-2 px-3 py-2 rounded-lg border bg-[var(--surface-elevated)] text-[12px]"
                    style={{
                      borderColor: st ? `${EPISODE_STATUS_COLORS[st]}70` : 'var(--border-subtle)',
                    }}
                  >
                    <button
                      type="button"
                      onClick={() =>
                        continueFile && openInBrowserPlayer(torrent, continueFile.id, startSec)
                      }
                      className="text-left min-w-0 flex-1"
                    >
                      <div className="font-semibold text-[var(--text-primary)]">
                        Серия {epNum}
                      </div>
                      <div className="text-[10.5px] font-mono-tabular text-[var(--text-muted)]">
                        {formatTime(startSec)}
                        {st ? ` · ${EPISODE_STATUS_LABELS[st]}` : ''}
                      </div>
                    </button>
                    {renderStatusButtons(
                      st,
                      (next) =>
                        setTorrentEpisodeStatus(torrent.hash, key, next, {
                          episodeNumber: epNum,
                        }),
                      true
                    )}
                  </div>
                );
              })}
            </div>
          </section>
        )}

        {/* Сводка и список файлов/серий */}
        <section className="space-y-3">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="space-y-0.5">
              <h2 className="text-[16px] font-semibold text-[var(--text-primary)]">
                Серии и файлы ({torrent.fileStats.length})
              </h2>
              <div className="text-[12px] text-[var(--text-muted)]">
                Посмотрел: <strong className="font-mono-tabular text-[#29C76B]">{summary.completed}</strong> ·{' '}
                Буду смотреть: <strong className="font-mono-tabular text-[#3B82F6]">{summary.watching}</strong> ·{' '}
                В планах: <strong className="font-mono-tabular text-[#EB8A24]">{summary.planned}</strong>
              </div>
            </div>

            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() => markAllWatched(torrent, true)}
                className="inline-flex items-center gap-1.5 h-8 px-3 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[12px] font-medium text-[var(--text-primary)] hover:border-[var(--border-hover)] whitespace-nowrap"
              >
                <CheckCheck size={14} />
                <span>Все посмотрел</span>
              </button>
              <button
                type="button"
                onClick={() => markAllWatched(torrent, false)}
                className="inline-flex items-center gap-1.5 h-8 px-3 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[12px] font-medium text-[var(--text-secondary)] hover:border-[var(--border-hover)] whitespace-nowrap"
              >
                <RotateCcw size={13} />
                <span>Сбросить</span>
              </button>
            </div>
          </div>

          <div className="divide-y divide-[var(--border-subtle)] rounded-xl border border-[var(--border-subtle)] bg-[var(--surface)] overflow-visible">
            {torrent.fileStats.map((file, idx) => {
              const epNum = file.episodeNumber ?? idx + 1;
              const key = String(file.id);
              const fileSt: EpisodeStatus | null =
                epStatuses[key] ??
                (prog?.watchedFileIds.includes(file.id) ? 'completed' : null);
              const isCurrent = prog?.lastFileId === file.id;
              const fileName = file.path.split('/').pop() || file.path;

              return (
                <div
                  key={file.id}
                  className={`flex flex-wrap sm:flex-nowrap items-center justify-between gap-3 px-4 py-3 hover:bg-[var(--surface-elevated)] transition-colors ${
                    isCurrent ? 'bg-[var(--torrent-accent)]/5' : ''
                  }`}
                >
                  <div className="min-w-0 flex-1">
                    <div className="flex items-center gap-2 min-w-0">
                      <span className="text-[13px] font-medium text-[var(--text-primary)] truncate">
                        {fileName}
                      </span>
                      {isCurrent && (
                        <span className="text-[11px] font-medium text-[var(--torrent-accent)] whitespace-nowrap shrink-0">
                          Текущая
                        </span>
                      )}
                    </div>
                    <div className="text-[11.5px] font-mono-tabular text-[var(--text-muted)] mt-0.5">
                      Серия {epNum}
                      {file.length > 0 ? ` · ${formatBytes(file.length)}` : ''}
                      {isCurrent && prog?.lastPositionSeconds
                        ? ` · остановка ${formatTime(prog.lastPositionSeconds)}`
                        : ''}
                      {fileSt && (
                        <>
                          {' · '}
                          <span
                            className="font-sans font-medium"
                            style={{ color: EPISODE_STATUS_COLORS[fileSt] }}
                          >
                            {EPISODE_STATUS_LABELS[fileSt]}
                          </span>
                        </>
                      )}
                    </div>
                  </div>

                  <div className="flex items-center gap-2 shrink-0">
                    {renderStatusButtons(fileSt, (next) =>
                      setTorrentEpisodeStatus(torrent.hash, key, next, {
                        fileId: file.id,
                        episodeNumber: epNum,
                      })
                    )}

                    <button
                      type="button"
                      onClick={() =>
                        openInBrowserPlayer(
                          torrent,
                          file.id,
                          isCurrent ? customStart ?? prog?.lastPositionSeconds ?? 0 : 0
                        )
                      }
                      className="inline-flex items-center gap-1.5 h-8 px-3 rounded-lg bg-[var(--torrent-accent)] text-white text-[12px] font-medium hover:opacity-90 whitespace-nowrap"
                    >
                      <Play size={12} fill="currentColor" />
                      <span>Смотреть</span>
                    </button>

                    <ExternalPlayerMenu
                      title={`${torrent.name || torrent.title} — ${fileName}`}
                      streamUrl={getFileStreamUrl(file.id)}
                      magnetUrl={torrent.isLocalFile ? undefined : magnetUrl}
                      compact
                    />
                  </div>
                </div>
              );
            })}
          </div>
        </section>
      </div>
    </div>
  );
}
