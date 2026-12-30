package com.example.data.local

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.example.core.AppIconManager
import com.example.data.model.AppSettings
import com.example.data.model.AppThemeMode
import com.example.data.model.AppWorkspace
import com.example.data.model.LibrarySortOrder
import com.example.data.model.MetadataProvider
import com.example.data.model.PlayerMode
import com.example.data.model.YummyAuthMode
import com.example.data.model.YummyProfile
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

private val Context.animeDataStore: DataStore<Preferences> by preferencesDataStore(name = "animestream_prefs")

class SettingsStore(private val context: Context) {
    private object Keys {
        val THEME_MODE = stringPreferencesKey("theme_mode")
        val ACTIVE_WORKSPACE = stringPreferencesKey("active_workspace")
        val SORT_ORDER = stringPreferencesKey("sort_order")
        val COMBINE_WORKSPACES = booleanPreferencesKey("combine_workspaces")
        val ANIMATIONS_ENABLED = booleanPreferencesKey("animations_enabled")
        val LIGHTWEIGHT_MODE = booleanPreferencesKey("lightweight_mode")
        val SHOW_TIMECODES_BUTTON = booleanPreferencesKey("show_timecodes_button")
        val SELECTED_ICON_ID = stringPreferencesKey("selected_icon_id")
        val METADATA_PROVIDER = stringPreferencesKey("metadata_provider")
        val TORRSERVER_URL = stringPreferencesKey("torrserver_url")
        val JACRED_URL = stringPreferencesKey("jacred_url")
        val RAM_CACHE_MB = intPreferencesKey("ram_cache_mb")
        val PLAYER_MODE = stringPreferencesKey("player_mode")
        val ADBLOCK_ENABLED = booleanPreferencesKey("adblock_enabled")

        val PROFILE_MODE = stringPreferencesKey("profile_mode")
        val PROFILE_USER_ID = intPreferencesKey("profile_user_id")
        val PROFILE_NICKNAME = stringPreferencesKey("profile_nickname")
        val PROFILE_AVATAR_URL = stringPreferencesKey("profile_avatar_url")
        val PROFILE_TOKEN = stringPreferencesKey("profile_token")
        val PROFILE_LAST_SYNC = longPreferencesKey("profile_last_sync")
    }

    val settingsFlow: Flow<AppSettings> = context.animeDataStore.data.map { prefs ->
        AppSettings(
            themeMode = AppThemeMode.fromRaw(prefs[Keys.THEME_MODE]),
            activeWorkspace = AppWorkspace.fromRaw(prefs[Keys.ACTIVE_WORKSPACE]),
            sortOrder = LibrarySortOrder.fromRaw(prefs[Keys.SORT_ORDER]),
            combineWorkspaces = prefs[Keys.COMBINE_WORKSPACES] ?: false,
            animationsEnabled = prefs[Keys.ANIMATIONS_ENABLED] ?: true,
            lightweightMode = prefs[Keys.LIGHTWEIGHT_MODE] ?: false,
            showTimecodesButton = prefs[Keys.SHOW_TIMECODES_BUTTON] ?: true,
            selectedIconId = prefs[Keys.SELECTED_ICON_ID] ?: AppIconManager.DEFAULT_ICON_ID,
            metadataProvider = MetadataProvider.fromRaw(prefs[Keys.METADATA_PROVIDER]),
            torrServerUrl = prefs[Keys.TORRSERVER_URL] ?: "http://127.0.0.1:8090",
            jacRedUrl = prefs[Keys.JACRED_URL] ?: "https://jacred.xyz",
            ramCacheSizeMb = prefs[Keys.RAM_CACHE_MB] ?: 128,
            playerMode = PlayerMode.fromRaw(prefs[Keys.PLAYER_MODE]),
            adBlockEnabled = prefs[Keys.ADBLOCK_ENABLED] ?: true
        )
    }

    val profileFlow: Flow<YummyProfile> = context.animeDataStore.data.map { prefs ->
        YummyProfile(
            mode = YummyAuthMode.fromRaw(prefs[Keys.PROFILE_MODE]),
            userId = prefs[Keys.PROFILE_USER_ID],
            nickname = prefs[Keys.PROFILE_NICKNAME].orEmpty(),
            avatarUrl = prefs[Keys.PROFILE_AVATAR_URL],
            accessToken = prefs[Keys.PROFILE_TOKEN],
            lastSyncAtMillis = prefs[Keys.PROFILE_LAST_SYNC]
        )
    }

