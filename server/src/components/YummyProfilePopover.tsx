import React, { useState } from 'react';
import { RefreshCw, LogOut, UserCheck, KeyRound, X } from 'lucide-react';
import { useApp } from '../context/AppContext';
import { YummyLibraryEntry } from '../types';
import { getErrorMessage } from '../lib/helpers';

export function YummyProfilePopover({ onClose }: { onClose: () => void }) {
  const { state, updateState, addLog, showToast } = useApp();
  const [mode, setMode] = useState<'publicProfile' | 'token'>(
    state.yummyProfile.authMode === 'token' ? 'token' : 'publicProfile'
  );
  const [identifier, setIdentifier] = useState(state.yummyProfile.nickname || '');
  const [token, setToken] = useState(state.yummyProfile.token || '');
  const [login, setLogin] = useState('');
  const [password, setPassword] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleSync = async () => {
    setError(null);
    setLoading(true);
    try {
      const res = await fetch('/api/yummy/profile/sync', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          mode,
          identifier: identifier.trim(),
          token: token.trim(),
        }),
      });
      const data = (await res.json()) as {
        profile?: typeof state.yummyProfile;
        library?: YummyLibraryEntry[];
        error?: string;
      };
      if (!res.ok || data.error) {
        throw new Error(data.error || 'Не удалось синхронизировать профиль');
      }
      const syncedLib = Array.isArray(data.library) ? data.library : [];
      const counts = {
        watching: syncedLib.filter((i) => i.status === 'watching').length,
        completed: syncedLib.filter((i) => i.status === 'completed').length,
        planned: syncedLib.filter((i) => i.status === 'planned').length,
        onHold: syncedLib.filter((i) => i.status === 'onHold').length,
      };
      updateState((prev) => ({
        ...prev,
        yummyProfile: {
          ...prev.yummyProfile,
          ...data.profile,
          authMode: mode,
          token: mode === 'token' ? token.trim() : undefined,
          counts,
        },
        yummyLibrary: syncedLib.length > 0 ? syncedLib : prev.yummyLibrary,
      }));
      addLog('info', 'YummyAnime', `Профиль синхронизирован: ${syncedLib.length} тайтлов.`);
      showToast(`Синхронизировано тайтлов: ${syncedLib.length}`);
      onClose();
    } catch (err) {
      const msg = getErrorMessage(err);
      setError(msg);
      addLog('error', 'YummyAnime', msg);
    } finally {
      setLoading(false);
    }
  };

  const handlePasswordLogin = async () => {
    setError(null);
    setLoading(true);
    try {
      const res = await fetch('/api/yummy/login', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ login: login.trim(), password }),
      });
      const data = (await res.json()) as { token?: string; error?: string };
      if (!res.ok || !data.token) {
        throw new Error(data.error || 'Не удалось войти');
      }
      setToken(data.token);
      setPassword('');
      setMode('token');
      showToast('Токен получен — нажмите «Синхронизировать»');
    } catch (err) {
      setError(getErrorMessage(err));
    } finally {
      setLoading(false);
    }
  };

  const handleDisconnect = () => {
    updateState((prev) => ({
      ...prev,
      yummyProfile: { authMode: 'none', nickname: '' },
    }));
    showToast('Профиль YummyAnime отключён');
    onClose();
  };

  const counts = {
    watching: state.yummyLibrary.filter((i) => i.status === 'watching').length,
    completed: state.yummyLibrary.filter((i) => i.status === 'completed').length,
    planned: state.yummyLibrary.filter((i) => i.status === 'planned').length,
    onHold: state.yummyLibrary.filter((i) => i.status === 'onHold').length,
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4" onClick={onClose}>
      <div
        onClick={(e) => e.stopPropagation()}
        className="w-full max-w-md rounded-2xl border border-[var(--border-subtle)] bg-[var(--surface)] p-5 shadow-2xl"
      >
        <div className="flex items-center justify-between gap-4 mb-4">
          <div>
            <h2 className="text-[16px] font-semibold text-[var(--text-primary)]">
              Профиль YummyAnime
            </h2>
            <p className="text-[12px] text-[var(--text-muted)] mt-0.5">
              Синхронизация списков без пароля или по токену
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Закрыть"
            className="w-8 h-8 rounded-lg flex items-center justify-center text-[var(--text-muted)] hover:text-[var(--text-primary)] hover:bg-[var(--surface-elevated)]"
          >
            <X size={16} />
          </button>
        </div>

        {/* Текущие счётчики */}
        <div className="grid grid-cols-4 gap-2 mb-4 pb-4 border-b border-[var(--border-subtle)] text-center">
          <div>
            <div className="font-mono-tabular text-[15px] font-semibold text-[#29B861]">
              {counts.watching}
            </div>
            <div className="text-[11px] text-[var(--text-muted)]">Смотрю</div>
          </div>
          <div>
            <div className="font-mono-tabular text-[15px] font-semibold text-[#EB8A24]">
              {counts.planned}
            </div>
            <div className="text-[11px] text-[var(--text-muted)]">Планы</div>
          </div>
          <div>
            <div className="font-mono-tabular text-[15px] font-semibold text-[#995CE6]">
              {counts.onHold}
            </div>
            <div className="text-[11px] text-[var(--text-muted)]">Отложено</div>
          </div>
          <div>
            <div className="font-mono-tabular text-[15px] font-semibold text-[#7A828F]">
              {counts.completed}
            </div>
            <div className="text-[11px] text-[var(--text-muted)]">Просм.</div>
          </div>
        </div>

        {/* Сегментированный переключатель режима */}
        <div className="grid grid-cols-2 gap-1 p-1 rounded-lg bg-[var(--canvas)] border border-[var(--border-subtle)] mb-4">
          <button
            type="button"
            onClick={() => setMode('publicProfile')}
            className={`inline-flex items-center justify-center gap-1.5 py-1.5 text-[12px] font-medium rounded-md transition-colors whitespace-nowrap ${
              mode === 'publicProfile'
                ? 'bg-[var(--surface)] text-[var(--text-primary)] shadow-sm'
                : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
            }`}
          >
            <UserCheck size={14} />
            <span>По нику или ID</span>
          </button>
          <button
            type="button"
            onClick={() => setMode('token')}
            className={`inline-flex items-center justify-center gap-1.5 py-1.5 text-[12px] font-medium rounded-md transition-colors whitespace-nowrap ${
              mode === 'token'
                ? 'bg-[var(--surface)] text-[var(--text-primary)] shadow-sm'
                : 'text-[var(--text-muted)] hover:text-[var(--text-primary)]'
            }`}
          >
            <KeyRound size={14} />
            <span>По токену</span>
          </button>
        </div>

        {mode === 'publicProfile' ? (
          <div className="space-y-3">
            <div>
              <label className="block text-[12px] text-[var(--text-secondary)] mb-1">
                Никнейм или числовой ID пользователя
              </label>
              <input
                type="text"
                value={identifier}
                onChange={(e) => setIdentifier(e.target.value)}
                placeholder="Например: 123456 или savvy"
                className="w-full h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[13px] text-[var(--text-primary)] focus:border-[var(--yummy-accent)] outline-none"
              />
            </div>
          </div>
        ) : (
          <div className="space-y-3">
            <div>
              <label className="block text-[12px] text-[var(--text-secondary)] mb-1">
                Bearer-токен YummyAnime
              </label>
              <input
                type="password"
                value={token}
                onChange={(e) => setToken(e.target.value)}
                placeholder="Вставьте токен профиля"
                className="w-full h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[13px] text-[var(--text-primary)] focus:border-[var(--yummy-accent)] outline-none"
              />
            </div>
            <div className="pt-2 border-t border-[var(--border-subtle)] space-y-2">
              <div className="text-[11px] text-[var(--text-muted)]">
                Или получите токен по логину и паролю:
              </div>
              <div className="grid grid-cols-2 gap-2">
                <input
                  type="text"
                  value={login}
                  onChange={(e) => setLogin(e.target.value)}
                  placeholder="Логин / почта"
                  className="h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[13px] text-[var(--text-primary)] outline-none"
                />
                <input
                  type="password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="Пароль"
                  className="h-9 px-3 rounded-lg bg-[var(--input)] border border-[var(--border-subtle)] text-[13px] text-[var(--text-primary)] outline-none"
                />
              </div>
              <button
                type="button"
                disabled={loading || !login.trim() || !password}
                onClick={handlePasswordLogin}
                className="w-full h-8 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[12px] font-medium text-[var(--text-primary)] hover:border-[var(--border-hover)] disabled:opacity-50"
              >
                Войти и получить токен
              </button>
            </div>
          </div>
        )}

        {error && (
          <div className="mt-3 px-3 py-2 rounded-lg bg-red-500/10 border border-red-500/25 text-[12px] text-red-600 dark:text-red-400">
            {error}
          </div>
        )}

        <div className="mt-5 flex items-center justify-between gap-2">
          {state.yummyProfile.authMode !== 'none' ? (
            <button
              type="button"
              onClick={handleDisconnect}
              className="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg text-[12px] font-medium text-red-600 dark:text-red-400 hover:bg-red-500/10"
            >
              <LogOut size={14} />
              <span>Отключить</span>
            </button>
          ) : (
            <span />
          )}

          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={onClose}
              className="px-3.5 py-2 rounded-lg border border-[var(--border-subtle)] bg-[var(--surface-elevated)] text-[13px] font-medium text-[var(--text-primary)]"
            >
              Отмена
            </button>
            <button
              type="button"
              disabled={loading || (mode === 'publicProfile' ? !identifier.trim() : !token.trim())}
              onClick={handleSync}
              className="inline-flex items-center gap-1.5 px-4 py-2 rounded-lg bg-[var(--yummy-accent)] text-white text-[13px] font-medium hover:opacity-90 disabled:opacity-50"
            >
              <RefreshCw size={14} className={loading ? 'animate-spin' : ''} />
              <span>Синхронизировать</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
