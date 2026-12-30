import { AppState, STATUS_LABELS, TorrentItem, WatchStatus } from '../types';

export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return '—';
  const units = ['Б', 'КБ', 'МБ', 'ГБ', 'ТБ'];
  let value = bytes;
  let i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i += 1;
  }
  return `${value >= 100 || i === 0 ? value.toFixed(0) : value.toFixed(1)} ${units[i]}`;
}

export function formatTime(totalSeconds?: number | null): string {
  if (totalSeconds === undefined || totalSeconds === null || !Number.isFinite(totalSeconds) || totalSeconds < 0) {
    return '0:00';
  }
  const sec = Math.floor(totalSeconds);
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  const s = sec % 60;
  if (h > 0) {
    return `${h}:${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
  }
  return `${m}:${String(s).padStart(2, '0')}`;
}

export function parseTimeString(raw: string): number | null {
  const cleaned = raw.trim();
  if (!cleaned) return null;
  if (/^\d+$/.test(cleaned)) {
    return Number(cleaned);
  }
  const parts = cleaned.split(':').map((p) => Number(p.trim()));
  if (parts.some((p) => !Number.isFinite(p) || p < 0)) return null;
  if (parts.length === 2) {
    return parts[0] * 60 + parts[1];
  }
  if (parts.length === 3) {
    return parts[0] * 3600 + parts[1] * 60 + parts[2];
  }
  return null;
}

export function extractQualityTags(title: string): string[] {
  const tags: string[] = [];
  const patterns: Array<[RegExp, string]> = [
    [/\b(2160p|4k|uhd)\b/i, '4K'],
    [/\b1080p\b/i, '1080p'],
    [/\b720p\b/i, '720p'],
    [/\bdolby\s*vision|\bdv\b/i, 'DV'],
    [/\bhdr10\+|\bhdr\b/i, 'HDR'],
    [/\b10[\s-]?bit\b/i, '10-bit'],
    [/\bhevc|x265|h\.?265\b/i, 'HEVC'],
    [/\bflac\b/i, 'FLAC'],
    [/\bbdremux|remux\b/i, 'Remux'],
    [/\bbdrip|bluray|blu-ray\b/i, 'BDRip'],
    [/\bweb-?dl\b/i, 'WEB-DL'],
    [/склейк|combined/i, 'Склейка'],
  ];
  for (const [re, label] of patterns) {
    if (re.test(title) && !tags.includes(label)) {
      tags.push(label);
    }
  }
  return tags.slice(0, 5);
}

export function extractEpisodeNumberFromPath(filePath: string, fallbackIndex: number): number {
  const name = filePath.split('/').pop() ?? filePath;
  const patterns = [
    /(?:ep|episode|серия|сер\.?|s\d+e)\s*0*(\d{1,4})/i,
    /[\s_.\-[\](]0*(\d{1,3})[\s_.\-[\]()](?:of|iz|из|v\d|1080|720|2160|4k|bdrip|web|hevc|flac|mkv|mp4)/i,
    /[\s_-]0*(\d{1,3})\.(?:mkv|mp4|webm|avi|mov)$/i,
  ];
  for (const re of patterns) {
    const m = name.match(re);
    if (m && m[1]) {
      const n = Number(m[1]);
      if (n > 0 && n < 2000) return n;
    }
  }
  return fallbackIndex + 1;
}

export function extractHashFromMagnet(magnet: string): string | null {
  const match = magnet.match(/xt=urn:btih:([a-zA-Z0-9]{32,40})/i);
  return match ? match[1].toLowerCase() : null;
}

export function buildMagnetUrl(hash: string, title?: string): string {
  const base = `magnet:?xt=urn:btih:${hash}`;
  if (!title) return base;
  return `${base}&dn=${encodeURIComponent(title)}`;
}

export function isCombinedVideoFile(filePath: string, durationSeconds?: number): boolean {
  if (/склейк|combined|ep\d+-\d+|\d+-\d+.*(?:сери|ep)/i.test(filePath)) return true;
  if (durationSeconds && durationSeconds > 3900) return true; // > 65 мин
  return false;
}

export function isSafeHttpUrl(raw?: string | null): boolean {
  if (!raw) return false;
  if (raw.startsWith('/')) return true;
  try {
    const parsed = new URL(raw);
    return parsed.protocol === 'https:' || parsed.protocol === 'http:';
  } catch {
    return false;
  }
}

export function getExternalPlayerUri(
  player: 'iina' | 'mpv' | 'vlc',
  streamUrl: string
): string {
  const absolute = streamUrl.startsWith('http')
    ? streamUrl
    : `${window.location.origin}${streamUrl}`;
  if (player === 'iina') {
    return `iina://weblink?url=${encodeURIComponent(absolute)}`;
  }
  if (player === 'vlc') {
    return `vlc://${absolute}`;
  }
  return `mpv://${encodeURIComponent(absolute)}`;
}

