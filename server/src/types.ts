export type AppWorkspace = 'yummyanime' | 'torrents';

export type LibrarySortOrder = 'updatedAt' | 'title' | 'rating' | 'progress';

export type YummyAuthMode = 'none' | 'publicProfile' | 'token';

export type MetadataProvider = 'yummyanime' | 'aniliberty' | 'shikimori';

export type AppThemeMode = 'system' | 'light' | 'dark';

export type SettingsTab = 'appearance' | 'system' | 'data' | 'logs';

export type WatchStatus = 'watching' | 'completed' | 'planned' | 'onHold';

export type EpisodeStatus = 'completed' | 'watching' | 'planned';

export type LibraryTab = 'watching' | 'completed' | 'planned' | 'onHold' | 'all';

export interface YummyProfile {
  authMode: YummyAuthMode;
  userId?: number;
  nickname: string;
  avatarUrl?: string;
  token?: string;
  lastSyncAt?: string;
  counts?: {
    watching: number;
    completed: number;
    planned: number;
    onHold: number;
  };
}

export interface YummyLibraryEntry {
  id: number;
  title: string;
  englishTitle?: string;
  posterUrl?: string;
  year?: number;
  rating?: number;
  episodesTotal?: number;
  episodesWatched?: number;
  status: WatchStatus;
  listId?: number;
  updatedAt: string;
  lastPlayer?: string;
  lastDubbing?: string;
  lastEpisode?: number;
  episodeStatuses?: Record<number, EpisodeStatus>;
  description?: string;
  genres?: string[];
}

export interface YummyVideoItem {
  id: string;
  player: string;
  dubbing: string;
  episodeNumber: number;
  iframeUrl: string;
  streamUrl?: string;
  isHls?: boolean;
  unavailable?: boolean;
  unavailableReason?: string;
  duration?: number;
  openingSkip?: { time: number; length: number } | null;
  endingSkip?: { time: number; length: number } | null;
  label?: string;
}

export interface TorrentFileStat {
  id: number;
  path: string;
  length: number;
  episodeNumber?: number;
  /** Если задано — локальный или прямой URL для мгновенного воспроизведения без TorrServer */
  directUrl?: string;
}

export interface TorrentItem {
  hash: string;
  title: string;
  name?: string;
  poster?: string;
  torrentSize: number;
  stat?: number;
  statString?: string;
  activePeers?: number;
  totalPeers?: number;
  connectedSeeders?: number;
  downloadSpeed?: number;
  timestamp?: number;
  fileStats: TorrentFileStat[];
  sourceLabel?: string;
  isDemo?: boolean;
  isLocalFile?: boolean;
}

export interface SearchResult {
  id: string;
  title: string;
  name?: string;
  size: number;
  magnet: string;
  seed: number;
  peer: number;
  tracker: string;
  quality?: string;
  poster?: string;
}

export interface CatalogAnime {
  id: number;
  title: string;
  originalTitle?: string;
  posterUrl?: string;
  year?: string;
  score?: string;
  kind?: string;
  status?: string;
  episodes?: number;
  episodesAired?: number;
  description?: string;
  genres?: string[];
  provider: MetadataProvider;
}

export interface PlannedAnime {
  id: string;
  title: string;
  posterUrl?: string;
  year?: string;
  score?: string;
  episodes?: number;
  addedAt: string;
}

export interface BookmarkItem {
  id: string;
  title: string;
  note?: string;
  posterUrl?: string;
  torrentHash?: string;
  animeId?: number;
  episode?: number;
  timeSeconds?: number;
  createdAt: string;
}

export interface TorrentProgress {
  status: WatchStatus;
  watchedFileIds: number[];
  watchedEpisodes: number[];
  episodeStatuses?: Record<string, EpisodeStatus>;
  lastFileId?: number;
  lastEpisode?: number;
  lastPositionSeconds?: number;
  episodeLengthMinutes?: number;
  customEpisodeCount?: number;
  notes?: string;
  updatedAt: string;
}

