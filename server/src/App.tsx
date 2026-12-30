import React, { useState } from 'react';
import { Menu, X, Upload } from 'lucide-react';
import { AppProvider, useApp } from './context/AppContext';
import { Sidebar } from './components/Sidebar';
import { HomeShowcaseView } from './components/HomeShowcaseView';
import { TorrentDetailView } from './components/TorrentDetailView';
import { OnlinePlayerView } from './components/OnlinePlayerView';
import { SettingsSheetView } from './components/SettingsSheetView';
import { SearchSheetView } from './components/SearchSheetView';
import { BrowserTorrServerPlayer } from './components/BrowserTorrServerPlayer';

function AppShell() {
  const {
    detail,
    addLocalVideoFiles,
    toasts,
    dismissToast,
  } = useApp();

  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [dragActive, setDragActive] = useState(false);

  const handleDragOver = (e: React.DragEvent) => {
    e.preventDefault();
    if (!dragActive) setDragActive(true);
  };

  const handleDragLeave = (e: React.DragEvent) => {
    if (e.currentTarget === e.target) setDragActive(false);
  };

  const handleDrop = (e: React.DragEvent) => {
    e.preventDefault();
    setDragActive(false);
    if (e.dataTransfer.files && e.dataTransfer.files.length > 0) {
      addLocalVideoFiles(e.dataTransfer.files);
    }
  };

  return (
    <div
      onDragOver={handleDragOver}
      onDragLeave={handleDragLeave}
      onDrop={handleDrop}
      className="h-screen w-screen overflow-hidden flex bg-[var(--canvas)] text-[var(--text-primary)] relative"
    >
      {/* Десктопный сайдбар */}
      <div className="hidden md:flex h-full">
        <Sidebar />
      </div>

      {/* Мобильный выдвижной сайдбар */}
      {mobileMenuOpen && (
        <div
          className="fixed inset-0 z-40 md:hidden bg-black/50 flex"
          onClick={() => setMobileMenuOpen(false)}
        >
          <div className="h-full" onClick={(e) => e.stopPropagation()}>
            <Sidebar />
          </div>
          <button
            type="button"
            aria-label="Закрыть меню"
            onClick={() => setMobileMenuOpen(false)}
            className="m-3 w-9 h-9 rounded-lg bg-[var(--surface)] text-[var(--text-primary)] flex items-center justify-center self-start"
          >
            <X size={18} />
          </button>
        </div>
      )}

      {/* Основная рабочая область */}
      <main className="flex-1 min-w-0 h-full flex flex-col">
        {/* Компактная мобильная шапка */}
        <div className="md:hidden h-12 px-4 border-b border-[var(--border-subtle)] bg-[var(--sidebar)] flex items-center gap-3 shrink-0">
          <button
            type="button"
            onClick={() => setMobileMenuOpen(true)}
            aria-label="Открыть меню"
            className="w-8 h-8 rounded-lg flex items-center justify-center text-[var(--text-primary)]"
          >
            <Menu size={18} />
          </button>
          <span className="text-[14px] font-semibold tracking-tight whitespace-nowrap">
            AnimeStream
          </span>
        </div>

        <div className="flex-1 min-h-0">
          {detail.type === 'home' && <HomeShowcaseView />}
          {detail.type === 'torrent' && <TorrentDetailView hash={detail.hash} />}
          {detail.type === 'online' && (
            <OnlinePlayerView
              animeId={detail.animeId}
              title={detail.title}
              posterUrl={detail.posterUrl}
            />
          )}
          {detail.type === 'settings' && <SettingsSheetView />}
        </div>
      </main>

      {/* Оверлей перетаскивания видеофайлов */}
      {dragActive && (
        <div className="pointer-events-none fixed inset-0 z-50 bg-[var(--torrent-accent)]/15 border-2 border-dashed border-[var(--torrent-accent)] flex items-center justify-center p-6">
          <div className="px-6 py-4 rounded-2xl bg-[var(--surface)] border border-[var(--border-subtle)] shadow-2xl flex items-center gap-3">
            <Upload size={22} className="text-[var(--torrent-accent)]" />
            <span className="text-[14px] font-semibold text-[var(--text-primary)]">
              Отпустите видеофайлы, чтобы открыть их во встроенном плеере
            </span>
          </div>
        </div>
      )}

      {/* Модальные окна и встроенный браузерный TorrServer-плеер */}
      <SearchSheetView />
      <BrowserTorrServerPlayer />

      {/* Уведомления (toasts) */}
      {toasts.length > 0 && (
        <div className="fixed bottom-4 right-4 z-[60] flex flex-col gap-2 max-w-sm">
          {toasts.map((t) => (
            <button
              key={t.id}
              type="button"
              onClick={() => dismissToast(t.id)}
              className={`text-left px-4 py-2.5 rounded-xl border shadow-lg text-[12.5px] font-medium transition-opacity ${
                t.isError
                  ? 'bg-[#2A1519] border-red-500/40 text-red-200'
                  : 'bg-[var(--surface)] border-[var(--border-subtle)] text-[var(--text-primary)]'
              }`}
            >
              {t.text}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

export default function App() {
  return (
    <AppProvider>
      <AppShell />
    </AppProvider>
  );
}
