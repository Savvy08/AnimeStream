export interface AppIconOption {
  id: string;
  title: string;
  category: 'Обычные' | 'Подборка' | 'Аниме' | 'Аниме-девушки';
  imageUrl?: string;
  bg?: string;
  accent?: string;
  glyph?: string;
}

export const APP_ICON_CATEGORIES: AppIconOption['category'][] = [
  'Обычные',
  'Подборка',
  'Аниме',
  'Аниме-девушки',
];

export const APP_ICON_OPTIONS: AppIconOption[] = [
  {
    id: 'light_ice_flat',
    title: 'Лед и сапфир',
    category: 'Обычные',
    imageUrl: '/src/assets/images/icon_ice_sapphire_1798626089495.jpg',
    bg: '#DCEBFF',
    accent: '#2563EB',
  },
  {
    id: 'gen_anime_1',
    title: 'Тории и луна',
    category: 'Аниме',
    imageUrl: '/src/assets/images/icon_torii_moon_1798626089510.jpg',
    bg: '#13203D',
    accent: '#9E1B32',
  },
  {
    id: 'gen_minimal_1',
    title: 'Обсидиан',
    category: 'Обычные',
    bg: '#161920',
    accent: '#3B82F6',
    glyph: 'play',
  },
  {
    id: 'gen_minimal_2',
    title: 'Кармин',
    category: 'Обычные',
    bg: '#2A141B',
    accent: '#E84D70',
    glyph: 'spark',
  },
  {
    id: 'user_5',
    title: 'Катана',
    category: 'Подборка',
    bg: '#1B2230',
    accent: '#93C5FD',
    glyph: 'blade',
  },
  {
    id: 'user_4',
    title: 'Кицунэ',
    category: 'Подборка',
    bg: '#182420',
    accent: '#F59E0B',
    glyph: 'fox',
  },
  {
    id: 'user_2',
    title: 'Сакура и луна',
    category: 'Подборка',
    bg: '#251D2C',
    accent: '#F472B6',
    glyph: 'moon',
  },
  {
    id: 'gen_anime_2',
    title: 'Неон-Токио',
    category: 'Аниме',
    bg: '#0E1729',
    accent: '#38BDF8',
    glyph: 'city',
  },
  {
    id: 'gen_girl_1',
    title: 'Серебро',
    category: 'Аниме-девушки',
    bg: '#222634',
    accent: '#CBD5E1',
    glyph: 'star',
  },
  {
    id: 'gen_girl_2',
    title: 'Сапфир',
    category: 'Аниме-девушки',
    bg: '#172554',
    accent: '#60A5FA',
    glyph: 'diamond',
  },
];

export function getAppIconById(iconId: string): AppIconOption {
  return APP_ICON_OPTIONS.find((item) => item.id === iconId) ?? APP_ICON_OPTIONS[0];
}

export function buildFaviconDataUrl(option: AppIconOption): string {
  const bg = encodeURIComponent(option.bg ?? '#3B82F6');
  const accent = encodeURIComponent(option.accent ?? '#FFFFFF');
  return `data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'%3E%3Crect width='24' height='24' rx='6' fill='${bg}'/%3E%3Cpath d='M9 7l8 5-8 5V7z' fill='${accent}'/%3E%3C/svg%3E`;
}
