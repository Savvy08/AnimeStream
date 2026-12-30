package com.example.core

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import androidx.annotation.DrawableRes
import com.example.R

data class AppIconOption(
    val id: String,
    val title: String,
    val category: String,
    val aliasClassName: String,
    @DrawableRes val previewRes: Int
)

object AppIconManager {
    const val DEFAULT_ICON_ID = "light_ice_flat"

    val categories = listOf("Обычные", "Подборка", "Аниме", "Аниме-девушки")

    val allOptions = listOf(
        AppIconOption("light_ice_flat", "Лёд и сапфир", "Обычные", "com.example.IconLightIceFlat", R.drawable.app_icon_light_ice_flat),
        AppIconOption("default", "Эмблема", "Обычные", "com.example.IconDefault", R.drawable.ic_launcher_art_1798623433878),
        AppIconOption("gen_minimal_1", "Обсидиан", "Обычные", "com.example.IconGenMinimal1", R.drawable.app_icon_gen_minimal_1),
        AppIconOption("gen_minimal_2", "Кармин", "Обычные", "com.example.IconGenMinimal2", R.drawable.app_icon_gen_minimal_2),
        AppIconOption("user_5", "Катана A", "Подборка", "com.example.IconUser5", R.drawable.app_icon_user_5),
        AppIconOption("user_4", "Кицунэ", "Подборка", "com.example.IconUser4", R.drawable.app_icon_user_4),
        AppIconOption("user_2", "Сакура и луна", "Подборка", "com.example.IconUser2", R.drawable.app_icon_user_2),
        AppIconOption("user_1", "Аниме 1", "Подборка", "com.example.IconUser1", R.drawable.app_icon_user_1),
        AppIconOption("user_3", "Аниме 2", "Подборка", "com.example.IconUser3", R.drawable.app_icon_user_3),
        AppIconOption("gen_anime_1", "Тории и луна", "Аниме", "com.example.IconGenAnime1", R.drawable.app_icon_gen_anime_1),
        AppIconOption("gen_anime_2", "Киберпанк", "Аниме", "com.example.IconGenAnime2", R.drawable.app_icon_gen_anime_2),
        AppIconOption("gen_girl_1", "Серебро", "Аниме-девушки", "com.example.IconGenGirl1", R.drawable.app_icon_gen_girl_1),
        AppIconOption("gen_girl_2", "Сапфир", "Аниме-девушки", "com.example.IconGenGirl2", R.drawable.app_icon_gen_girl_2)
    )

    fun apply(context: Context, iconId: String): Boolean {
        val target = allOptions.firstOrNull { it.id == iconId } ?: return false
        val pm = context.packageManager
        val pkg = context.packageName
        return try {
            allOptions.forEach { option ->
                val state = if (option.id == target.id) {
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                } else {
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                }
                pm.setComponentEnabledSetting(
                    ComponentName(pkg, option.aliasClassName),
                    state,
                    PackageManager.DONT_KILL_APP
                )
            }
            AppLogger.info("Иконка приложения изменена: ${target.title} (${target.id})")
            true
        } catch (e: Exception) {
            AppLogger.error("Ошибка смены иконки: ${e.message}")
            false
        }
    }
}