    suspend fun updateSettings(transform: (AppSettings) -> AppSettings) {
        context.animeDataStore.edit { prefs ->
            val current = AppSettings(
                themeMode = AppThemeMode.fromRaw(prefs[Keys.THEME_MODE]),
                activeWorkspace = AppWorkspace.fromRaw(prefs[Keys.ACTIVE_WORKSPACE]),
                sortOrder = LibrarySortOrder.fromRaw(prefs[Keys.SORT_ORDER]),
                combineWorkspaces = prefs[Keys.COMBINE_WORKSPACES] ?: false,
                animationsEnabled = prefs[Keys.ANIMATIONS_ENABLED] ?: true,
                lightweightMode = prefs[Keys.LIGHTWEIGHT_MODE] ?: false,
                showTimecodesButton = prefs[Keys.SHOW_TIMECODES_BUTTON] ?: true,
                selectedIconId = prefs[Keys.SELECTED_ICON_ID] ?: AppIconManager.DEFAULT_ICON_ID,
                metadataProvider = MetadataProvider.fromRaw(prefs[Keys.METADATA_PROVIDER]),
                torrServerUrl = prefs[Keys.TORRSERVER_URL] ?: "http://127.0.0.1:8090",
                jacRedUrl = prefs[Keys.JACRED_URL] ?: "https://jacred.xyz",
                ramCacheSizeMb = prefs[Keys.RAM_CACHE_MB] ?: 128,
                playerMode = PlayerMode.fromRaw(prefs[Keys.PLAYER_MODE]),
                adBlockEnabled = prefs[Keys.ADBLOCK_ENABLED] ?: true
            )
            val updated = transform(current)
            prefs[Keys.THEME_MODE] = updated.themeMode.rawValue
            prefs[Keys.ACTIVE_WORKSPACE] = updated.activeWorkspace.rawValue
            prefs[Keys.SORT_ORDER] = updated.sortOrder.rawValue
            prefs[Keys.COMBINE_WORKSPACES] = updated.combineWorkspaces
            prefs[Keys.ANIMATIONS_ENABLED] = updated.animationsEnabled
            prefs[Keys.LIGHTWEIGHT_MODE] = updated.lightweightMode
            prefs[Keys.SHOW_TIMECODES_BUTTON] = updated.showTimecodesButton
            prefs[Keys.SELECTED_ICON_ID] = updated.selectedIconId
            prefs[Keys.METADATA_PROVIDER] = updated.metadataProvider.rawValue
            prefs[Keys.TORRSERVER_URL] = updated.torrServerUrl
            prefs[Keys.JACRED_URL] = updated.jacRedUrl
            prefs[Keys.RAM_CACHE_MB] = updated.ramCacheSizeMb
            prefs[Keys.PLAYER_MODE] = updated.playerMode.rawValue
            prefs[Keys.ADBLOCK_ENABLED] = updated.adBlockEnabled
        }
    }

    suspend fun saveProfile(profile: YummyProfile) {
        context.animeDataStore.edit { prefs ->
            prefs[Keys.PROFILE_MODE] = profile.mode.rawValue
            if (profile.userId != null) prefs[Keys.PROFILE_USER_ID] = profile.userId else prefs.remove(Keys.PROFILE_USER_ID)
            prefs[Keys.PROFILE_NICKNAME] = profile.nickname
            if (profile.avatarUrl != null) prefs[Keys.PROFILE_AVATAR_URL] = profile.avatarUrl else prefs.remove(Keys.PROFILE_AVATAR_URL)
            if (profile.accessToken != null) prefs[Keys.PROFILE_TOKEN] = profile.accessToken else prefs.remove(Keys.PROFILE_TOKEN)
            if (profile.lastSyncAtMillis != null) prefs[Keys.PROFILE_LAST_SYNC] = profile.lastSyncAtMillis else prefs.remove(Keys.PROFILE_LAST_SYNC)
        }
    }

    suspend fun clearProfile() {
        saveProfile(YummyProfile())
    }
}
