import React, { useState } from 'react';
import { Film, Play, Sparkles, Moon, Star, Diamond, Flame, Building2 } from 'lucide-react';
import { AppIconOption, getAppIconById } from '../lib/icons';

export function TorrentGlyph({ size = 18 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden="true">
      <rect width="24" height="24" rx="6" fill="#3B82F6" />
      <path
        d="M12 5.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13zm0 1.6a4.9 4.9 0 1 1 0 9.8 4.9 4.9 0 0 1 0-9.8zm-1 1.7v4.1L9.3 11.2 8.2 12.3l3.8 3.8 3.8-3.8-1.1-1.1-1.7 1.7V8.8h-2z"
        fill="#FFFFFF"
      />
    </svg>
  );
}

export function YummyGlyph({ size = 18 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden="true">
      <rect width="24" height="24" rx="6" fill="#E84A6A" />
      <path
        d="M7.2 6.5h2.5l2.3 4.6 2.3-4.6h2.5l-3.6 6.8V17.5h-2.4v-4.2L7.2 6.5z"
        fill="#FFFFFF"
      />
    </svg>
  );
}

export function AppIconTile({
  option,
  iconId,
  size = 28,
}: {
  option?: AppIconOption;
  iconId?: string;
  size?: number;
}) {
  const [imgFailed, setImgFailed] = useState(false);
  const resolved = option ?? getAppIconById(iconId || 'light_ice_flat');

  if (resolved.imageUrl && !imgFailed) {
    return (
      <img
        src={resolved.imageUrl}
        alt={resolved.title}
        referrerPolicy="no-referrer"
        onError={() => setImgFailed(true)}
        style={{ width: size, height: size }}
        className="rounded-lg object-cover shrink-0 border border-black/10 dark:border-white/10"
      />
    );
  }

  const glyphSize = Math.round(size * 0.48);
  const renderGlyph = () => {
    switch (resolved.glyph) {
      case 'spark':
        return <Sparkles size={glyphSize} color={resolved.accent} />;
      case 'moon':
        return <Moon size={glyphSize} color={resolved.accent} />;
      case 'star':
        return <Star size={glyphSize} color={resolved.accent} />;
      case 'diamond':
        return <Diamond size={glyphSize} color={resolved.accent} />;
      case 'fox':
        return <Flame size={glyphSize} color={resolved.accent} />;
      case 'city':
        return <Building2 size={glyphSize} color={resolved.accent} />;
      default:
        return <Play size={glyphSize} color={resolved.accent} fill={resolved.accent} />;
    }
  };

  return (
    <div
      style={{
        width: size,
        height: size,
        backgroundColor: resolved.bg ?? '#1D212A',
      }}
      className="rounded-lg flex items-center justify-center shrink-0 border border-black/10 dark:border-white/10"
    >
      {renderGlyph()}
    </div>
  );
}

export function PosterImage({
  src,
  alt,
  className = '',
}: {
  src?: string;
  alt: string;
  className?: string;
}) {
  const [broken, setBroken] = useState(false);

  if (!src || broken) {
    return (
      <div
        className={`flex flex-col items-center justify-center gap-1.5 bg-gradient-to-br from-[#232938] to-[#171B24] text-[#9AA4B8] px-2 text-center select-none ${className}`}
        aria-label={alt}
      >
        <Film size={20} className="opacity-70" />
        <span className="text-[11px] leading-tight line-clamp-2 font-medium">{alt}</span>
      </div>
    );
  }

  return (
    <img
      src={src}
      alt={alt}
      loading="lazy"
      referrerPolicy="no-referrer"
      onError={() => setBroken(true)}
      className={`object-cover ${className}`}
    />
  );
}
