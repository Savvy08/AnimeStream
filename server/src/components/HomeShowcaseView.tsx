import React, { useMemo } from 'react';
import { Search, Play, Upload, Server } from 'lucide-react';
import { useApp } from '../context/AppContext';
import {
  LibraryTab,
  STATUS_COLORS,
  STATUS_LABELS,
  TAB_LABELS,
  WatchStatus,
  WORKSPACE_LABELS,
} from '../types';
import { formatTime, getTorrentProgressRatio } from '../lib/helpers';
import { PosterImage } from './BrandMark';

export function HomeShowcaseView() {
  const {
    state,
    selectedTab,
    setSelectedTab,
    setDetail,
    openSearch,
    openInBrowserPlayer,
    addLocalVideoFiles,
    torrServerStatus,
  } = useApp();

  const showTorrents = state.combineWorkspaces || state.activeWorkspace === 'torrents';
  const showYummy = state.combineWorkspaces || state.activeWorkspace === 'yummyanime';

  const workspaceTitle = state.combineWorkspaces
    ? 'Общая библиотека'
    : WORKSPACE_LABELS[state.activeWorkspace];

  const continueTorrents = useMemo(() => {
    if (!showTorrents) return [];
    return state.cachedTorrents
      .filter((t) => {
        const status = state.progress[t.hash]?.status ?? 'watching';
        return status === 'watching';
      })
      .sort((a, b) => {
        const ta = Date.parse(state.progress[a.hash]?.updatedAt || '') || 0;
        const tb = Date.parse(state.progress[b.hash]?.updatedAt || '') || 0;
        return tb - ta;
      })
      .slice(0, 6);
  }, [showTorrents, state.cachedTorrents, state.progress]);

  const continueYummy = useMemo(() => {
    if (!showYummy) return [];
    return state.yummyLibrary
      .filter((y) => y.status === 'watching')
      .sort((a, b) => Date.parse(b.updatedAt || '') - Date.parse(a.updatedAt || ''))
      .slice(0, 6);
  }, [showYummy, state.yummyLibrary]);

  const showcaseItems = useMemo(() => {
    const items: Array<{
      key: string;
      kind: 'torrent' | 'yummy';
      title: string;
      subtitle: string;
      poster?: string;
      status: WatchStatus;
      rightText: string;
      progressRatio: number;
      onOpen: () => void;
    }> = [];

    if (showTorrents) {
      for (const t of state.cachedTorrents) {
        const prog = state.progress[t.hash];
        const status = prog?.status ?? 'watching';
        if (selectedTab !== 'all' && status !== selectedTab) continue;
        const ratio = getTorrentProgressRatio(t, state);
        items.push({
          key: `t-${t.hash}`,
          kind: 'torrent',
          title: t.name || t.title,
          subtitle: t.sourceLabel || 'Торрент',
          poster: t.poster || state.torrentPosters[t.hash],
          status,
          rightText: prog?.customEpisodeCount
            ? `${prog.watchedEpisodes.length}/${prog.customEpisodeCount}`
            : `${prog?.watchedFileIds.length ?? 0}/${t.fileStats.length}`,
          progressRatio: ratio,
          onOpen: () => setDetail({ type: 'torrent', hash: t.hash }),
        });
      }
    }

    if (showYummy) {
      for (const y of state.yummyLibrary) {
        if (selectedTab !== 'all' && y.status !== selectedTab) continue;
        const ratio = y.episodesTotal ? Math.min(1, (y.episodesWatched ?? 0) / y.episodesTotal) : 0;
        items.push({
          key: `y-${y.id}`,
          kind: 'yummy',
          title: y.title,
          subtitle: y.lastDubbing || (y.year ? String(y.year) : 'YummyAnime'),
          poster: y.posterUrl,
          status: y.status,
          rightText: y.rating ? `★ ${y.rating}` : 'Онлайн',
          progressRatio: ratio,
          onOpen: () =>
            setDetail({
              type: 'online',
              animeId: y.id,
              title: y.title,
              posterUrl: y.posterUrl,
            }),
        });
      }
    }

    return items;
  }, [showTorrents, showYummy, state, selectedTab, setDetail]);

  const filterTabs: LibraryTab[] = state.showAllTab
    ? ['watching', 'planned', 'onHold', 'completed', 'all']
    : ['watching', 'planned', 'onHold', 'completed'];

  const totalItems =
    (showTorrents ? state.cachedTorrents.length : 0) +
    (showYummy ? state.yummyLibrary.length : 0);

  return (
    <div className="h-full overflow-y-auto">
      <div className="max-w-[1160px] mx-auto px-6 lg:px-8 py-6 space-y-8">
        {/* Заголовок пространства */}
        <div className="flex flex-wrap items-center justify-between gap-4 pb-5 border-b border-[var(--border-subtle)]">
          <div>
            <h1 className="text-[26px] font-semibold tracking-tight text-[var(--text-primary)] leading-tight">
              {workspaceTitle}
            </h1>
            <p className="text-[13px] text-[var(--text-muted)] mt-1">
              {showcaseItems.length === 0
                ? `В разделе «${TAB_LABELS[selectedTab]}» пока пусто`
                : `${TAB_LABELS[selectedTab]} · ${showcaseItems.length}`}
              {showTorrents && (
                <>
                  <span className="mx-2" aria-hidden="true">·</span>
                  <span className="font-mono-tabular">
                    {torrServerStatus.connected
                      ? `TorrServer подключён (${state.cacheSizeMB} МБ RAM)`
                      : 'TorrServer не запущен — настройка в «Системе»'}
                  </span>
                </>
              )}
            </p>
          </div>

          <div className="flex items-center gap-2 shrink-0">
            {showTorrents && (
              <label className="inline-flex items-center gap-2 h-9 px-3.5 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[13px] font-medium text-[var(--text-primary)] hover:border-[var(--border-hover)] transition-colors cursor-pointer whitespace-nowrap">
                <Upload size={15} />
                <span>Открыть видео</span>
                <input
                  type="file"
                  accept="video/*,.mkv,.mp4,.webm,.mov,.m3u8"
                  multiple
                  className="hidden"
                  onChange={(e) => {
                    if (e.target.files) addLocalVideoFiles(e.target.files);
                    e.target.value = '';
                  }}
                />
              </label>
            )}
            <button
              type="button"
              onClick={() =>
                openSearch(state.activeWorkspace === 'yummyanime' ? 'catalog' : 'torrents')
              }
              className={`inline-flex items-center gap-2 h-9 px-4 rounded-lg text-[13px] font-medium text-white transition-opacity hover:opacity-90 whitespace-nowrap ${
                state.activeWorkspace === 'yummyanime'
                  ? 'bg-[var(--yummy-accent)]'
                  : 'bg-[var(--torrent-accent)]'
              }`}
            >
              <Search size={15} />
              <span>Найти аниме</span>
            </button>
          </div>
        </div>

        {/* Баннер быстрой настройки TorrServer, если он не подключен */}
        {showTorrents && !torrServerStatus.connected && (
          <div className="flex flex-wrap items-center justify-between gap-4 px-4 py-3.5 rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)]">
            <div className="flex items-center gap-3 min-w-0">
              <div className="w-9 h-9 rounded-lg bg-[var(--torrent-accent)]/12 text-[var(--torrent-accent)] flex items-center justify-center shrink-0">
                <Server size={18} />
              </div>
              <div className="min-w-0">
                <div className="text-[13px] font-semibold text-[var(--text-primary)]">
                  Просмотр торрентов идёт прямо в браузере через TorrServer
                </div>
                <div className="text-[12px] text-[var(--text-muted)]">
                  Запустите TorrServer на macOS, Windows или Linux (порт 18095 / 8090) — либо откройте локальный видеофайл.
                </div>
              </div>
            </div>
            <button
              type="button"
              onClick={() => setDetail({ type: 'settings' })}
              className="h-8 px-3.5 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[12px] font-medium text-[var(--text-primary)] hover:border-[var(--border-hover)] whitespace-nowrap shrink-0"
            >
              Подключить TorrServer
            </button>
          </div>
        )}

        {/* Пустое состояние */}
        {totalItems === 0 ? (
          <div className="py-20 text-center">
            <h2 className="text-[18px] font-semibold text-[var(--text-primary)]">
              Пока нет добавленных тайтлов
            </h2>
            <p className="text-[13px] text-[var(--text-muted)] mt-2 max-w-md mx-auto">
              Откройте поиск, чтобы добавить раздачу через TorrServer или включить онлайн-просмотр с YummyAnime прямо в браузере.
            </p>
            <button
              type="button"
              onClick={() => openSearch('torrents')}
              className="mt-5 inline-flex items-center gap-2 h-10 px-5 rounded-lg bg-[var(--torrent-accent)] text-white text-[13px] font-medium hover:opacity-90"
            >
              <Search size={15} />
              <span>Открыть поиск</span>
            </button>
          </div>
        ) : (
          <>
            {/* Блок «Продолжить просмотр» */}
            {(continueTorrents.length > 0 || continueYummy.length > 0) && (
              <section className="space-y-3.5">
                <h2 className="text-[17px] font-semibold text-[var(--text-primary)]">
                  Продолжить просмотр
                </h2>
                <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
                  {continueTorrents.map((item) => {
                    const prog = state.progress[item.hash];
                    const ratio = getTorrentProgressRatio(item, state);
                    const ep = prog?.lastEpisode ?? 1;
                    const stopTime = prog?.lastPositionSeconds
                      ? ` · ${formatTime(prog.lastPositionSeconds)}`
                      : '';
                    return (
                      <div
                        key={`ct-${item.hash}`}
                        className="flex gap-3.5 p-3 rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)] hover:border-[var(--border-hover)] transition-colors"
                      >
                        <button
                          type="button"
                          onClick={() => setDetail({ type: 'torrent', hash: item.hash })}
                          className="shrink-0"
                        >
                          <PosterImage
                            src={item.poster || state.torrentPosters[item.hash]}
                            alt={item.title}
                            className="w-[74px] h-[104px] rounded-lg"
                          />
                        </button>
                        <div className="min-w-0 flex-1 flex flex-col justify-between py-0.5">
                          <div>
                            <button
                              type="button"
                              onClick={() => setDetail({ type: 'torrent', hash: item.hash })}
                              className="text-left text-[14px] font-semibold text-[var(--text-primary)] hover:text-[var(--torrent-accent)] transition-colors line-clamp-2 leading-snug"
                            >
                              {item.name || item.title}
                            </button>
                            <div className="text-[12px] text-[var(--text-muted)] font-mono-tabular mt-1">
                              Серия {ep}
                              {stopTime}
                            </div>
                          </div>

                          <div className="space-y-2 mt-2">
                            <div className="h-1 rounded-full bg-black/10 dark:bg-white/10 overflow-hidden">
                              <div
                                className="h-full rounded-full bg-[var(--torrent-accent)]"
                                style={{ width: `${Math.round(ratio * 100)}%` }}
                              />
                            </div>
                            <button
                              type="button"
                              onClick={() =>
                                openInBrowserPlayer(
                                  item,
                                  prog?.lastFileId ?? item.fileStats[0]?.id ?? 1,
                                  prog?.lastPositionSeconds ?? 0
                                )
                              }
                              className="inline-flex items-center gap-1.5 h-8 px-3 rounded-lg bg-[var(--torrent-accent)] text-white text-[12px] font-medium hover:opacity-90 whitespace-nowrap"
                            >
                              <Play size={12} fill="currentColor" />
                              <span>Смотреть</span>
                            </button>
                          </div>
                        </div>
                      </div>
                    );
                  })}

                  {continueYummy.map((entry) => {
                    const ratio = entry.episodesTotal
                      ? Math.min(1, (entry.episodesWatched ?? 0) / entry.episodesTotal)
                      : 0;
                    return (
                      <div
                        key={`cy-${entry.id}`}
                        className="flex gap-3.5 p-3 rounded-xl bg-[var(--surface)] border border-[var(--border-subtle)] hover:border-[var(--border-hover)] transition-colors"
                      >
                        <button
                          type="button"
                          onClick={() =>
                            setDetail({
                              type: 'online',
                              animeId: entry.id,
                              title: entry.title,
                              posterUrl: entry.posterUrl,
                            })
                          }
                          className="shrink-0"
                        >
                          <PosterImage
                            src={entry.posterUrl}
                            alt={entry.title}
                            className="w-[74px] h-[104px] rounded-lg"
                          />
                        </button>
                        <div className="min-w-0 flex-1 flex flex-col justify-between py-0.5">
                          <div>
                            <button
                              type="button"
                              onClick={() =>
                                setDetail({
                                  type: 'online',
                                  animeId: entry.id,
                                  title: entry.title,
                                  posterUrl: entry.posterUrl,
                                })
                              }
                              className="text-left text-[14px] font-semibold text-[var(--text-primary)] hover:text-[var(--yummy-accent)] transition-colors line-clamp-2 leading-snug"
                            >
                              {entry.title}
                            </button>
                            <div className="text-[12px] text-[var(--text-muted)] mt-1 truncate">
                              {entry.lastDubbing || 'YummyAnime'} · Сер. {entry.lastEpisode ?? 1}
                            </div>
                          </div>

                          <div className="space-y-2 mt-2">
                            <div className="h-1 rounded-full bg-black/10 dark:bg-white/10 overflow-hidden">
                              <div
                                className="h-full rounded-full bg-[var(--yummy-accent)]"
                                style={{ width: `${Math.round(ratio * 100)}%` }}
                              />
                            </div>
                            <button
                              type="button"
                              onClick={() =>
                                setDetail({
                                  type: 'online',
                                  animeId: entry.id,
                                  title: entry.title,
                                  posterUrl: entry.posterUrl,
                                })
                              }
                              className="inline-flex items-center gap-1.5 h-8 px-3 rounded-lg bg-[var(--yummy-accent)] text-white text-[12px] font-medium hover:opacity-90 whitespace-nowrap"
                            >
                              <Play size={12} fill="currentColor" />
                              <span>Онлайн</span>
                            </button>
                          </div>
                        </div>
                      </div>
                    );
                  })}
                </div>
              </section>
            )}

            {/* Блок «Витрина» */}
            <section className="space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <h2 className="text-[17px] font-semibold text-[var(--text-primary)]">
                  Витрина
                </h2>
                <div className="flex items-center gap-1 p-1 rounded-lg bg-[var(--surface)] border border-[var(--border-subtle)] overflow-x-auto">
                  {filterTabs.map((tab) => {
                    const active = selectedTab === tab;
                    return (
                      <button
                        key={tab}
                        type="button"
                        onClick={() => setSelectedTab(tab)}
                        className={`px-3 py-1 rounded-md text-[12px] font-medium transition-colors whitespace-nowrap shrink-0 ${
                          active
                            ? 'bg-[var(--surface-elevated)] text-[var(--text-primary)] border border-[var(--border-subtle)]'
                            : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
                        }`}
                      >
                        {TAB_LABELS[tab]}
                      </button>
                    );
                  })}
                </div>
              </div>

              {showcaseItems.length === 0 ? (
                <div className="py-12 rounded-xl border border-dashed border-[var(--border-subtle)] text-center text-[13px] text-[var(--text-muted)]">
                  В категории «{TAB_LABELS[selectedTab]}» пока нет тайтлов.
                </div>
              ) : (
                <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 xl:grid-cols-5 gap-4">
                  {showcaseItems.map((card) => (
                    <button
                      key={card.key}
                      type="button"
                      onClick={card.onOpen}
                      className="group text-left flex flex-col gap-2"
                    >
                      <div className="relative aspect-[3/4] w-full rounded-xl overflow-hidden bg-[var(--surface)] border border-[var(--border-subtle)]">
                        <PosterImage
                          src={card.poster}
                          alt={card.title}
                          className="w-full h-full transition-transform duration-200 group-hover:scale-[1.03]"
                        />
                        <div className="absolute inset-x-0 bottom-0 h-16 bg-gradient-to-t from-black/80 via-black/35 to-transparent" />
                        <div className="absolute inset-x-2.5 bottom-2 flex items-center justify-between text-[11px] font-medium text-white">
                          <span>{STATUS_LABELS[card.status]}</span>
                          <span className="font-mono-tabular opacity-90">{card.rightText}</span>
                        </div>
                        {card.progressRatio > 0 && (
                          <div className="absolute inset-x-0 bottom-0 h-0.5 bg-white/25">
                            <div
                              className="h-full"
                              style={{
                                width: `${Math.round(card.progressRatio * 100)}%`,
                                backgroundColor: STATUS_COLORS[card.status],
                              }}
                            />
                          </div>
                        )}
                      </div>
                      <div className="min-w-0">
                        <div className="text-[13px] font-semibold text-[var(--text-primary)] truncate group-hover:text-[var(--torrent-accent)] transition-colors">
                          {card.title}
                        </div>
                        <div className="text-[11.5px] text-[var(--text-muted)] truncate mt-0.5">
                          {card.subtitle}
                        </div>
                      </div>
                    </button>
                  ))}
                </div>
              )}
            </section>
          </>
        )}
      </div>
    </div>
  );
}
