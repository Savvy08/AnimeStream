import React, { useEffect, useRef, useState } from 'react';
import { MoreHorizontal, ExternalLink, Copy, ListMusic, PlaySquare } from 'lucide-react';
import { downloadM3uPlaylist, getExternalPlayerUri } from '../lib/helpers';
import { useApp } from '../context/AppContext';

interface ExternalPlayerMenuProps {
  title: string;
  streamUrl?: string;
  magnetUrl?: string;
  iframeUrl?: string;
  playlistItems?: Array<{ label: string; url: string }>;
  compact?: boolean;
  align?: 'left' | 'right';
}

export function ExternalPlayerMenu({
  title,
  streamUrl,
  magnetUrl,
  iframeUrl,
  playlistItems,
  compact = false,
  align = 'right',
}: ExternalPlayerMenuProps) {
  const { showToast, addLog } = useApp();
  const [open, setOpen] = useState(false);
  const rootRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (!open) return;
    const onDocClick = (e: MouseEvent) => {
      if (rootRef.current && !rootRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setOpen(false);
    };
    document.addEventListener('mousedown', onDocClick);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('mousedown', onDocClick);
      document.removeEventListener('keydown', onKey);
    };
  }, [open]);

  const copyText = async (value: string, label: string) => {
    try {
      await navigator.clipboard.writeText(value);
      showToast(`${label} скопирована`);
    } catch {
      showToast('Не удалось скопировать в буфер', true);
    }
    setOpen(false);
  };

  const launchExternal = (player: 'iina' | 'mpv' | 'vlc') => {
    if (!streamUrl) return;
    const uri = getExternalPlayerUri(player, streamUrl);
    addLog('info', 'Внешний плеер', `Переход по ссылке ${player.toUpperCase()} для «${title}».`);
    const anchor = document.createElement('a');
    anchor.href = uri;
    anchor.click();
    showToast(`Запуск ${player.toUpperCase()}…`);
    setOpen(false);
  };

  const absoluteStream = streamUrl
    ? streamUrl.startsWith('http')
      ? streamUrl
      : `${window.location.origin}${streamUrl}`
    : undefined;

  return (
    <div ref={rootRef} className="relative inline-flex">
      <button
        type="button"
        onClick={(e) => {
          e.stopPropagation();
          setOpen((v) => !v);
        }}
        title="Дополнительные действия и внешние плееры"
        aria-label="Дополнительные действия и внешние плееры"
        aria-expanded={open}
        className={`inline-flex items-center justify-center rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[var(--text-secondary)] hover:text-[var(--text-primary)] hover:border-[var(--border-hover)] transition-colors ${
          compact ? 'w-8 h-8' : 'w-9 h-9'
        }`}
      >
        <MoreHorizontal size={16} />
      </button>

      {open && (
        <div
          onClick={(e) => e.stopPropagation()}
          className={`absolute top-full mt-1.5 z-50 w-56 rounded-xl border border-[var(--border-subtle)] bg-[var(--surface)] shadow-xl py-1.5 text-[13px] text-[var(--text-primary)] ${
            align === 'right' ? 'right-0' : 'left-0'
          }`}
        >
          {streamUrl && (
            <>
              <div className="px-3 py-1 text-[11px] font-medium text-[var(--text-muted)]">
                Открыть во внешнем плеере
              </div>
              <button
                type="button"
                onClick={() => launchExternal('iina')}
                className="w-full flex items-center gap-2.5 px-3 py-1.5 text-left hover:bg-[var(--surface-elevated)] transition-colors"
              >
                <PlaySquare size={14} className="text-[var(--torrent-accent)]" />
                <span>Открыть в IINA</span>
              </button>
              <button
                type="button"
                onClick={() => launchExternal('mpv')}
                className="w-full flex items-center gap-2.5 px-3 py-1.5 text-left hover:bg-[var(--surface-elevated)] transition-colors"
              >
                <PlaySquare size={14} className="text-[#995CE6]" />
                <span>Открыть в MPV</span>
              </button>
              <button
                type="button"
                onClick={() => launchExternal('vlc')}
                className="w-full flex items-center gap-2.5 px-3 py-1.5 text-left hover:bg-[var(--surface-elevated)] transition-colors"
              >
                <PlaySquare size={14} className="text-[#EB8A24]" />
                <span>Открыть в VLC</span>
              </button>
              <div className="my-1 border-t border-[var(--border-subtle)]" />
            </>
          )}

          {playlistItems && playlistItems.length > 0 && (
            <button
              type="button"
              onClick={() => {
                downloadM3uPlaylist(title, playlistItems);
                showToast('Плейлист .m3u сохранён');
                setOpen(false);
              }}
              className="w-full flex items-center gap-2.5 px-3 py-1.5 text-left hover:bg-[var(--surface-elevated)] transition-colors"
            >
              <ListMusic size={14} className="text-[var(--text-muted)]" />
              <span>Скачать плейлист .m3u</span>
            </button>
          )}

          {absoluteStream && (
            <button
              type="button"
              onClick={() => copyText(absoluteStream, 'Ссылка на поток')}
              className="w-full flex items-center gap-2.5 px-3 py-1.5 text-left hover:bg-[var(--surface-elevated)] transition-colors"
            >
              <Copy size={14} className="text-[var(--text-muted)]" />
              <span>Копировать ссылку потока</span>
            </button>
          )}

          {magnetUrl && (
            <button
              type="button"
              onClick={() => copyText(magnetUrl, 'Magnet-ссылка')}
              className="w-full flex items-center gap-2.5 px-3 py-1.5 text-left hover:bg-[var(--surface-elevated)] transition-colors"
            >
              <Copy size={14} className="text-[var(--text-muted)]" />
              <span>Копировать magnet</span>
            </button>
          )}

          {iframeUrl && (
            <a
              href={iframeUrl}
              target="_blank"
              rel="noopener noreferrer"
              onClick={() => setOpen(false)}
              className="w-full flex items-center gap-2.5 px-3 py-1.5 text-left hover:bg-[var(--surface-elevated)] transition-colors"
            >
              <ExternalLink size={14} className="text-[var(--text-muted)]" />
              <span>Открыть в новой вкладке</span>
            </a>
          )}
        </div>
      )}
    </div>
  );
}
