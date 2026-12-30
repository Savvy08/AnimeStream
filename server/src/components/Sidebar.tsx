import React, { useMemo, useState } from 'react';
import {
  Search,
  Settings,
  Plus,
  Home,
  User,
  Bookmark,
  Trash2,
  ArrowUpDown,
  Server,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import {
  LibrarySortOrder,
  LibraryTab,
  SORT_ORDER_LABELS,
  STATUS_COLORS,
  STATUS_LABELS,
  TAB_LABELS,
} from '../types';
import { getTorrentProgressRatio } from '../lib/helpers';
import { PosterImage, TorrentGlyph, YummyGlyph } from './BrandMark';
import { YummyProfilePopover } from './YummyProfilePopover';

export function Sidebar() {
  const {
    state,
    detail,
    setDetail,
    selectedTab,
    setSelectedTab,
    sidebarQuery,
    setSidebarQuery,
    openSearch,
    updateState,
    torrServerStatus,
    removePlannedAnime,
    removeBookmark,
  } = useApp();

  const [profileOpen, setProfileOpen] = useState(false);

  const visibleTabs: LibraryTab[] = state.showAllTab
    ? ['watching', 'planned', 'onHold', 'completed', 'all']
    : ['watching', 'planned', 'onHold', 'completed'];

  const showTorrents = state.combineWorkspaces || state.activeWorkspace === 'torrents';
  const showYummy = state.combineWorkspaces || state.activeWorkspace === 'yummyanime';

  const filteredTorrents = useMemo(() => {
    if (!showTorrents) return [];
    const q = sidebarQuery.trim().toLowerCase();
    const list = state.cachedTorrents.filter((t) => {
      const status = state.progress[t.hash]?.status ?? 'watching';
      const matchesTab = selectedTab === 'all' || status === selectedTab;
      const matchesQuery = !q || t.title.toLowerCase().includes(q) || (t.name || '').toLowerCase().includes(q);
      return matchesTab && matchesQuery;
    });
    return [...list].sort((a, b) => {
      switch (state.sortOrder) {
        case 'title':
          return a.title.localeCompare(b.title, 'ru');
        case 'progress':
          return getTorrentProgressRatio(b, state) - getTorrentProgressRatio(a, state);
        case 'rating':
          return (b.connectedSeeders ?? 0) - (a.connectedSeeders ?? 0);
        case 'updatedAt':
        default: {
          const ta = Date.parse(state.progress[a.hash]?.updatedAt || '') || (a.timestamp || 0) * 1000;
          const tb = Date.parse(state.progress[b.hash]?.updatedAt || '') || (b.timestamp || 0) * 1000;
          return tb - ta;
        }
      }
    });
  }, [showTorrents, state, selectedTab, sidebarQuery]);

  const filteredYummy = useMemo(() => {
    if (!showYummy) return [];
    const q = sidebarQuery.trim().toLowerCase();
    const list = state.yummyLibrary.filter((y) => {
      const matchesTab = selectedTab === 'all' || y.status === selectedTab;
      const matchesQuery =
        !q ||
        y.title.toLowerCase().includes(q) ||
        (y.englishTitle || '').toLowerCase().includes(q);
      return matchesTab && matchesQuery;
    });
    return [...list].sort((a, b) => {
      switch (state.sortOrder) {
        case 'title':
          return a.title.localeCompare(b.title, 'ru');
        case 'rating':
          return (b.rating ?? 0) - (a.rating ?? 0);
        case 'progress': {
          const pa = a.episodesTotal ? (a.episodesWatched ?? 0) / a.episodesTotal : 0;
          const pb = b.episodesTotal ? (b.episodesWatched ?? 0) / b.episodesTotal : 0;
          return pb - pa;
        }
        case 'updatedAt':
        default:
          return Date.parse(b.updatedAt || '') - Date.parse(a.updatedAt || '');
      }
    });
  }, [showYummy, state, selectedTab, sidebarQuery]);

  const filteredPlans = useMemo(() => {
    if (!showTorrents || (selectedTab !== 'planned' && selectedTab !== 'all')) return [];
    const q = sidebarQuery.trim().toLowerCase();
    return state.plannedAnimes.filter((p) => !q || p.title.toLowerCase().includes(q));
  }, [showTorrents, selectedTab, sidebarQuery, state.plannedAnimes]);

  const filteredBookmarks = useMemo(() => {
    if (selectedTab !== 'all' && selectedTab !== 'watching') return [];
    const q = sidebarQuery.trim().toLowerCase();
    return state.bookmarks.filter((b) => !q || b.title.toLowerCase().includes(q));
  }, [selectedTab, sidebarQuery, state.bookmarks]);

  const nextSort = () => {
    const order: LibrarySortOrder[] = ['updatedAt', 'title', 'rating', 'progress'];
    const idx = order.indexOf(state.sortOrder);
    const next = order[(idx + 1) % order.length];
    updateState((prev) => ({ ...prev, sortOrder: next }));
  };

  return (
    <>
      <aside className="w-[280px] shrink-0 h-full flex flex-col bg-[var(--sidebar)] border-r border-[var(--border-subtle)] select-none">
        {/* Верхняя шапка приложения */}
        <div className="px-3.5 pt-3.5 pb-2.5 flex items-center justify-between gap-2">
          <button
            type="button"
            onClick={() => setDetail({ type: 'home' })}
            className="flex items-center min-w-0 text-left group"
          >
            <span className="text-[16px] font-semibold tracking-tight text-[var(--text-primary)] whitespace-nowrap truncate">
              AnimeStream
            </span>
          </button>

          <div className="flex items-center gap-1 shrink-0">
            <button
              type="button"
              onClick={() => setDetail({ type: 'home' })}
              title="Витрина"
              aria-label="Витрина"
              className={`w-8 h-8 rounded-lg flex items-center justify-center transition-colors ${
                detail.type === 'home'
                  ? 'bg-[var(--surface)] text-[var(--text-primary)] border border-[var(--border-subtle)]'
                  : 'text-[var(--text-muted)] hover:text-[var(--text-primary)] hover:bg-[var(--surface-elevated)]'
              }`}
            >
              <Home size={15} />
            </button>
            <button
              type="button"
              onClick={() => setProfileOpen(true)}
              title="Профиль YummyAnime"
              aria-label="Профиль YummyAnime"
              className="w-8 h-8 rounded-lg flex items-center justify-center text-[var(--text-muted)] hover:text-[var(--yummy-accent)] hover:bg-[var(--surface-elevated)] transition-colors"
            >
              <User size={15} />
            </button>
          </div>
        </div>

        {/* Переключатель пространств: Торренты / YummyAnime */}
        {!state.combineWorkspaces && (
          <div className="px-3.5 pb-2.5">
            <div className="grid grid-cols-2 gap-1 p-1 rounded-xl bg-[var(--canvas)] border border-[var(--border-subtle)]">
              <button
                type="button"
                onClick={() => {
                  updateState((prev) => ({ ...prev, activeWorkspace: 'torrents' }));
                  setDetail({ type: 'home' });
                }}
                className={`flex items-center justify-center gap-1.5 py-1.5 px-2 rounded-lg text-[12px] font-medium transition-colors whitespace-nowrap ${
                  state.activeWorkspace === 'torrents'
                    ? 'bg-[var(--surface)] text-[var(--text-primary)] shadow-sm'
                    : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
                }`}
              >
                <TorrentGlyph size={15} />
                <span>Торренты</span>
              </button>
              <button
                type="button"
                onClick={() => {
                  updateState((prev) => ({ ...prev, activeWorkspace: 'yummyanime' }));
                  setDetail({ type: 'home' });
                }}
                className={`flex items-center justify-center gap-1.5 py-1.5 px-2 rounded-lg text-[12px] font-medium transition-colors whitespace-nowrap ${
                  state.activeWorkspace === 'yummyanime'
                    ? 'bg-[var(--surface)] text-[var(--text-primary)] shadow-sm'
                    : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
                }`}
              >
                <YummyGlyph size={15} />
                <span>YummyAnime</span>
              </button>
            </div>
          </div>
        )}

        {/* Поиск + добавить */}
        <div className="px-3.5 pb-2.5 flex items-center gap-1.5">
          <div className="relative flex-1 min-w-0">
            <Search
              size={14}
              className="absolute left-2.5 top-1/2 -translate-y-1/2 text-[var(--text-muted)] pointer-events-none"
            />
            <input
              type="text"
              value={sidebarQuery}
              onChange={(e) => setSidebarQuery(e.target.value)}
              placeholder="Фильтр по списку…"
              className="w-full h-8 pl-8 pr-2.5 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[12px] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none focus:border-[var(--torrent-accent)]"
            />
          </div>
          <button
            type="button"
            onClick={() =>
              openSearch(state.activeWorkspace === 'yummyanime' ? 'catalog' : 'torrents')
            }
            title="Найти и добавить аниме"
            aria-label="Найти и добавить аниме"
            className="w-8 h-8 rounded-lg flex items-center justify-center shrink-0 bg-[var(--torrent-accent)] text-white hover:opacity-90 transition-opacity"
          >
            <Plus size={16} />
          </button>
        </div>

        {/* Вкладки статусов */}
        <div className="px-3.5 pb-2">
          <div className="flex flex-wrap gap-1">
            {visibleTabs.map((tab) => {
              const active = selectedTab === tab;
              return (
                <button
                  key={tab}
                  type="button"
                  onClick={() => setSelectedTab(tab)}
                  className={`px-2.5 py-1 rounded-md text-[11.5px] font-medium transition-colors whitespace-nowrap shrink-0 ${
                    active
                      ? 'bg-[var(--surface)] text-[var(--text-primary)] border border-[var(--border-subtle)]'
                      : 'text-[var(--text-muted)] hover:text-[var(--text-primary)] hover:bg-[var(--surface-elevated)]'
                  }`}
                >
                  {TAB_LABELS[tab]}
                </button>
              );
            })}
          </div>
        </div>

        {/* Строка сортировки */}
        <div className="px-3.5 pb-2 flex items-center justify-between text-[11px] text-[var(--text-muted)]">
          <span className="font-mono-tabular">
            {filteredTorrents.length + filteredYummy.length + filteredPlans.length} шт.
          </span>
          <button
            type="button"
            onClick={nextSort}
            className="inline-flex items-center gap-1 hover:text-[var(--text-primary)] transition-colors whitespace-nowrap"
          >
            <ArrowUpDown size={11} />
            <span>{SORT_ORDER_LABELS[state.sortOrder]}</span>
          </button>
        </div>

        {/* Список библиотеки */}
        <div className="flex-1 overflow-y-auto px-2.5 pb-3 space-y-1">
          {filteredTorrents.map((item) => {
            const active = detail.type === 'torrent' && detail.hash === item.hash;
            const prog = state.progress[item.hash];
            const status = prog?.status ?? 'watching';
            const ratio = getTorrentProgressRatio(item, state);
            return (
              <button
                key={item.hash}
                type="button"
                onClick={() => setDetail({ type: 'torrent', hash: item.hash })}
                className={`w-full flex items-center gap-2.5 p-1.5 rounded-xl text-left transition-colors border ${
                  active
                    ? 'bg-[var(--surface)] border-[var(--border-subtle)] shadow-sm'
                    : 'border-transparent hover:bg-[var(--surface-elevated)]'
                }`}
              >
                <PosterImage
                  src={item.poster || state.torrentPosters[item.hash]}
                  alt={item.title}
                  className="w-9 h-12 rounded-md shrink-0"
                />
                <div className="min-w-0 flex-1">
                  <div className="text-[12.5px] font-medium text-[var(--text-primary)] truncate">
                    {item.name || item.title}
                  </div>
                  <div className="flex items-center gap-1.5 mt-0.5 text-[11px] text-[var(--text-muted)]">
                    <span style={{ color: STATUS_COLORS[status] }} className="font-medium">
                      {STATUS_LABELS[status]}
                    </span>
                    <span aria-hidden="true">·</span>
                    <span className="font-mono-tabular">
                      {prog?.lastEpisode ? `Сер. ${prog.lastEpisode}` : `${item.fileStats.length} ф.`}
                    </span>
                  </div>
                  <div className="mt-1.5 h-1 rounded-full bg-black/10 dark:bg-white/10 overflow-hidden">
                    <div
                      className="h-full rounded-full transition-all"
                      style={{
                        width: `${Math.round(ratio * 100)}%`,
                        backgroundColor: STATUS_COLORS[status],
                      }}
                    />
                  </div>
                </div>
              </button>
            );
          })}

          {filteredYummy.map((entry) => {
            const active = detail.type === 'online' && detail.animeId === entry.id;
            return (
              <button
                key={`y-${entry.id}`}
                type="button"
                onClick={() =>
                  setDetail({
                    type: 'online',
                    animeId: entry.id,
                    title: entry.title,
                    posterUrl: entry.posterUrl,
                  })
                }
                className={`w-full flex items-center gap-2.5 p-1.5 rounded-xl text-left transition-colors border ${
                  active
                    ? 'bg-[var(--surface)] border-[var(--border-subtle)] shadow-sm'
                    : 'border-transparent hover:bg-[var(--surface-elevated)]'
                }`}
              >
                <PosterImage
                  src={entry.posterUrl}
                  alt={entry.title}
                  className="w-9 h-12 rounded-md shrink-0"
                />
                <div className="min-w-0 flex-1">
                  <div className="text-[12.5px] font-medium text-[var(--text-primary)] truncate">
                    {entry.title}
                  </div>
                  <div className="flex items-center gap-1.5 mt-0.5 text-[11px] text-[var(--text-muted)]">
                    <span className="text-[var(--yummy-accent)] font-medium">Онлайн</span>
                    <span aria-hidden="true">·</span>
                    <span className="font-mono-tabular">
                      {entry.rating ? `★ ${entry.rating}` : entry.year || 'Yummy'}
                    </span>
                  </div>
                  {entry.lastDubbing && (
                    <div className="text-[10.5px] text-[var(--text-muted)] truncate mt-0.5">
                      {entry.lastDubbing}
                    </div>
                  )}
                </div>
              </button>
            );
          })}

          {filteredPlans.length > 0 && (
            <div className="pt-2">
              <div className="px-2 pb-1 text-[11px] font-medium text-[var(--text-muted)]">
                Запланировано
              </div>
              {filteredPlans.map((plan) => (
                <div
                  key={plan.id}
                  className="flex items-center gap-2 px-2 py-1.5 rounded-lg hover:bg-[var(--surface-elevated)] group"
                >
                  <div className="min-w-0 flex-1">
                    <div className="text-[12px] font-medium text-[var(--text-primary)] truncate">
                      {plan.title}
                    </div>
                    <div className="text-[11px] text-[var(--text-muted)] font-mono-tabular">
                      {[plan.year, plan.score ? `★ ${plan.score}` : null]
                        .filter(Boolean)
                        .join(' · ') || 'В планах'}
                    </div>
                  </div>
                  <button
                    type="button"
                    onClick={() => removePlannedAnime(plan.id)}
                    aria-label="Удалить из планов"
                    className="opacity-0 group-hover:opacity-100 p-1 text-[var(--text-muted)] hover:text-red-500 transition-opacity"
                  >
                    <Trash2 size={13} />
                  </button>
                </div>
              ))}
            </div>
          )}

          {filteredBookmarks.length > 0 && (
            <div className="pt-2">
              <div className="px-2 pb-1 text-[11px] font-medium text-[var(--text-muted)]">
                Закладки
              </div>
              {filteredBookmarks.map((bm) => (
                <div
                  key={bm.id}
                  onClick={() => {
                    if (bm.torrentHash) {
                      setDetail({ type: 'torrent', hash: bm.torrentHash });
                    } else if (bm.animeId) {
                      setDetail({
                        type: 'online',
                        animeId: bm.animeId,
                        title: bm.title,
                        posterUrl: bm.posterUrl,
                      });
                    }
                  }}
                  className="flex items-center gap-2 px-2 py-1.5 rounded-lg hover:bg-[var(--surface-elevated)] group cursor-pointer"
                >
                  <Bookmark size={13} className="text-[var(--torrent-accent)] shrink-0" />
                  <div className="min-w-0 flex-1">
                    <div className="text-[12px] text-[var(--text-primary)] truncate">
                      {bm.title}
                    </div>
                    {bm.note && (
                      <div className="text-[10.5px] text-[var(--text-muted)] truncate">
                        {bm.note}
                      </div>
                    )}
                  </div>
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      removeBookmark(bm.id);
                    }}
                    aria-label="Удалить закладку"
                    className="opacity-0 group-hover:opacity-100 p-1 text-[var(--text-muted)] hover:text-red-500 transition-opacity"
                  >
                    <Trash2 size={12} />
                  </button>
                </div>
              ))}
            </div>
          )}

          {filteredTorrents.length === 0 && filteredYummy.length === 0 && filteredPlans.length === 0 && (
            <div className="px-3 py-8 text-center text-[12px] text-[var(--text-muted)]">
              В разделе «{TAB_LABELS[selectedTab]}» пока пусто.
            </div>
          )}
        </div>

        {/* Нижняя панель: TorrServer + Настройки */}
        <div className="px-3 py-2.5 border-t border-[var(--border-subtle)] flex items-center justify-between gap-2">
          <button
            type="button"
            onClick={() => setDetail({ type: 'settings' })}
            className="flex items-center gap-2 min-w-0 text-[12px] text-[var(--text-secondary)] hover:text-[var(--text-primary)] transition-colors"
            title="Настройки подключения TorrServer"
          >
            <Server
              size={14}
              className={
                torrServerStatus.connected
                  ? 'text-[#29B861] shrink-0'
                  : 'text-[var(--text-muted)] shrink-0'
              }
            />
            <span className="truncate font-medium">
              {torrServerStatus.connected
                ? `TorrServer ${state.cacheSizeMB} МБ`
                : 'TorrServer не подключён'}
            </span>
          </button>

          <button
            type="button"
            onClick={() => setDetail({ type: 'settings' })}
            title="Настройки"
            aria-label="Настройки"
            className={`w-8 h-8 rounded-lg flex items-center justify-center shrink-0 transition-colors ${
              detail.type === 'settings'
                ? 'bg-[var(--surface)] text-[var(--text-primary)] border border-[var(--border-subtle)]'
                : 'text-[var(--text-muted)] hover:text-[var(--text-primary)] hover:bg-[var(--surface-elevated)]'
            }`}
          >
            <Settings size={15} />
          </button>
        </div>
      </aside>

      {profileOpen && <YummyProfilePopover onClose={() => setProfileOpen(false)} />}
    </>
  );
}