export function downloadTextFile(filename: string, content: string, mime = 'text/plain;charset=utf-8') {
  const blob = new Blob([content], { type: mime });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  window.setTimeout(() => URL.revokeObjectURL(url), 1000);
}

export function downloadM3uPlaylist(title: string, items: Array<{ label: string; url: string }>) {
  const lines = ['#EXTM3U'];
  for (const item of items) {
    const absolute = item.url.startsWith('http')
      ? item.url
      : `${window.location.origin}${item.url}`;
    lines.push(`#EXTINF:-1,${item.label}`);
    lines.push(absolute);
  }
  const safeName = title.replace(/[^\p{L}\p{N}_-]+/gu, '_').slice(0, 48) || 'animestream';
  downloadTextFile(`${safeName}.m3u`, lines.join('\n'), 'audio/x-mpegurl;charset=utf-8');
}

export function generateMarkdownExport(state: AppState, torrents: TorrentItem[]): string {
  const now = new Date().toLocaleString('ru-RU');
  const lines: string[] = [
    '# AnimeStream — История просмотров',
    '',
    `Экспортировано: ${now}`,
    '',
  ];

  const order: WatchStatus[] = ['watching', 'onHold', 'planned', 'completed'];

  for (const status of order) {
    const sectionTorrents = torrents.filter(
      (t) => (state.progress[t.hash]?.status ?? 'watching') === status
    );
    const sectionYummy = state.yummyLibrary.filter((y) => y.status === status);
    const sectionPlans = status === 'planned' ? state.plannedAnimes : [];

    if (sectionTorrents.length === 0 && sectionYummy.length === 0 && sectionPlans.length === 0) {
      continue;
    }

    lines.push(`## ${STATUS_LABELS[status]}`);
    lines.push('');

    for (const item of sectionTorrents) {
      const prog = state.progress[item.hash];
      lines.push(`- **${item.title}**`);
      if (prog?.lastEpisode) {
        const posText = prog.lastPositionSeconds ? ` (остановка: ${formatTime(prog.lastPositionSeconds)})` : '';
        lines.push(`  - Текущая серия: ${prog.lastEpisode}${posText}`);
      } else if (prog?.lastPositionSeconds && prog.lastPositionSeconds > 0) {
        lines.push(`  - Остановка: ${formatTime(prog.lastPositionSeconds)}`);
      }
      if (prog?.watchedEpisodes && prog.watchedEpisodes.length > 0) {
        const sorted = [...prog.watchedEpisodes].sort((a, b) => a - b).join(', ');
        lines.push(`  - Просмотренные серии: ${sorted}`);
      } else if (prog?.watchedFileIds && prog.watchedFileIds.length > 0) {
        lines.push(`  - Просмотрено файлов: ${prog.watchedFileIds.length} из ${item.fileStats.length}`);
      }
      if (prog?.updatedAt) {
        lines.push(`  - Последняя активность: ${new Date(prog.updatedAt).toLocaleString('ru-RU')}`);
      }
      lines.push(`  - Торрент (magnet): \`${buildMagnetUrl(item.hash)}\``);
    }

    for (const entry of sectionYummy) {
      const meta = [entry.year, entry.rating ? `★ ${entry.rating}` : null].filter(Boolean).join(', ');
      const suffix = meta ? ` (${meta})` : '';
      lines.push(`- **${entry.title}**${suffix} — YummyAnime`);
      if (entry.lastEpisode || entry.episodesWatched) {
        lines.push(
          `  - Прогресс: ${entry.episodesWatched ?? entry.lastEpisode ?? 0}${entry.episodesTotal ? ` / ${entry.episodesTotal}` : ''} серий`
        );
      }
    }

    for (const plan of sectionPlans) {
      const meta = [plan.year, plan.score].filter(Boolean).join(', ');
      const suffix = meta ? ` (${meta})` : '';
      lines.push(`- **${plan.title}**${suffix} — запланировано`);
    }

    lines.push('');
  }

  return lines.join('\n');
}

export function getTorrentProgressRatio(torrent: TorrentItem, state: AppState): number {
  const prog = state.progress[torrent.hash];
  if (!prog) return 0;
  if (prog.status === 'completed') return 1;
  const totalFiles = torrent.fileStats.length;
  if (prog.customEpisodeCount && prog.customEpisodeCount > 0) {
    return Math.min(1, (prog.watchedEpisodes?.length ?? 0) / prog.customEpisodeCount);
  }
  if (totalFiles > 0 && prog.watchedFileIds?.length > 0) {
    return Math.min(1, prog.watchedFileIds.length / totalFiles);
  }
  if (prog.watchedEpisodes?.length > 0 && totalFiles > 0) {
    return Math.min(1, prog.watchedEpisodes.length / totalFiles);
  }
  return 0;
}

export function getErrorMessage(err: unknown): string {
  if (err instanceof Error) return err.message;
  return String(err);
}
