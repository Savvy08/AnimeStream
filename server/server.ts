import express, { Request, Response } from 'express';
import fs from 'fs';
import path from 'path';
import { spawn, ChildProcess, execFile } from 'child_process';
import { promisify } from 'util';
import http from 'http';
import https from 'https';
import os from 'os';
import dotenv from 'dotenv';

dotenv.config();

const execFileAsync = promisify(execFile);

// базовая папка рядом с бинарником или cwd при запуске из исходников
const isCompiledBinary = (() => {
  const name = path.basename(process.execPath).toLowerCase();
  return name !== 'node' && name !== 'node.exe' && name !== 'bun' && name !== 'bun.exe';
})();
const BASE_DIR = isCompiledBinary ? path.dirname(process.execPath) : process.cwd();
const APP_VERSION = '1.2.0';
const GITHUB_LATEST_RELEASE_API = 'https://api.github.com/repos/Savvy08/AnimeStream/releases/latest';
const ALLOWED_RELEASE_DOWNLOAD_PREFIX = 'https://github.com/Savvy08/AnimeStream/releases/download/';

function compareSemver(remote: string, current: string): number {
  const r = remote.split(/[.\-+]/).map((x) => Number.parseInt(x, 10)).filter((n) => !Number.isNaN(n));
  const c = current.split(/[.\-+]/).map((x) => Number.parseInt(x, 10)).filter((n) => !Number.isNaN(n));
  const len = Math.max(r.length, c.length);
  for (let i = 0; i < len; i++) {
    const rv = r[i] ?? 0;
    const cv = c[i] ?? 0;
    if (rv !== cv) return rv > cv ? 1 : -1;
  }
  return 0;
}

function expectedServerAssetName(): string {
  if (process.platform === 'darwin') return 'AnimeStream-Web-macOS.zip';
  if (process.platform === 'win32') return 'AnimeStream-Web-Windows.zip';
  return 'AnimeStream-Web-Linux.tar.gz';
}

const PORT = Number(process.env.PORT || 3000);
const isProduction = process.env.NODE_ENV === 'production' || isCompiledBinary;
const DATA_DIR = path.resolve(BASE_DIR, 'data');
const STATE_FILE = path.resolve(DATA_DIR, 'state.json');

// Разрешенные внешние хосты для прокси-маршрутов каталогов
const ALLOWED_METADATA_HOSTS = new Set([
  'api.yani.tv',
  'static.yani.tv',
  'aniliberty.top',
  'shikimori.io',
  'nyaa.si',
]);

// Кэш успешных ответов внешних каталогов
const responseCache = new Map<string, { expiresAt: number; data: unknown }>();
const CACHE_TTL_MS = 5 * 60 * 1000;

let managedTorrServer: ChildProcess | null = null;
let managedTorrServerPort = 18095;

// мягкая остановка torrserver с добиванием sigkill
function stopManagedTorrServer(): void {
  const child = managedTorrServer;
  managedTorrServer = null;
  if (!child || child.killed) return;
  try {
    child.kill('SIGTERM');
  } catch {
    return;
  }
  const timer = setTimeout(() => {
    try {
      if (!child.killed && child.exitCode === null) {
        child.kill('SIGKILL');
      }
    } catch {
      // процесс уже завершился
    }
  }, 2000);
  timer.unref();
}
let cachedFfmpegPath: string | null | undefined;
let cachedTorrServerBin: string | null | undefined;

function ensureDataDir() {
  if (!fs.existsSync(DATA_DIR)) {
    fs.mkdirSync(DATA_DIR, { recursive: true });
  }
}

function readStateFile(): Record<string, unknown> | null {
  try {
    ensureDataDir();
    if (!STATE_FILE.startsWith(DATA_DIR + path.sep)) return null;
    if (!fs.existsSync(STATE_FILE)) return null;
    const raw = fs.readFileSync(STATE_FILE, 'utf8');
    return JSON.parse(raw) as Record<string, unknown>;
  } catch {
    return null;
  }
}

function writeStateFile(state: Record<string, unknown>) {
  ensureDataDir();
  if (!STATE_FILE.startsWith(DATA_DIR + path.sep)) {
    throw new Error('Недопустимый путь сохранения состояния');
  }
  const tmpFile = path.resolve(DATA_DIR, `state.${Date.now()}.tmp`);
  if (!tmpFile.startsWith(DATA_DIR + path.sep)) {
    throw new Error('Недопустимый временный файл');
  }
  fs.writeFileSync(tmpFile, JSON.stringify(state, null, 2), 'utf8');
  fs.renameSync(tmpFile, STATE_FILE);
}

function isPrivateOrMetadataIp(hostname: string): boolean {
  const lower = hostname.toLowerCase();
  if (lower === '169.254.169.254' || lower === 'metadata.google.internal') return true;
  if (/^10\./.test(lower)) return true;
  if (/^172\.(1[6-9]|2\d|3[0-1])\./.test(lower)) return true;
  if (/^192\.168\./.test(lower)) return true;
  if (lower === '0.0.0.0' || lower === '::1') return true;
  return false;
}

function validateTorrServerBaseUrl(raw?: string): URL | null {
  const candidate = (raw || 'http://127.0.0.1:18095').trim().replace(/\/+$/, '');
  try {
    const parsed = new URL(candidate);
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return null;
    const host = parsed.hostname.toLowerCase();
    // Разрешаем loopback для локального TorrServer пользователя, блокируем cloud metadata
    if (host === '169.254.169.254' || host === 'metadata.google.internal') return null;
    return parsed;
  } catch {
    return null;
  }
}

function validateJacRedBaseUrl(raw?: string): URL | null {
  const candidate = (raw || 'https://jacred.xyz').trim().replace(/\/+$/, '');
  try {
    const parsed = new URL(candidate);
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return null;
    const host = parsed.hostname.toLowerCase();
    if (host === '127.0.0.1' || host === 'localhost' || isPrivateOrMetadataIp(host)) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

async function fetchJsonWithTimeout(
  urlString: string,
  options: RequestInit & { timeoutMs?: number } = {}
): Promise<unknown> {
  const { timeoutMs = 8000, ...fetchOpts } = options;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(urlString, {
      ...fetchOpts,
      signal: controller.signal,
      headers: {
        'User-Agent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15',
        Accept: 'application/json',
        ...(fetchOpts.headers || {}),
      },
    });
    if (!res.ok) {
      throw new Error(`HTTP ${res.status}`);
    }
    return await res.json();
  } finally {
    clearTimeout(timer);
  }
}

async function fetchTextWithTimeout(urlString: string, timeoutMs = 8000): Promise<string> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(urlString, {
      signal: controller.signal,
      headers: {
        'User-Agent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15',
        Accept: 'application/xml, text/xml, text/plain, */*',
      },
    });
    if (!res.ok) {
      throw new Error(`HTTP ${res.status}`);
    }
    return await res.text();
  } finally {
    clearTimeout(timer);
  }
}

