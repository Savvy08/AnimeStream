import React, { useEffect, useState } from 'react';
import {
  Search,
  X,
  Plus,
  BookmarkPlus,
  RefreshCw,
  Link2,
  Upload,
  Play,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { CatalogAnime, PROVIDER_META, SearchResult } from '../types';
import {
  INITIAL_DEMO_SEARCH_RESULTS,
  INITIAL_FALLBACK_CATALOG,
} from '../lib/fallbackCatalog';
import { extractQualityTags, formatBytes, getErrorMessage } from '../lib/helpers';
import { PosterImage } from './BrandMark';

export function SearchSheetView() {
  const {
    state,
    searchModalOpen,
    setSearchModalOpen,
    searchInitialMode,
    setDetail,
    addTorrentFromMagnet,
    addOrUpdateTorrent,
    addLocalVideoFiles,
    addPlannedAnime,
    addYummyEntry,
    addLog,
    showToast,
  } = useApp();

  const [mode, setMode] = useState<'catalog' | 'torrents' | 'direct'>(searchInitialMode);
  const [query, setQuery] = useState('');
  const [loading, setLoading] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const [catalogItems, setCatalogItems] = useState<CatalogAnime[]>(INITIAL_FALLBACK_CATALOG);
  const [torrentResults, setTorrentResults] = useState<SearchResult[]>(INITIAL_DEMO_SEARCH_RESULTS);

  const [magnetInput, setMagnetInput] = useState('');
  const [directUrl, setDirectUrl] = useState('');
  const [directTitle, setDirectTitle] = useState('');

  useEffect(() => {
    if (searchModalOpen) {
      setMode(searchInitialMode);
      setNotice(null);
    }
  }, [searchModalOpen, searchInitialMode]);

  useEffect(() => {
    if (!searchModalOpen) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setSearchModalOpen(false);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [searchModalOpen, setSearchModalOpen]);

  if (!searchModalOpen) return null;

  const runSearch = async (e?: React.FormEvent) => {
    e?.preventDefault();
    const q = query.trim();
    if (!q) return;
    setLoading(true);
    setNotice(null);

    if (mode === 'catalog') {
      try {
        const res = await fetch(
          `/api/metadata/search?q=${encodeURIComponent(q)}&provider=${state.metadataProvider}`
        );
        const data = (await res.json()) as {
          items?: CatalogAnime[];
          source?: string;
          error?: string;
        };
        if (res.ok && Array.isArray(data.items) && data.items.length > 0) {
          setCatalogItems(data.items);
          addLog('info', 'Поиск', `Каталог (${state.metadataProvider}): найдено ${data.items.length}`);
        } else {
          const filtered = INITIAL_FALLBACK_CATALOG.filter(
            (i) =>
              i.title.toLowerCase().includes(q.toLowerCase()) ||
              (i.originalTitle || '').toLowerCase().includes(q.toLowerCase())
          );
          setCatalogItems(filtered.length > 0 ? filtered : INITIAL_FALLBACK_CATALOG);
          setNotice(data.error || 'Показан резервный локальный каталог.');
        }
      } catch (err) {
        setCatalogItems(INITIAL_FALLBACK_CATALOG);
        setNotice(`Показан резервный каталог (${getErrorMessage(err)})`);
      } finally {
        setLoading(false);
      }
      return;
    }

    if (mode === 'torrents') {
      try {
        const res = await fetch(
          `/api/torrents/search?q=${encodeURIComponent(q)}&jacredUrl=${encodeURIComponent(state.jacredUrl)}`
        );
        const data = (await res.json()) as {
          items?: SearchResult[];
          error?: string;
        };
        if (res.ok && Array.isArray(data.items) && data.items.length > 0) {
          setTorrentResults(data.items);
          addLog('info', 'Поиск', `Раздачи: найдено ${data.items.length}`);
        } else {
          setTorrentResults(INITIAL_DEMO_SEARCH_RESULTS);
          setNotice(data.error || 'Трекеры недоступны — показаны демонстрационные раздачи.');
        }
      } catch (err) {
        setTorrentResults(INITIAL_DEMO_SEARCH_RESULTS);
        setNotice(`Трекеры недоступны (${getErrorMessage(err)}). Показан резервный список.`);
      } finally {
        setLoading(false);
      }
    }
  };

  const handleAddMagnet = async () => {
    const val = magnetInput.trim();
    if (!val.startsWith('magnet:?')) {
      showToast('Введите корректную magnet-ссылку (начинается с magnet:?)', true);
      return;
    }
    const created = await addTorrentFromMagnet(val, directTitle.trim() || undefined);
    if (created) {
      setMagnetInput('');
      setDirectTitle('');
      setSearchModalOpen(false);
    }
  };

  const handleAddDirectUrl = () => {
    const raw = directUrl.trim();
    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
      showToast('Введите корректный http/https адрес видеопотока (.mp4, .m3u8, .webm)', true);
      return;
    }
    const hash = `url-${Date.now().toString(36)}`;
    const title = directTitle.trim() || raw.split('/').pop()?.split('?')[0] || 'Прямой поток';
    addOrUpdateTorrent({
      hash,
      title,
      torrentSize: 0,
      statString: 'Прямой видеопоток (встроенный плеер)',
      sourceLabel: 'URL',
      timestamp: Math.floor(Date.now() / 1000),
      fileStats: [{ id: 1, path: title, length: 0, episodeNumber: 1, directUrl: raw }],
    });
    setDetail({ type: 'torrent', hash });
    setDirectUrl('');
    setDirectTitle('');
    setSearchModalOpen(false);
    showToast('Поток добавлен в библиотеку');
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-start justify-center bg-black/55 p-4 pt-12 overflow-y-auto"
      onClick={() => setSearchModalOpen(false)}
    >
      <div
        onClick={(e) => e.stopPropagation()}
        className="w-full max-w-3xl rounded-2xl border border-[var(--border-subtle)] bg-[var(--surface)] shadow-2xl overflow-hidden flex flex-col max-h-[82vh]"
      >
        {/* Шапка */}
        <div className="px-5 pt-4 pb-3 border-b border-[var(--border-subtle)] flex items-center justify-between gap-4">
          <div className="flex items-center gap-2 min-w-0">
            <h2 className="text-[16px] font-semibold text-[var(--text-primary)]">
              Поиск и добавление
            </h2>
            <span className="text-[12px] text-[var(--text-muted)] hidden sm:inline">
              · {PROVIDER_META[state.metadataProvider].title}
            </span>
          </div>
          <button
            type="button"
            onClick={() => setSearchModalOpen(false)}
            aria-label="Закрыть"
            className="w-8 h-8 rounded-lg flex items-center justify-center text-[var(--text-muted)] hover:text-[var(--text-primary)] hover:bg-[var(--surface-elevated)]"
          >
            <X size={16} />
          </button>
        </div>

        {/* Переключатель режимов */}
        <div className="px-5 pt-3 pb-2 flex flex-wrap items-center justify-between gap-3">
          <div className="inline-flex items-center gap-1 p-1 rounded-lg bg-[var(--canvas)] border border-[var(--border-subtle)]">
            <button
              type="button"
              onClick={() => setMode('torrents')}
              className={`px-3 py-1 rounded-md text-[12px] font-medium transition-colors whitespace-nowrap ${
                mode === 'torrents'
                  ? 'bg-[var(--surface)] text-[var(--text-primary)] shadow-sm'
                  : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
              }`}
            >
              Раздачи (TorrServer)
            </button>
            <button
              type="button"
              onClick={() => setMode('catalog')}
              className={`px-3 py-1 rounded-md text-[12px] font-medium transition-colors whitespace-nowrap ${
                mode === 'catalog'
                  ? 'bg-[var(--surface)] text-[var(--text-primary)] shadow-sm'
                  : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
              }`}
            >
              Каталог ({PROVIDER_META[state.metadataProvider].title})
            </button>
            <button
              type="button"
              onClick={() => setMode('direct')}
              className={`px-3 py-1 rounded-md text-[12px] font-medium transition-colors whitespace-nowrap ${
                mode === 'direct'
                  ? 'bg-[var(--surface)] text-[var(--text-primary)] shadow-sm'
                  : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
              }`}
            >
              Magnet / URL / Файл
            </button>
          </div>
        </div>

        {/* Форма поиска */}
        {mode !== 'direct' && (
          <form onSubmit={runSearch} className="px-5 py-2 flex items-center gap-2">
            <div className="relative flex-1 min-w-0">
              <Search
                size={15}
                className="absolute left-3 top-1/2 -translate-y-1/2 text-[var(--text-muted)]"
              />
              <input
                type="text"
                autoFocus
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder={
                  mode === 'torrents'
                    ? 'Поиск раздач (JacRed / Nyaa)…'
                    : `Поиск в ${PROVIDER_META[state.metadataProvider].title}…`
                }
                className="w-full h-10 pl-9 pr-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[13px] text-[var(--text-primary)] outline-none focus:border-[var(--torrent-accent)]"
              />
            </div>
            <button
              type="submit"
              disabled={loading || !query.trim()}
              className="h-10 px-4 rounded-lg bg-[var(--torrent-accent)] text-white text-[13px] font-medium hover:opacity-90 disabled:opacity-50 inline-flex items-center gap-1.5 whitespace-nowrap"
            >
              {loading && <RefreshCw size={14} className="animate-spin" />}
              <span>Найти</span>
            </button>
          </form>
        )}

        {notice && (
          <div className="mx-5 mt-1 px-3 py-2 rounded-lg bg-amber-500/10 border border-amber-500/25 text-[12px] text-amber-700 dark:text-amber-300">
            {notice}
          </div>
        )}

        {/* Результаты */}
        <div className="flex-1 overflow-y-auto px-5 py-4 space-y-2.5">
          {mode === 'torrents' &&
            torrentResults.map((res) => {
              const tags = extractQualityTags(res.title);
              return (
                <div
                  key={res.id}
                  className="flex items-center justify-between gap-3 p-3 rounded-xl border border-[var(--border-subtle)] bg-[var(--surface-elevated)] hover:border-[var(--border-hover)] transition-colors"
                >
                  <div className="min-w-0 flex-1">
                    <div className="text-[13px] font-medium text-[var(--text-primary)] line-clamp-2 leading-snug">
                      {res.title}
                    </div>
                    <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5 mt-1 text-[11.5px] font-mono-tabular text-[var(--text-muted)]">
                      <span className="font-sans font-medium text-[var(--torrent-accent)]">
                        {res.tracker}
                      </span>
                      {tags.length > 0 && (
                        <>
                          <span>·</span>
                          <span>{tags.join(' ')}</span>
                        </>
                      )}
                      {res.size > 0 && (
                        <>
                          <span>·</span>
                          <span>{formatBytes(res.size)}</span>
                        </>
                      )}
                      <span>·</span>
                      <span className="text-[#29B861]">S:{res.seed}</span>
                      <span>P:{res.peer}</span>
                    </div>
                  </div>
                  <button
                    type="button"
                    onClick={async () => {
                      await addTorrentFromMagnet(res.magnet, res.title, res.poster);
                      setSearchModalOpen(false);
                    }}
                    className="inline-flex items-center gap-1.5 h-8 px-3 rounded-lg bg-[var(--torrent-accent)] text-white text-[12px] font-medium hover:opacity-90 shrink-0 whitespace-nowrap"
                  >
                    <Plus size={14} />
                    <span>Добавить</span>
                  </button>
                </div>
              );
            })}

          {mode === 'catalog' &&
            catalogItems.map((anime) => (
              <div
                key={`${anime.provider}-${anime.id}`}
                className="flex gap-3.5 p-3 rounded-xl border border-[var(--border-subtle)] bg-[var(--surface-elevated)] hover:border-[var(--border-hover)] transition-colors"
              >
                <PosterImage
                  src={anime.posterUrl}
                  alt={anime.title}
                  className="w-14 h-20 rounded-lg shrink-0"
                />
                <div className="min-w-0 flex-1 flex flex-col justify-between gap-2">
                  <div>
                    <div className="text-[14px] font-semibold text-[var(--text-primary)] truncate">
                      {anime.title}
                    </div>
                    <div className="text-[11.5px] font-mono-tabular text-[var(--text-muted)] mt-0.5">
                      {[
                        anime.year,
                        anime.kind,
                        anime.episodes ? `${anime.episodes} сер.` : null,
                        anime.score ? `★ ${anime.score}` : null,
                      ]
                        .filter(Boolean)
                        .join(' · ')}
                    </div>
                    {anime.description && (
                      <p className="text-[12px] text-[var(--text-secondary)] line-clamp-2 mt-1">
                        {anime.description}
                      </p>
                    )}
                  </div>
                  <div className="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      onClick={() => {
                        addYummyEntry({
                          id: anime.id,
                          title: anime.title,
                          englishTitle: anime.originalTitle,
                          posterUrl: anime.posterUrl,
                          year: anime.year ? Number(anime.year) : undefined,
                          rating: anime.score ? Number(anime.score) : undefined,
                          episodesTotal: anime.episodes,
                          status: 'watching',
                          updatedAt: new Date().toISOString(),
                          description: anime.description,
                          genres: anime.genres,
                        });
                        setDetail({
                          type: 'online',
                          animeId: anime.id,
                          title: anime.title,
                          posterUrl: anime.posterUrl,
                        });
                        setSearchModalOpen(false);
                      }}
                      className="inline-flex items-center gap-1.5 h-7 px-3 rounded-md bg-[var(--yummy-accent)] text-white text-[12px] font-medium hover:opacity-90"
                    >
                      <Play size={12} fill="currentColor" />
                      <span>Смотреть онлайн</span>
                    </button>
                    <button
                      type="button"
                      onClick={() => {
                        addPlannedAnime({
                          id: `plan-${anime.id}`,
                          title: anime.title,
                          posterUrl: anime.posterUrl,
                          year: anime.year,
                          score: anime.score,
                          episodes: anime.episodes,
                          addedAt: new Date().toISOString(),
                        });
                      }}
                      className="inline-flex items-center gap-1.5 h-7 px-3 rounded-md border border-[var(--border-subtle)] bg-[var(--surface)] text-[12px] font-medium text-[var(--text-primary)] hover:border-[var(--border-hover)]"
                    >
                      <BookmarkPlus size={13} />
                      <span>В планы</span>
                    </button>
                    <button
                      type="button"
                      onClick={() => {
                        setMode('torrents');
                        setQuery(anime.title);
                      }}
                      className="h-7 px-3 rounded-md border border-[var(--border-subtle)] bg-[var(--surface)] text-[12px] font-medium text-[var(--torrent-accent)] hover:border-[var(--border-hover)]"
                    >
                      Найти торрент
                    </button>
                  </div>
                </div>
              </div>
            ))}

          {mode === 'direct' && (
            <div className="space-y-5">
              <div className="p-4 rounded-xl border border-[var(--border-subtle)] bg-[var(--surface-elevated)] space-y-3">
                <div className="flex items-center gap-2 text-[13.5px] font-semibold text-[var(--text-primary)]">
                  <Link2 size={15} className="text-[var(--torrent-accent)]" />
                  <span>Добавить magnet-ссылку в TorrServer</span>
                </div>
                <input
                  type="text"
                  value={directTitle}
                  onChange={(e) => setDirectTitle(e.target.value)}
                  placeholder="Название (необязательно)"
                  className="w-full h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[13px] text-[var(--text-primary)] outline-none"
                />
                <input
                  type="text"
                  value={magnetInput}
                  onChange={(e) => setMagnetInput(e.target.value)}
                  placeholder="magnet:?xt=urn:btih:..."
                  className="w-full h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[12.5px] font-mono-tabular text-[var(--text-primary)] outline-none"
                />
                <button
                  type="button"
                  onClick={handleAddMagnet}
                  className="h-9 px-4 rounded-lg bg-[var(--torrent-accent)] text-white text-[13px] font-medium hover:opacity-90"
                >
                  Добавить раздачу
                </button>
              </div>

              <div className="p-4 rounded-xl border border-[var(--border-subtle)] bg-[var(--surface-elevated)] space-y-3">
                <div className="text-[13.5px] font-semibold text-[var(--text-primary)]">
                  Прямая ссылка на видео (.mp4 / .m3u8 / .webm)
                </div>
                <input
                  type="text"
                  value={directUrl}
                  onChange={(e) => setDirectUrl(e.target.value)}
                  placeholder="https://example.com/episode.m3u8"
                  className="w-full h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[12.5px] font-mono-tabular text-[var(--text-primary)] outline-none"
                />
                <button
                  type="button"
                  onClick={handleAddDirectUrl}
                  className="h-9 px-4 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface)] text-[13px] font-medium text-[var(--text-primary)] hover:border-[var(--border-hover)]"
                >
                  Открыть во встроенном плеере
                </button>
              </div>

              <label className="flex flex-col items-center justify-center gap-2 p-6 rounded-xl border border-dashed border-[var(--border-hover)] bg-[var(--canvas)] hover:bg-[var(--surface-elevated)] cursor-pointer transition-colors text-center">
                <Upload size={22} className="text-[var(--torrent-accent)]" />
                <span className="text-[13px] font-medium text-[var(--text-primary)]">
                  Выберите локальные видеофайлы (.mp4, .mkv, .webm, .mov)
                </span>
                <span className="text-[11.5px] text-[var(--text-muted)]">
                  Или просто перетащите их в окно браузера
                </span>
                <input
                  type="file"
                  accept="video/*,.mp4,.mkv,.webm,.mov,.m3u8"
                  multiple
                  className="hidden"
                  onChange={(e) => {
                    if (e.target.files) {
                      addLocalVideoFiles(e.target.files);
                      setSearchModalOpen(false);
                    }
                    e.target.value = '';
                  }}
                />
              </label>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