export interface AppState {
  progress: Record<string, TorrentProgress>;
  plannedAnimes: PlannedAnime[];
  bookmarks: BookmarkItem[];
  cachedTorrents: TorrentItem[];
  fileDurations: Record<string, number>;
  torrentPosters: Record<string, string>;
  jacredUrl: string;
  torrServerUrl: string;
  autoStartTorrServer: boolean;
  useFfmpegRemux: boolean;
  cacheSizeMB: number;
  selectedIconId: string;
  themeMode: AppThemeMode;
  showAllTab: boolean;
  metadataProvider: MetadataProvider;
  lightweightMode: boolean;
  activeWorkspace: AppWorkspace;
  combineWorkspaces: boolean;
  sortOrder: LibrarySortOrder;
  yummyLibrary: YummyLibraryEntry[];
  yummyProfile: YummyProfile;
  disableAnimations: boolean;
  showTimecodesButton: boolean;
}

export type DetailSection =
  | { type: 'home' }
  | { type: 'torrent'; hash: string }
  | { type: 'online'; animeId: number; title: string; posterUrl?: string }
  | { type: 'settings' };

export type LogLevel = 'info' | 'warn' | 'error';

export interface LogEntry {
  id: string;
  timestamp: string;
  level: LogLevel;
  category: string;
  message: string;
}

export interface TorrServerStatus {
  connected: boolean;
  url: string;
  version?: string;
  binaryFound?: boolean;
  managedPid?: number | null;
  ffmpegAvailable?: boolean;
  cacheSizeMB?: number;
  error?: string;
  checkedAt: string;
}

export interface ActivePlayerSession {
  title: string;
  subtitle: string;
  torrentHash: string;
  fileId: number;
  filePath: string;
  fileLength: number;
  episodeNumber: number;
  startSeconds: number;
  streamUrl: string;
  rawTorrServerUrl?: string;
  magnetUrl?: string;
  isCombinedFile: boolean;
  combinedEpisodeMinutes: number;
  combinedTotalEpisodes: number;
  useRemux: boolean;
  isDirectOrLocal: boolean;
  isDemoStream?: boolean;
}

export const WORKSPACE_LABELS: Record<AppWorkspace, string> = {
  yummyanime: 'YummyAnime',
  torrents: 'Торренты',
};

export const SORT_ORDER_LABELS: Record<LibrarySortOrder, string> = {
  updatedAt: 'По обновлению',
  title: 'По названию',
  rating: 'По рейтингу',
  progress: 'По прогрессу',
};

export const STATUS_LABELS: Record<WatchStatus, string> = {
  watching: 'Смотрю',
  completed: 'Просмотрено',
  planned: 'Планы',
  onHold: 'Отложено',
};

export const TAB_LABELS: Record<LibraryTab, string> = {
  watching: 'Смотрю',
  completed: 'Просмотрено',
  planned: 'Планы',
  onHold: 'Отложено',
  all: 'Все',
};

export const STATUS_COLORS: Record<WatchStatus, string> = {
  watching: '#29B861',
  planned: '#EB8A24',
  onHold: '#995CE6',
  completed: '#7A828F',
};

export const EPISODE_STATUS_LABELS: Record<EpisodeStatus, string> = {
  completed: 'Посмотрел',
  watching: 'Буду смотреть',
  planned: 'В планах',
};

export const EPISODE_STATUS_COLORS: Record<EpisodeStatus, string> = {
  completed: '#29C76B',
  watching: '#3B82F6',
  planned: '#EB8A24',
};

export const PROVIDER_META: Record<MetadataProvider, { title: string; subtitle: string }> = {
  yummyanime: {
    title: 'YummyAnime',
    subtitle: 'Каталог обложек, поиск и онлайн-плеер',
  },
  aniliberty: {
    title: 'AniLiberty',
    subtitle: 'Каталог и обложки релизов AniLibria',
  },
  shikimori: {
    title: 'Shikimori',
    subtitle: 'Запасной каталог обложек и метаданных',
  },
};

export const DEFAULT_APP_STATE: AppState = {
  progress: {},
  plannedAnimes: [],
  bookmarks: [],
  cachedTorrents: [],
  fileDurations: {},
  torrentPosters: {},
  jacredUrl: 'https://jacred.xyz',
  torrServerUrl: 'http://127.0.0.1:18095',
  autoStartTorrServer: true,
  useFfmpegRemux: false,
  cacheSizeMB: 128,
  selectedIconId: 'light_ice_flat',
  themeMode: 'dark',
  showAllTab: true,
  metadataProvider: 'yummyanime',
  lightweightMode: false,
  activeWorkspace: 'torrents',
  combineWorkspaces: false,
  sortOrder: 'updatedAt',
  yummyLibrary: [],
  yummyProfile: {
    authMode: 'none',
    nickname: '',
  },
  disableAnimations: false,
  showTimecodesButton: true,
};