async function findExecutable(names: string[], localDirs: string[] = []): Promise<string | null> {
  for (const dir of localDirs) {
    for (const name of names) {
      const full = path.resolve(dir, name);
      if (fs.existsSync(full)) {
        try {
          fs.accessSync(full, fs.constants.X_OK);
          return full;
        } catch {
          if (process.platform === 'win32') return full;
        }
      }
    }
  }
  const checker = process.platform === 'win32' ? 'where' : 'which';
  for (const name of names) {
    try {
      const { stdout } = await execFileAsync(checker, [name], { timeout: 2500 });
      const firstLine = stdout.split(/\r?\n/).map((s) => s.trim()).find(Boolean);
      if (firstLine) return firstLine;
    } catch {
      // не найдено
    }
  }
  return null;
}

async function getTorrServerBinary(): Promise<string | null> {
  if (cachedTorrServerBin !== undefined) return cachedTorrServerBin;
  const binNames =
    process.platform === 'win32'
      ? ['TorrServer.exe', 'torrserver.exe', 'TorrServer-windows-amd64.exe']
      : [
          'torrserver',
          'TorrServer',
          'TorrServer-darwin-arm64',
          'TorrServer-darwin-amd64',
          'TorrServer-linux-amd64',
          'TorrServer-linux-arm64',
        ];
  const localDirs = Array.from(
    new Set([
      path.resolve(BASE_DIR, 'bin'),
      BASE_DIR,
      path.resolve(process.cwd(), 'bin'),
      process.cwd(),
    ])
  );
  cachedTorrServerBin = await findExecutable(binNames, localDirs);
  return cachedTorrServerBin;
}

async function getFfmpegBinary(): Promise<string | null> {
  if (cachedFfmpegPath !== undefined) return cachedFfmpegPath;
  const names = process.platform === 'win32' ? ['ffmpeg.exe'] : ['ffmpeg'];
  const localDirs = Array.from(
    new Set([path.resolve(BASE_DIR, 'bin'), path.resolve(process.cwd(), 'bin')])
  );
  cachedFfmpegPath = await findExecutable(names, localDirs);
  return cachedFfmpegPath;
}

function getCachedOrNull(key: string): unknown | null {
  const entry = responseCache.get(key);
  if (!entry) return null;
  if (Date.now() > entry.expiresAt) {
    responseCache.delete(key);
    return null;
  }
  return entry.data;
}

function setCache(key: string, data: unknown) {
  if (responseCache.size > 200) {
    const firstKey = responseCache.keys().next().value;
    if (firstKey) responseCache.delete(firstKey);
  }
  responseCache.set(key, { expiresAt: Date.now() + CACHE_TTL_MS, data });
}

function mapYummyStatus(listId?: number, listTitle?: string): 'watching' | 'completed' | 'planned' | 'onHold' {
  const title = (listTitle || '').toLowerCase();
  if (title.includes('смотр')) return 'watching';
  if (title.includes('просм')) return 'completed';
  if (title.includes('план')) return 'planned';
  if (title.includes('отлож') || title.includes('брош')) return 'onHold';
  switch (listId) {
    case 1:
      return 'watching';
    case 2:
      return 'planned';
    case 3:
      return 'completed';
    case 4:
      return 'onHold';
    default:
      return 'watching';
  }
}

function normalizeYummyPoster(raw?: string | null): string | undefined {
  if (!raw) return undefined;
  const trimmed = String(raw).trim();
  if (!trimmed) return undefined;
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) return trimmed;
  if (trimmed.startsWith('//')) return `https:${trimmed}`;
  if (trimmed.startsWith('/')) return `https://static.yani.tv${trimmed}`;
  return `https://static.yani.tv/${trimmed}`;
}

function extractTag(xml: string, tag: string): string {
  const re = new RegExp(`<${tag}[^>]*>([\\s\\S]*?)<\\/${tag}>`, 'i');
  const m = xml.match(re);
  if (!m) return '';
  return m[1]
    .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .trim();
}

function parseHumanSizeToBytes(sizeText: string): number {
  const m = sizeText.trim().match(/([\d.]+)\s*(B|KiB|KB|MiB|MB|GiB|GB|TiB|TB)/i);
  if (!m) return 0;
  const num = parseFloat(m[1]);
  const unit = m[2].toUpperCase();
  const mult: Record<string, number> = {
    B: 1,
    KB: 1e3,
    KIB: 1024,
    MB: 1e6,
    MIB: 1024 ** 2,
    GB: 1e9,
    GIB: 1024 ** 3,
    TB: 1e12,
    TIB: 1024 ** 4,
  };
  return Math.round(num * (mult[unit] || 1));
}

function buildApp() {
  const app = express();
  app.use(express.json({ limit: '8mb' }));

  // =========================================================
  // 1. Локальное хранилище state.json (как в macOS-версии)
  // =========================================================
  app.get('/api/state', (_req: Request, res: Response) => {
    const state = readStateFile();
    res.json({ exists: state !== null, state });
  });

  app.put('/api/state', (req: Request, res: Response) => {
    try {
      const body = req.body;
      if (!body || typeof body !== 'object' || Array.isArray(body)) {
        res.status(400).json({ error: 'Некорректный формат состояния' });
        return;
      }
      writeStateFile(body as Record<string, unknown>);
      res.json({ ok: true, savedAt: new Date().toISOString() });
    } catch (err) {
      res.status(500).json({
        error: err instanceof Error ? err.message : 'Ошибка записи state.json',
      });
    }
  });

  // =========================================================
  // 2. Прокси метаданных (YummyAnime / AniLiberty / Shikimori)
  // =========================================================
  app.get('/api/metadata/search', async (req: Request, res: Response) => {
    const query = String(req.query.q || '').trim();
    const provider = String(req.query.provider || 'yummyanime').toLowerCase();
    if (!query) {
      res.json({ items: [], source: 'empty' });
      return;
    }

    const cacheKey = `meta:${provider}:${query.toLowerCase()}`;
    const cached = getCachedOrNull(cacheKey);
    if (cached) {
      res.json({ items: cached, source: 'cache' });
      return;
    }

    try {
      let items: Array<Record<string, unknown>> = [];

      if (provider === 'aniliberty') {
        const url = `https://aniliberty.top/api/v1/app/search/releases?query=${encodeURIComponent(query)}`;
        const data = (await fetchJsonWithTimeout(url, { timeoutMs: 8000 })) as Array<Record<string, any>>;
        items = (Array.isArray(data) ? data : []).slice(0, 20).map((r) => {
          const posterPath = r?.poster?.optimized?.src || r?.poster?.src;
          return {
            id: Number(r.id || 0),
            title: String(r?.name?.main || r?.name?.english || 'Без названия'),
            originalTitle: r?.name?.english ? String(r.name.english) : undefined,
            posterUrl: posterPath
              ? String(posterPath).startsWith('http')
                ? String(posterPath)
                : `https://aniliberty.top${posterPath}`
              : undefined,
            year: r?.year ? String(r.year) : undefined,
            kind: r?.type?.description || r?.type?.value || undefined,
            episodes: typeof r?.episodes_total === 'number' ? r.episodes_total : undefined,
            description: r?.description ? String(r.description) : undefined,
            provider: 'aniliberty',
          };
        });
      } else if (provider === 'shikimori') {
        const url = `https://shikimori.io/api/animes?search=${encodeURIComponent(query)}&limit=18`;
        const data = (await fetchJsonWithTimeout(url, { timeoutMs: 8000 })) as Array<Record<string, any>>;
        items = (Array.isArray(data) ? data : []).map((a) => ({
          id: Number(a.id || 0),
          title: String(a.russian || a.name || 'Без названия'),
          originalTitle: a.name ? String(a.name) : undefined,
          posterUrl: a?.image?.original
            ? `https://shikimori.io${a.image.original}`
            : a?.image?.preview
              ? `https://shikimori.io${a.image.preview}`
              : undefined,
          year: a?.aired_on ? String(a.aired_on).slice(0, 4) : undefined,
          score: a?.score ? String(a.score) : undefined,
          kind: a?.kind ? String(a.kind).toUpperCase() : undefined,
          status: a?.status ? String(a.status) : undefined,
          episodes: typeof a?.episodes === 'number' ? a.episodes : undefined,
          episodesAired: typeof a?.episodes_aired === 'number' ? a.episodes_aired : undefined,
          provider: 'shikimori',
        }));
      } else {
        const url = `https://api.yani.tv/search?q=${encodeURIComponent(query)}&limit=18`;
        const json = (await fetchJsonWithTimeout(url, { timeoutMs: 8000 })) as Record<string, any>;
        const list = Array.isArray(json?.response) ? json.response : Array.isArray(json) ? json : [];
        items = list.slice(0, 20).map((a: Record<string, any>) => ({
          id: Number(a.anime_id || a.id || 0),
          title: String(a.title || a.name || 'Без названия'),
          originalTitle: a.original_title ? String(a.original_title) : undefined,
          posterUrl: normalizeYummyPoster(a?.poster?.big || a?.poster?.medium || a?.poster?.fullsize),
          year: a?.year ? String(a.year) : undefined,
          score:
            typeof a?.rating?.average === 'number'
              ? a.rating.average.toFixed(1)
              : a?.rating?.average
                ? String(a.rating.average)
                : undefined,
          kind: a?.type?.shortname || a?.type?.name || undefined,
          status: a?.anime_status?.title || undefined,
          episodes: typeof a?.episodes?.count === 'number' ? a.episodes.count : undefined,
          episodesAired: typeof a?.episodes?.aired === 'number' ? a.episodes.aired : undefined,
          description: a?.description ? String(a.description) : undefined,
          genres: Array.isArray(a?.genres) ? a.genres.map((g: any) => String(g?.title || g)) : undefined,
          provider: 'yummyanime',
        }));
      }

      setCache(cacheKey, items);
      res.json({ items, source: 'live' });
    } catch (err) {
      res.status(502).json({
        items: [],
        source: 'offline',
        error: `Не удалось связаться с ${provider}: ${err instanceof Error ? err.message : 'ошибка сети'}`,
      });
    }
  });

  // =========================================================
  // 3. YummyAnime: видеоплееры (Kodik/Alloha/CVH) и профиль
  // =========================================================
  app.get('/api/yummy/anime/:id/videos', async (req: Request, res: Response) => {
    const animeId = Number(req.params.id);
    const titleHint = String(req.query.title || '').trim();
    if (!Number.isFinite(animeId) || animeId <= 0) {
      res.status(400).json({ error: 'Некорректный ID аниме' });
      return;
    }

    const cacheKey = `yummy:videos:v2:${animeId}:${titleHint.toLowerCase()}`;
    const cached = getCachedOrNull(cacheKey);
    if (cached) {
      res.json({ items: cached, source: 'cache' });
      return;
    }

    const items: Array<Record<string, any>> = [];
    let yummyError: string | null = null;

    // 1. Загружаем плееры YummyAnime (Kodik, Alloha, CVH и др.)
    try {
      const json = (await fetchJsonWithTimeout(
        `https://api.yani.tv/anime/${animeId}/videos`,
        { timeoutMs: 9000 }
      )) as Record<string, any>;
      const list = Array.isArray(json?.response) ? json.response : [];

      const rawItems = list
        .map((v: Record<string, any>, idx: number) => {
          const rawUrl = String(v?.iframe_url || '').trim();
          const iframeUrl = rawUrl.startsWith('//') ? `https:${rawUrl}` : rawUrl;
          if (!iframeUrl.startsWith('http://') && !iframeUrl.startsWith('https://')) {
            return null;
          }
          const cleanedPlayer = String(v?.data?.player || 'Онлайн-плеер')
            .replace(/^Плеер\s+/i, '')
            .trim();
          const cleanedDub = String(v?.data?.dubbing || 'Оригинал')
            .replace(/^Озвучка\s+/i, '')
            .trim();
          const epRaw = v?.number ?? v?.data?.number ?? idx + 1;
          const episodeNumber = Number(String(epRaw).replace(/[^\d.]/g, '')) || idx + 1;
          return {
            id: String(v?.video_id || `${animeId}-${idx}`),
            player: cleanedPlayer || 'Онлайн-плеер',
            dubbing: cleanedDub || 'Оригинал',
            episodeNumber,
            iframeUrl,
            duration: typeof v?.duration === 'number' ? v.duration : undefined,
            openingSkip: v?.skips?.opening || null,
            endingSkip: v?.skips?.ending || null,
            isHls: false,
          };
        })
        .filter(Boolean) as Array<Record<string, any>>;

      // Быстрая проверка доступности одного примера для каждого балансера (особенно Alloha)
      const uniquePlayers = Array.from(new Set(rawItems.map((i) => i.player)));
      const playerStatus = new Map<string, { unavailable: boolean; reason?: string }>();
      await Promise.all(
        uniquePlayers.map(async (pName) => {
          const sample = rawItems.find((i) => i.player === pName);
          if (!sample) return;
          try {
            const parsed = new URL(sample.iframeUrl);
            const h = parsed.hostname.toLowerCase();
            const isAllowedProbe =
              h.includes('yani.tv') ||
              h.includes('kodik') ||
              h.includes('alloha') ||
              h.includes('aniqit');
            if (!isAllowedProbe) return;
            const controller = new AbortController();
            const timer = setTimeout(() => controller.abort(), 3200);
            const probeRes = await fetch(sample.iframeUrl, {
              method: 'GET',
              headers: {
                'User-Agent':
                  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15',
                Referer: 'https://old.yummyani.me/',
              },
              signal: controller.signal,
            });
            clearTimeout(timer);
            if (probeRes.status >= 400) {
              playerStatus.set(pName, {
                unavailable: true,
                reason: `${pName} вернул HTTP ${probeRes.status} (попробуйте Kodik или AniLiberty HLS)`,
              });
            }
          } catch {
            // оставляем плеер доступным в браузере пользователя, если серверный прокси ограничен сетью
          }
        })
      );

      for (const item of rawItems) {
        const st = playerStatus.get(item.player);
        items.push({
          ...item,
          unavailable: st?.unavailable ?? false,
          unavailableReason: st?.reason,
        });
      }
    } catch (err) {
      yummyError = err instanceof Error ? err.message : 'ошибка сети';
    }

    // 2. Дополняем прямыми HLS-потоками AniLiberty (.m3u8), если передано название
    if (titleHint) {
      try {
        const searchUrl = `https://aniliberty.top/api/v1/app/search/releases?query=${encodeURIComponent(
          titleHint
        )}`;
        const releases = (await fetchJsonWithTimeout(searchUrl, {
          timeoutMs: 6500,
        })) as Array<Record<string, any>>;
        const firstId = Array.isArray(releases) && releases[0]?.id ? Number(releases[0].id) : 0;
        if (firstId > 0) {
          const detail = (await fetchJsonWithTimeout(
            `https://aniliberty.top/api/v1/anime/releases/${firstId}`,
            { timeoutMs: 7000 }
          )) as Record<string, any>;
          const eps = Array.isArray(detail?.episodes) ? detail.episodes : [];
          for (const ep of eps) {
            const hls1080 = ep?.hls_1080 ? String(ep.hls_1080) : '';
            const hls720 = ep?.hls_720 ? String(ep.hls_720) : '';
            const hls480 = ep?.hls_480 ? String(ep.hls_480) : '';
            const ordinal = Number(ep?.ordinal || 0) || 1;
            const streamUrl = hls1080 || hls720 || hls480;
            if (streamUrl.startsWith('http://') || streamUrl.startsWith('https://')) {
              items.push({
                id: `aniliberty-${firstId}-${ordinal}`,
                player: 'AniLiberty (HLS)',
                dubbing: hls1080
                  ? 'AniLibria · 1080p'
                  : hls720
                    ? 'AniLibria · 720p'
                    : 'AniLibria · 480p',
                episodeNumber: ordinal,
                iframeUrl: streamUrl,
                streamUrl,
                isHls: true,
                unavailable: false,
                label: ep?.name ? String(ep.name) : undefined,
              });
            }
          }
        }
      } catch {
        // AniLiberty необязателен, продолжаем с YummyAnime
      }
    }

    // Приоритет рабочих плееров: доступные Kodik / CVH -> AniLiberty HLS -> остальные -> недоступные
    items.sort((a, b) => {
      const score = (x: Record<string, any>) => {
        if (x.unavailable) return 100;
        const p = String(x.player || '').toLowerCase();
        if (p.includes('kodik')) return 1;
        if (x.isHls || p.includes('aniliberty')) return 2;
        if (p.includes('cvh') || p.includes('sibnet')) return 3;
        return 10;
      };
      const diff = score(a) - score(b);
      return diff !== 0 ? diff : Number(a.episodeNumber) - Number(b.episodeNumber);
    });

    if (items.length > 0) {
      setCache(cacheKey, items);
      res.json({ items, source: 'live' });
    } else if (yummyError) {
      res.status(502).json({
        items: [],
        source: 'offline',
        error: `Не удалось загрузить онлайн-плееры YummyAnime: ${yummyError}`,
      });
    } else {
      res.json({ items: [], source: 'empty' });
    }
  });

  app.post('/api/yummy/login', async (req: Request, res: Response) => {
    const login = String(req.body?.login || '').trim();
    const password = String(req.body?.password || '');
    if (!login || !password) {
      res.status(400).json({ error: 'Введите логин и пароль YummyAnime' });
      return;
    }
    try {
      const json = (await fetchJsonWithTimeout('https://api.yani.tv/profile/login', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ login, password }),
        timeoutMs: 9000,
      })) as Record<string, any>;
      const token = json?.response?.token || json?.token;
      if (!token) {
        res.status(401).json({ error: 'Не удалось получить токен авторизации' });
        return;
      }
      res.json({ token });
    } catch (err) {
      res.status(502).json({
        error: `Ошибка входа в YummyAnime: ${err instanceof Error ? err.message : 'сервер недоступен'}`,
      });
    }
  });

  app.post('/api/yummy/profile/sync', async (req: Request, res: Response) => {
    const mode = String(req.body?.mode || 'publicProfile');
    const identifier = String(req.body?.identifier || '').trim();
    const token = String(req.body?.token || '').trim();

    try {
      if (mode === 'token') {
        if (!token) {
          res.status(400).json({ error: 'Укажите токен YummyAnime' });
          return;
        }
        const headers = { Authorization: `Bearer ${token}` };
        const profileJson = (await fetchJsonWithTimeout('https://api.yani.tv/profile', {
          headers,
          timeoutMs: 9000,
        })) as Record<string, any>;
        const listsJson = (await fetchJsonWithTimeout('https://api.yani.tv/profile/lists', {
          headers,
          timeoutMs: 9000,
        })) as Record<string, any>;
        const p = profileJson?.response || profileJson || {};
        const rawLists = Array.isArray(listsJson?.response) ? listsJson.response : [];
        const library = rawLists.flatMap((group: any) => {
          const status = mapYummyStatus(Number(group?.list_id), String(group?.title || ''));
          const items = Array.isArray(group?.anime) ? group.anime : Array.isArray(group?.items) ? group.items : [];
          return items.map((a: any) => ({
            id: Number(a.anime_id || a.id || 0),
            title: String(a.title || a.name || 'Без названия'),
            posterUrl: normalizeYummyPoster(a?.poster?.big || a?.poster?.medium),
            year: a?.year ? Number(a.year) : undefined,
            rating: typeof a?.rating?.average === 'number' ? Number(a.rating.average.toFixed(1)) : undefined,
            episodesTotal: typeof a?.episodes?.count === 'number' ? a.episodes.count : undefined,
            status,
            listId: Number(group?.list_id || 0) || undefined,
            updatedAt: new Date().toISOString(),
          }));
        });
        res.json({
          profile: {
            authMode: 'token',
            userId: Number(p.id || p.user_id || 0) || undefined,
            nickname: String(p.nickname || p.login || 'Профиль'),
            avatarUrl: normalizeYummyPoster(p?.avatars?.big || p?.avatars?.small),
            lastSyncAt: new Date().toISOString(),
          },
          library: library.filter((item: any) => item.id > 0),
        });
        return;
      }

      if (!identifier) {
        res.status(400).json({ error: 'Укажите ник или ID пользователя YummyAnime' });
        return;
      }
      const userJson = (await fetchJsonWithTimeout(
        `https://api.yani.tv/users/${encodeURIComponent(identifier)}`,
        { timeoutMs: 9000 }
      )) as Record<string, any>;
      const u = userJson?.response || userJson || {};
      const userId = Number(u.id || u.user_id || identifier);
      let library: Array<Record<string, unknown>> = [];
      if (Number.isFinite(userId) && userId > 0) {
        try {
          const listsJson = (await fetchJsonWithTimeout(
            `https://api.yani.tv/users/${userId}/lists`,
            { timeoutMs: 9000 }
          )) as Record<string, any>;
          const rawLists = Array.isArray(listsJson?.response) ? listsJson.response : [];
          library = rawLists.flatMap((group: any) => {
            const status = mapYummyStatus(Number(group?.list_id), String(group?.title || ''));
            const items = Array.isArray(group?.anime) ? group.anime : Array.isArray(group?.items) ? group.items : [];
            return items.map((a: any) => ({
              id: Number(a.anime_id || a.id || 0),
              title: String(a.title || a.name || 'Без названия'),
              posterUrl: normalizeYummyPoster(a?.poster?.big || a?.poster?.medium),
              year: a?.year ? Number(a.year) : undefined,
              rating: typeof a?.rating?.average === 'number' ? Number(a.rating.average.toFixed(1)) : undefined,
              episodesTotal: typeof a?.episodes?.count === 'number' ? a.episodes.count : undefined,
              status,
              listId: Number(group?.list_id || 0) || undefined,
              updatedAt: new Date().toISOString(),
            }));
          });
        } catch {
          // списки могут быть скрыты настройками приватности
        }
      }
      res.json({
        profile: {
          authMode: 'publicProfile',
          userId: Number.isFinite(userId) && userId > 0 ? userId : undefined,
          nickname: String(u.nickname || identifier),
          avatarUrl: normalizeYummyPoster(u?.avatars?.big || u?.avatars?.small),
          lastSyncAt: new Date().toISOString(),
        },
        library: library.filter((item) => Number(item.id) > 0),
      });
    } catch (err) {
      res.status(502).json({
        error: `Не удалось синхронизировать профиль YummyAnime: ${err instanceof Error ? err.message : 'ошибка сети'}`,
      });
    }
  });

  // =========================================================
  // 4. Поиск торрентов (JacRed + Nyaa RSS)
  // =========================================================
  app.get('/api/torrents/search', async (req: Request, res: Response) => {
    const query = String(req.query.q || '').trim();
    const jacredRaw = String(req.query.jacredUrl || 'https://jacred.xyz');
    if (!query) {
      res.json({ items: [], source: 'empty' });
      return;
    }

    const cacheKey = `torr:${jacredRaw}:${query.toLowerCase()}`;
    const cached = getCachedOrNull(cacheKey);
    if (cached) {
      res.json({ items: cached, source: 'cache' });
      return;
    }

    const results: Array<Record<string, unknown>> = [];
    const errors: string[] = [];

    // 1. JacRed API
    const jacredBase = validateJacRedBaseUrl(jacredRaw);
    if (jacredBase) {
      try {
        const jrUrl = `${jacredBase.origin}/api/v1.0/torrents?search=${encodeURIComponent(query)}&exact=false`;
        const data = (await fetchJsonWithTimeout(jrUrl, { timeoutMs: 7500 })) as Array<Record<string, any>>;
        if (Array.isArray(data)) {
          for (const item of data.slice(0, 25)) {
            if (!item?.magnet) continue;
            results.push({
              id: `jr-${item.hash || Math.random().toString(36).slice(2)}`,
              title: String(item.title || item.name || 'Раздача'),
              name: item.name ? String(item.name) : undefined,
              size: Number(item.size || 0),
              magnet: String(item.magnet),
              seed: Number(item.sid || item.seed || 0),
              peer: Number(item.pir || item.peer || 0),
              tracker: String(item.tracker || 'JacRed'),
            });
          }
        }
      } catch (err) {
        errors.push(`JacRed: ${err instanceof Error ? err.message : 'ошибка'}`);
      }
    }

    // 2. Nyaa RSS fallback/дополнение
    try {
      const nyaaUrl = `https://nyaa.si/?page=rss&c=1_0&q=${encodeURIComponent(query)}`;
      const xml = await fetchTextWithTimeout(nyaaUrl, 7000);
      const itemBlocks = xml.match(/<item>[\s\S]*?<\/item>/gi) || [];
      for (const block of itemBlocks.slice(0, 15)) {
        const title = extractTag(block, 'title');
        const infoHash = extractTag(block, 'nyaa:infoHash');
        if (!title || !infoHash) continue;
        const sizeText = extractTag(block, 'nyaa:size');
        const seed = Number(extractTag(block, 'nyaa:seeders') || 0);
        const peer = Number(extractTag(block, 'nyaa:leechers') || 0);
        const magnet = `magnet:?xt=urn:btih:${infoHash}&dn=${encodeURIComponent(title)}&tr=http://nyaa.tracker.wf:7777/announce&tr=udp://tracker.opentrackr.org:1337/announce`;
        results.push({
          id: `nyaa-${infoHash}`,
          title,
          size: parseHumanSizeToBytes(sizeText),
          magnet,
          seed,
          peer,
          tracker: 'Nyaa',
        });
      }
    } catch (err) {
      errors.push(`Nyaa: ${err instanceof Error ? err.message : 'ошибка'}`);
    }

    if (results.length > 0) {
      setCache(cacheKey, results);
      res.json({ items: results, source: 'live', warnings: errors });
    } else {
      res.status(502).json({
        items: [],
        source: 'offline',
        error: errors.join(' | ') || 'Внешние трекеры недоступны',
      });
    }
  });

  // =========================================================
  // 5. TorrServer: статус, автозапуск, управление и Range-прокси
  // =========================================================
  app.get('/api/torrserver/setup-guide', (_req: Request, res: Response) => {
    res.json({
      macOS: 'brew install torrserver || скачать бинарник TorrServer-darwin-arm64 и положить в ./bin/torrserver\nchmod +x ./bin/torrserver && ./bin/torrserver --port 18095 --rdb',
      windows: 'Скачать TorrServer-windows-amd64.exe в папку ./bin/TorrServer.exe\nЗапуск: .\\bin\\TorrServer.exe --port 18095 --rdb',
      linux: 'curl -L -o ./bin/torrserver https://github.com/YouROK/TorrServer/releases/latest/download/TorrServer-linux-amd64\nchmod +x ./bin/torrserver && ./bin/torrserver --port 18095 --rdb',
      defaultPort: 18095,
    });
  });

  app.get('/api/torrserver/status', async (req: Request, res: Response) => {
    const requestedUrl = String(req.query.url || 'http://127.0.0.1:18095');
    const binary = await getTorrServerBinary();
    const ffmpeg = await getFfmpegBinary();

    const candidates = [requestedUrl, 'http://127.0.0.1:18095', 'http://127.0.0.1:8090'];
    const uniqueCandidates = [...new Set(candidates)];

    for (const candidate of uniqueCandidates) {
      const parsed = validateTorrServerBaseUrl(candidate);
      if (!parsed) continue;
      try {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 1800);
        const echoRes = await fetch(`${parsed.origin}/echo`, { signal: controller.signal });
        clearTimeout(timer);
        if (echoRes.ok) {
          const version = (await echoRes.text()).trim();
          res.json({
            connected: true,
            url: parsed.origin,
            version: version || 'MatriX',
            binaryFound: Boolean(binary),
            managedPid: managedTorrServer?.pid ?? null,
            ffmpegAvailable: Boolean(ffmpeg),
            checkedAt: new Date().toISOString(),
          });
          return;
        }
      } catch {
        // пробуем следующий порт
      }
    }

    res.json({
      connected: false,
      url: requestedUrl,
      binaryFound: Boolean(binary),
      managedPid: managedTorrServer?.pid ?? null,
      ffmpegAvailable: Boolean(ffmpeg),
      error: binary
        ? 'TorrServer не запущен. Нажмите «Запустить локальный TorrServer».'
        : 'TorrServer не найден на 127.0.0.1:18095 или 8090.',
      checkedAt: new Date().toISOString(),
    });
  });

  app.post('/api/torrserver/start', async (req: Request, res: Response) => {
    const binary = await getTorrServerBinary();
    if (!binary) {
      res.status(404).json({
        error:
          'Бинарник TorrServer не найден в ./bin/ или PATH. Скачайте TorrServer для вашей ОС и поместите рядом с приложением.',
      });
      return;
    }

    const requestedPort = Number(req.body?.port || managedTorrServerPort || 18095);
    const safePort =
      Number.isFinite(requestedPort) && requestedPort >= 1024 && requestedPort <= 65535
        ? requestedPort
        : 18095;

    if (managedTorrServer && !managedTorrServer.killed) {
      res.json({ ok: true, pid: managedTorrServer.pid, port: managedTorrServerPort });
      return;
    }

    try {
      // проверяем, не слушает ли порт уже живой torrserver
      try {
        const probe = await fetchWithTimeout(`http://127.0.0.1:${safePort}/echo`, { method: 'GET' }, 1500);
        if (probe.ok) {
          managedTorrServerPort = safePort;
          res.json({ ok: true, pid: managedTorrServer?.pid ?? null, port: safePort, url: `http://127.0.0.1:${safePort}` });
          return;
        }
      } catch {
        // порт свободен, запускаем новый экземпляр
      }

      ensureDataDir();
      const maxProcs = String(Math.max(1, Math.min(4, Math.floor((os.cpus().length || 2) / 2))));
      const child = spawn(
        binary,
        ['--port', String(safePort), '--path', DATA_DIR, '--rdb'],
        {
          shell: false,
          stdio: 'ignore',
          env: {
            ...process.env,
            GOMAXPROCS: process.env.GOMAXPROCS || maxProcs,
            GOGC: process.env.GOGC || '50',
          },
        }
      );
      managedTorrServer = child;
      managedTorrServerPort = safePort;
      child.on('exit', () => {
        if (managedTorrServer === child) managedTorrServer = null;
      });
      res.json({ ok: true, pid: child.pid, port: safePort, url: `http://127.0.0.1:${safePort}` });
    } catch (err) {
      res.status(500).json({
        error: `Не удалось запустить TorrServer: ${err instanceof Error ? err.message : 'ошибка запуска'}`,
      });
    }
  });

  app.post('/api/torrserver/stop', (_req: Request, res: Response) => {
    stopManagedTorrServer();
    res.json({ ok: true });
  });

  app.post('/api/torrserver/torrents', async (req: Request, res: Response) => {
    const parsed = validateTorrServerBaseUrl(String(req.body?.url || 'http://127.0.0.1:18095'));
    if (!parsed) {
      res.status(400).json({ error: 'Некорректный адрес TorrServer' });
      return;
    }
    const payload = req.body?.payload || { action: 'list' };
    try {
      const data = await fetchJsonWithTimeout(`${parsed.origin}/torrents`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
        timeoutMs: 12000,
      });
      res.json({ ok: true, data });
    } catch (err) {
      res.status(502).json({
        ok: false,
        error: `TorrServer недоступен: ${err instanceof Error ? err.message : 'ошибка сети'}`,
      });
    }
  });

  app.post('/api/torrserver/settings', async (req: Request, res: Response) => {
    const parsed = validateTorrServerBaseUrl(String(req.body?.url || 'http://127.0.0.1:18095'));
    const cacheSizeMB = Number(req.body?.cacheSizeMB || 128);
    if (!parsed) {
      res.status(400).json({ error: 'Некорректный адрес TorrServer' });
      return;
    }
    const safeCacheMB = [64, 128, 256, 512].includes(cacheSizeMB) ? cacheSizeMB : 128;
    try {
      const current = (await fetchJsonWithTimeout(`${parsed.origin}/settings`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ action: 'get' }),
        timeoutMs: 5000,
      })) as Record<string, unknown>;
      const updatedSets = {
        ...current,
        CacheSize: safeCacheMB * 1024 * 1024,
        UseDisk: false,
      };
      await fetch(`${parsed.origin}/settings`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ action: 'set', sets: updatedSets }),
      });
      res.json({ ok: true, cacheSizeMB: safeCacheMB });
    } catch (err) {
      res.status(502).json({
        ok: false,
        error: `Не удалось применить настройки TorrServer: ${err instanceof Error ? err.message : 'ошибка сети'}`,
      });
    }
  });

  // HTTP Range-прокси потока TorrServer (и опц. ffmpeg remux) прямо в <video> браузера
  app.get('/api/torrserver/stream', async (req: Request, res: Response) => {
    const baseUrl = String(req.query.server || 'http://127.0.0.1:18095');
    const link = String(req.query.link || '').trim();
    const index = String(req.query.index || '1').trim();
    const wantRemux = String(req.query.remux || '0') === '1';

    const parsed = validateTorrServerBaseUrl(baseUrl);
    if (!parsed || !link) {
      res.status(400).json({ error: 'Требуются корректные параметры server и link' });
      return;
    }
    if (!/^\d{1,5}$/.test(index)) {
      res.status(400).json({ error: 'Некорректный индекс файла' });
      return;
    }

    const upstreamUrl = new URL(`${parsed.origin}/stream`);
    upstreamUrl.searchParams.set('link', link);
    upstreamUrl.searchParams.set('index', index);
    upstreamUrl.searchParams.set('play', '1');

    // Опциональный remux в browser-friendly fMP4 (H.264/AAC), если установлен ffmpeg
    if (wantRemux) {
      const ffmpeg = await getFfmpegBinary();
      if (ffmpeg) {
        const startSec = Number(req.query.ss || 0);
        const args = ['-hide_banner', '-loglevel', 'error'];
        if (Number.isFinite(startSec) && startSec > 0) {
          args.push('-ss', String(Math.floor(startSec)));
        }
        args.push(
          '-i',
          upstreamUrl.toString(),
          '-map',
          '0:v:0?',
          '-map',
          '0:a:0?',
          '-c:v',
          'copy',
          '-c:a',
          'aac',
          '-b:a',
          '192k',
          '-ac',
          '2',
          '-movflags',
          'frag_keyframe+empty_moov+default_base_moof',
          '-f',
          'mp4',
          'pipe:1'
        );
        res.setHeader('Content-Type', 'video/mp4');
        res.setHeader('Cache-Control', 'no-store');
        const ff = spawn(ffmpeg, args, { shell: false });
        ff.stdout.pipe(res);
        ff.on('error', () => {
          if (!res.headersSent) {
            res.status(502).end('Ошибка ffmpeg remux');
          } else {
            res.end();
          }
        });
        req.on('close', () => {
          ff.kill('SIGKILL');
        });
        return;
      }
    }

    // Прямой HTTP Range-прокси без буферизации в память Node.js
    const transport = upstreamUrl.protocol === 'https:' ? https : http;
    const proxyHeaders: Record<string, string> = {};
    if (req.headers.range) {
      proxyHeaders['Range'] = String(req.headers.range);
    }

    const proxyReq = transport.request(
      upstreamUrl,
      { method: 'GET', headers: proxyHeaders },
      (proxyRes) => {
        const passHeaders = [
          'content-type',
          'content-length',
          'content-range',
          'accept-ranges',
          'content-disposition',
        ];
        for (const h of passHeaders) {
          const val = proxyRes.headers[h];
          if (val !== undefined) res.setHeader(h, val);
        }
        if (!res.getHeader('accept-ranges')) {
          res.setHeader('Accept-Ranges', 'bytes');
        }
        res.status(proxyRes.statusCode || 200);
        proxyRes.pipe(res);
      }
    );

    proxyReq.on('error', (err) => {
      if (!res.headersSent) {
        res.status(502).json({
          error: `Не удалось подключиться к потоку TorrServer: ${err.message}`,
        });
      }
    });

    req.on('close', () => {
      proxyReq.destroy();
    });

    proxyReq.end();
  });

  // =========================================================
  // 6. Health / allowlist guard (проверка хоста)
  // =========================================================
  app.get('/api/meta/providers', (_req: Request, res: Response) => {
    res.json({ allowedHosts: [...ALLOWED_METADATA_HOSTS], version: APP_VERSION });
  });

  // =========================================================
  // 7. Проверка и установка обновлений из GitHub Releases
  // =========================================================
  app.get('/api/update/check', async (_req: Request, res: Response) => {
    try {
      const ghRes = await fetch(GITHUB_LATEST_RELEASE_API, {
        headers: {
          Accept: 'application/vnd.github+json',
          'User-Agent': `AnimeStream-Web/${APP_VERSION}`,
        },
      });
      if (!ghRes.ok) {
        return res.status(502).json({ error: `GitHub вернул HTTP ${ghRes.status}` });
      }
      const data = (await ghRes.json()) as {
        tag_name?: string;
        assets?: Array<{ name?: string; browser_download_url?: string; size?: number }>;
      };
      const tag = String(data.tag_name || '').trim();
      const latestVersion = tag.replace(/^[vV]/, '');
      const hasUpdate = latestVersion ? compareSemver(latestVersion, APP_VERSION) > 0 : false;
      const targetName = expectedServerAssetName();
      const asset = (data.assets || []).find(
        (a) =>
          a.name === targetName &&
          typeof a.browser_download_url === 'string' &&
          a.browser_download_url.startsWith(ALLOWED_RELEASE_DOWNLOAD_PREFIX)
      );
      return res.json({
        currentVersion: APP_VERSION,
        latestVersion: latestVersion || APP_VERSION,
        hasUpdate: hasUpdate && Boolean(asset),
        assetName: asset?.name || targetName,
        downloadUrl: asset?.browser_download_url || null,
        size: asset?.size || 0,
        isCompiledBinary,
      });
    } catch (err) {
      return res.status(502).json({
        error: err instanceof Error ? err.message : 'Ошибка проверки обновлений',
      });
    }
  });

  app.post('/api/update/apply', async (req: Request, res: Response) => {
    try {
      if (!isCompiledBinary) {
        return res.status(400).json({
          error: 'Автообновление работает в собранном бинарнике. Из исходников обнови через git pull.',
        });
      }
      const downloadUrl = String((req.body as { downloadUrl?: string } | undefined)?.downloadUrl || '');
      const assetName = String((req.body as { assetName?: string } | undefined)?.assetName || expectedServerAssetName());
      if (
        !downloadUrl.startsWith(ALLOWED_RELEASE_DOWNLOAD_PREFIX) ||
        assetName !== expectedServerAssetName()
      ) {
        return res.status(400).json({ error: 'Недопустимый адрес или имя архива обновления' });
      }

      const workDir = fs.mkdtempSync(path.join(os.tmpdir(), 'animestream-update-'));
      const archivePath = path.join(workDir, assetName);
      const extractDir = path.join(workDir, 'extracted');
      fs.mkdirSync(extractDir, { recursive: true });

      const dlRes = await fetch(downloadUrl, {
        headers: { 'User-Agent': `AnimeStream-Web/${APP_VERSION}` },
      });
      if (!dlRes.ok) {
        throw new Error(`Ошибка скачивания: HTTP ${dlRes.status}`);
      }
      const arrBuf = await dlRes.arrayBuffer();
      if (arrBuf.byteLength < 100_000) {
        throw new Error('Скачанный архив поврежден');
      }
      fs.writeFileSync(archivePath, Buffer.from(arrBuf));

      if (process.platform === 'win32') {
        await execFileAsync('powershell', [
          '-NoProfile',
          '-Command',
          `Expand-Archive -LiteralPath '${archivePath.replace(/'/g, "''")}' -DestinationPath '${extractDir.replace(/'/g, "''")}' -Force`,
        ]);
      } else if (process.platform === 'darwin') {
        await execFileAsync('unzip', ['-oq', archivePath, '-d', extractDir]);
      } else {
        await execFileAsync('tar', ['-xzf', archivePath, '-C', extractDir]);
      }

      const binName = process.platform === 'win32' ? 'animestream-server.exe' : 'animestream-server';
      const newBin = path.join(extractDir, binName);
      const newDist = path.join(extractDir, 'dist');
      if (!fs.existsSync(newBin) || !fs.existsSync(path.join(newDist, 'index.html'))) {
        throw new Error('В архиве не найдены бинарник или папка dist/');
      }

      // замена бинарника и dist после выхода без удаления data/state.json
      const targetBin = path.join(BASE_DIR, binName);
      const targetDist = path.join(BASE_DIR, 'dist');
      const pid = process.pid;

      if (process.platform === 'win32') {
        const scriptPath = path.join(workDir, 'apply_update.ps1');
        const ps = [
          `$ErrorActionPreference = 'Stop'`,
          `while (Get-Process -Id ${pid} -ErrorAction SilentlyContinue) { Start-Sleep -Milliseconds 250 }`,
          `Copy-Item -LiteralPath '${newBin.replace(/'/g, "''")}' -Destination '${targetBin.replace(/'/g, "''")}' -Force`,
          `if (Test-Path -LiteralPath '${targetDist.replace(/'/g, "''")}') { Remove-Item -LiteralPath '${targetDist.replace(/'/g, "''")}' -Recurse -Force }`,
          `Copy-Item -LiteralPath '${newDist.replace(/'/g, "''")}' -Destination '${targetDist.replace(/'/g, "''")}' -Recurse -Force`,
          `Start-Process -FilePath '${targetBin.replace(/'/g, "''")}' -WorkingDirectory '${BASE_DIR.replace(/'/g, "''")}'`,
          `Remove-Item -LiteralPath '${workDir.replace(/'/g, "''")}' -Recurse -Force`,
        ].join('\n');
        fs.writeFileSync(scriptPath, ps, 'utf8');
        const child = spawn('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', scriptPath], {
          detached: true,
          stdio: 'ignore',
        });
        child.unref();
      } else {
        const scriptPath = path.join(workDir, 'apply_update.sh');
        const sh = `#!/bin/sh
PID="$1"
NEW_BIN="$2"
NEW_DIST="$3"
DST_BIN="$4"
DST_DIST="$5"
WORK="$6"
while kill -0 "$PID" 2>/dev/null; do
  sleep 0.2
done
rm -rf "$DST_DIST" && cp -R "$NEW_DIST" "$DST_DIST"
mv -f "$NEW_BIN" "$DST_BIN"
chmod +x "$DST_BIN"
if command -v xattr >/dev/null 2>&1; then
  xattr -cr "$DST_BIN" 2>/dev/null || true
fi
nohup "$DST_BIN" >/dev/null 2>&1 &
rm -rf "$WORK"
`;
        fs.writeFileSync(scriptPath, sh, { mode: 0o755 });
        const child = spawn('/bin/sh', [scriptPath, String(pid), newBin, newDist, targetBin, targetDist, workDir], {
          detached: true,
          stdio: 'ignore',
        });
        child.unref();
      }

      res.json({ ok: true, message: 'Обновление установлено, сервер перезапускается...' });
      setTimeout(() => {
        stopManagedTorrServer();
        process.exit(0);
      }, 450);
    } catch (err) {
      return res.status(500).json({
        error: err instanceof Error ? err.message : 'Ошибка установки обновления',
      });
    }
  });

  return app;
}

async function main() {
  const app = buildApp();

  if (!isProduction) {
    const { createServer: createViteServer } = await import('vite');
    const vite = await createViteServer({
      server: { middlewareMode: true },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else {
    const distCandidates = [path.resolve(BASE_DIR, 'dist'), path.resolve(process.cwd(), 'dist')];
    const distDir =
      distCandidates.find((p) => fs.existsSync(path.join(p, 'index.html'))) || distCandidates[0];
    app.use(express.static(distDir));
    app.get('*', (_req, res) => {
      res.sendFile(path.resolve(distDir, 'index.html'));
    });
  }

  const server = app.listen(PORT, '0.0.0.0', () => {
    console.log(`AnimeStream Web запущен на http://localhost:${PORT}`);
  });

  const cleanup = () => {
    stopManagedTorrServer();
    server.close(() => process.exit(0));
  };
  process.on('SIGINT', cleanup);
  process.on('SIGTERM', cleanup);
}

main().catch((err) => {
  console.error('Ошибка запуска сервера:', err);
  process.exit(1);
});
