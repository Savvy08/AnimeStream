package com.example.ui.screens

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.DeleteSweep
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Upload
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.core.AppIconManager
import com.example.core.AppLogger
import com.example.core.LogEntry
import com.example.core.LogLevel
import com.example.core.TorrServerService
import com.example.data.model.AppSettings
import com.example.data.model.AppThemeMode
import com.example.data.model.MetadataProvider
import com.example.data.model.PlayerMode
import com.example.data.model.SettingsTab
import com.example.ui.UpdateUiState
import com.example.ui.theme.LocalAnimeColors

@Composable
fun SettingsScreen(
    settings: AppSettings,
    activeTab: SettingsTab,
    torrServerVersion: String?,
    isCheckingServer: Boolean,
    embeddedServerRunning: Boolean,
    updateState: UpdateUiState,
    cacheSizeText: String,
    logs: List<LogEntry>,
    onSelectTab: (SettingsTab) -> Unit,
    onThemeChange: (AppThemeMode) -> Unit,
    onCombineWorkspacesChange: (Boolean) -> Unit,
    onAnimationsChange: (Boolean) -> Unit,
    onIconSelected: (String) -> Unit,
    onProviderChange: (MetadataProvider) -> Unit,
    onPlayerModeChange: (PlayerMode) -> Unit,
    onLightweightChange: (Boolean) -> Unit,
    onTimecodesChange: (Boolean) -> Unit,
    onAdBlockChange: (Boolean) -> Unit,
    blockedAdsCount: Int,
    onResetAdBlockCount: () -> Unit,
    onRamCacheChange: (Int) -> Unit,
    onTorrServerUrlSave: (String) -> Unit,
    onStartEmbeddedServer: () -> Unit,
    onStopEmbeddedServer: () -> Unit,
    onCheckUpdates: () -> Unit,
    onInstallUpdate: () -> Unit,
    onJacRedUrlSave: (String) -> Unit,
    onSyncTorrServerList: () -> Unit,
    onClearCache: () -> Unit,
    onRefreshCacheSize: () -> Unit,
    onExportMd: (Uri) -> Unit,
    onExportJson: (Uri) -> Unit,
    onImportJson: (Uri) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalAnimeColors.current
    val context = LocalContext.current

    val exportMdLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("text/markdown")
    ) { uri -> if (uri != null) onExportMd(uri) }

    val exportJsonLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("application/json")
    ) { uri -> if (uri != null) onExportJson(uri) }

    val importJsonLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument()
    ) { uri -> if (uri != null) onImportJson(uri) }

    LaunchedEffect(activeTab) {
        if (activeTab == SettingsTab.SYSTEM) onRefreshCacheSize()
    }

    LazyColumn(
        modifier = modifier
            .fillMaxSize()
            .background(colors.canvas),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        item {
            Text(
                text = "Настройки",
                style = MaterialTheme.typography.headlineSmall,
                color = colors.textPrimary
            )
        }

        // 4 Settings tabs matching macOS SettingsSheetView
        item {
            LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                items(SettingsTab.entries) { tab ->
                    val selected = tab == activeTab
                    Surface(
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .clickable { onSelectTab(tab) }
                            .border(
                                1.dp,
                                if (selected) MaterialTheme.colorScheme.primary else colors.border,
                                RoundedCornerShape(10.dp)
                            )
                            .testTag("settings_tab_${tab.name.lowercase()}"),
                        color = if (selected) MaterialTheme.colorScheme.primary.copy(alpha = 0.18f) else colors.surface
                    ) {
                        Text(
                            text = tab.title,
                            style = MaterialTheme.typography.labelLarge,
                            color = if (selected) MaterialTheme.colorScheme.primary else colors.textMuted,
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp)
                        )
                    }
                }
            }
        }

        when (activeTab) {
            SettingsTab.APPEARANCE -> {
                item {
                    SettingsCard(title = "Тема оформления") {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            AppThemeMode.entries.forEach { mode ->
                                val active = settings.themeMode == mode
                                Surface(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(10.dp))
                                        .clickable { onThemeChange(mode) }
                                        .border(
                                            1.dp,
                                            if (active) MaterialTheme.colorScheme.primary else colors.border,
                                            RoundedCornerShape(10.dp)
                                        )
                                        .testTag("theme_${mode.rawValue}"),
                                    color = if (active) MaterialTheme.colorScheme.primary.copy(alpha = 0.2f) else colors.surfaceElevated
                                ) {
                                    Text(
                                        text = mode.title,
                                        style = MaterialTheme.typography.labelLarge,
                                        color = if (active) MaterialTheme.colorScheme.primary else colors.textPrimary,
                                        modifier = Modifier.padding(vertical = 12.dp, horizontal = 8.dp),
                                        maxLines = 1
                                    )
                                }
                            }
                        }
                    }
                }

                item {
                    SettingsCard(title = "Поведение интерфейса") {
                        SettingSwitchRow(
                            title = "Показывать все вместе без пространств",
                            subtitle = "Объединяет YummyAnime и Торренты в один список и скрывает переключатель.",
                            checked = settings.combineWorkspaces,
                            onCheckedChange = onCombineWorkspacesChange
                        )
                        SettingSwitchRow(
                            title = "Отключить анимации",
                            subtitle = "Убирает плавные переходы вкладок и карточек для максимальной скорости.",
                            checked = !settings.animationsEnabled,
                            onCheckedChange = { onAnimationsChange(!it) }
                        )
                    }
                }

                item {
                    SettingsCard(title = "Иконка приложения (activity-alias)") {
                        Text(
                            text = "Все 12 иконок из macOS-версии + фирменная эмблема. Лаунчер обновит ярлык через несколько секунд.",
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textMuted
                        )
                        AppIconManager.categories.forEach { category ->
                            val options = AppIconManager.allOptions.filter { it.category == category }
                            if (options.isNotEmpty()) {
                                Text(
                                    text = category,
                                    style = MaterialTheme.typography.labelLarge,
                                    color = colors.textMuted,
                                    modifier = Modifier.padding(top = 6.dp)
                                )
                                LazyRow(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                    items(options, key = { it.id }) { opt ->
                                        val isActive = settings.selectedIconId == opt.id
                                        Column(
                                            horizontalAlignment = Alignment.CenterHorizontally,
                                            modifier = Modifier
                                                .width(74.dp)
                                                .clip(RoundedCornerShape(12.dp))
                                                .clickable { onIconSelected(opt.id) }
                                                .background(if (isActive) MaterialTheme.colorScheme.primary.copy(alpha = 0.14f) else Color.Transparent)
                                                .border(
                                                    if (isActive) 2.dp else 1.dp,
                                                    if (isActive) MaterialTheme.colorScheme.primary else colors.border,
                                                    RoundedCornerShape(12.dp)
                                                )
                                                .padding(6.dp)
                                                .testTag("icon_option_${opt.id}")
                                        ) {
                                            Image(
                                                painter = painterResource(opt.previewRes),
                                                contentDescription = opt.title,
                                                contentScale = ContentScale.Crop,
                                                modifier = Modifier
                                                    .size(52.dp)
                                                    .clip(RoundedCornerShape(12.dp))
                                            )
                                            Spacer(Modifier.height(4.dp))
                                            Text(
                                                text = opt.title,
                                                style = MaterialTheme.typography.labelSmall,
                                                color = if (isActive) MaterialTheme.colorScheme.primary else colors.textPrimary,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            SettingsTab.SYSTEM -> {
                item {
                    var serverInput by remember(settings.torrServerUrl) { mutableStateOf(settings.torrServerUrl) }
                    val hasEmbedded = remember(context) { TorrServerService.hasEmbeddedBinary(context) }
                    SettingsCard(title = "Подключение TorrServer") {
                        Text(
                            text = when {
                                torrServerVersion != null -> "Подключено: $torrServerVersion"
                                hasEmbedded && embeddedServerRunning -> "Встроенный сервер запускается..."
                                hasEmbedded -> "Встроенный TorrServer остановлен."
                                else -> "Не подключено. Запустите TorrServe на телефоне (127.0.0.1:8090) или укажите адрес в домашней сети."
                            },
                            style = MaterialTheme.typography.bodySmall,
                            color = if (torrServerVersion != null) colors.completedCheck else colors.textMuted
                        )
                        if (hasEmbedded) {
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Button(
                                    onClick = onStartEmbeddedServer,
                                    enabled = !embeddedServerRunning,
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Text("Запустить встроенный")
                                }
                                OutlinedButton(
                                    onClick = onStopEmbeddedServer,
                                    enabled = embeddedServerRunning,
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Text("Остановить")
                                }
                            }
                        }
                        OutlinedTextField(
                            value = serverInput,
                            onValueChange = { serverInput = it },
                            label = { Text("Адрес TorrServer") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth().testTag("torrserver_url_input")
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Button(
                                onClick = { onTorrServerUrlSave(serverInput) },
                                enabled = !isCheckingServer,
                                modifier = Modifier.weight(1f).testTag("torrserver_check_button")
                            ) {
                                if (isCheckingServer) {
                                    CircularProgressIndicator(modifier = Modifier.size(16.dp), color = Color.White, strokeWidth = 2.dp)
                                } else {
                                    Icon(Icons.Default.CheckCircle, contentDescription = null, modifier = Modifier.size(16.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("Сохранить и проверить")
                                }
                            }
                            OutlinedButton(onClick = onSyncTorrServerList) {
                                Icon(Icons.Default.Refresh, contentDescription = "Загрузить список с сервера", modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                }

                item {
                    SettingsCard(title = "Обновление приложения") {
                        Text(
                            text = "Текущая версия: v${updateState.currentVersion}",
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textMuted
                        )
                        updateState.message?.let { msg ->
                            Text(
                                text = msg,
                                style = MaterialTheme.typography.bodySmall,
                                color = if (updateState.available != null) colors.completedCheck else colors.textPrimary
                            )
                        }
                        if (updateState.isDownloading) {
                            LinearProgressIndicator(
                                progress = { updateState.progress },
                                modifier = Modifier.fillMaxWidth()
                            )
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedButton(
                                onClick = onCheckUpdates,
                                enabled = !updateState.isChecking && !updateState.isDownloading,
                                modifier = Modifier.weight(1f)
                            ) {
                                if (updateState.isChecking) {
                                    CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp)
                                } else {
                                    Text("Проверить обновления")
                                }
                            }
                            updateState.available?.let { info ->
                                Button(
                                    onClick = onInstallUpdate,
                                    enabled = !updateState.isDownloading,
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Text("Обновить до ${info.version}")
                                }
                            }
                        }
                    }
                }

                item {
                    SettingsCard(title = "Источник метаданных") {
                        MetadataProvider.entries.forEach { p ->
                            val selected = settings.metadataProvider == p
                            Surface(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(10.dp))
                                    .clickable { onProviderChange(p) }
                                    .border(
                                        1.dp,
                                        if (selected) colors.yummyAccent else colors.border,
                                        RoundedCornerShape(10.dp)
                                    ),
                                color = if (selected) colors.yummyAccent.copy(alpha = 0.14f) else colors.surfaceElevated
                            ) {
                                Column(modifier = Modifier.padding(12.dp)) {
                                    Text(
                                        text = p.title,
                                        style = MaterialTheme.typography.titleSmall,
                                        color = if (selected) colors.yummyAccent else colors.textPrimary
                                    )
                                    Text(p.subtitle, style = MaterialTheme.typography.bodySmall, color = colors.textMuted)
                                }
                            }
                        }
                    }
                }

                item {
                    SettingsCard(title = "Плеер и производительность") {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            PlayerMode.entries.forEach { pm ->
                                val active = settings.playerMode == pm
                                Surface(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(10.dp))
                                        .clickable { onPlayerModeChange(pm) }
                                        .border(
                                            1.dp,
                                            if (active) MaterialTheme.colorScheme.primary else colors.border,
                                            RoundedCornerShape(10.dp)
                                        ),
                                    color = if (active) MaterialTheme.colorScheme.primary.copy(alpha = 0.18f) else colors.surfaceElevated
                                ) {
                                    Text(
                                        text = pm.title,
                                        style = MaterialTheme.typography.labelLarge,
                                        color = if (active) MaterialTheme.colorScheme.primary else colors.textPrimary,
                                        modifier = Modifier.padding(12.dp),
                                        maxLines = 1
                                    )
                                }
                            }
                        }
                        SettingSwitchRow(
                            title = "Лёгкий режим",
                            subtitle = "Меньший буфер Media3 и лимит соединений TorrServer (меньше нагрев и расход RAM).",
                            checked = settings.lightweightMode,
                            onCheckedChange = onLightweightChange
                        )
                        SettingSwitchRow(
                            title = "Показывать кнопку «Таймкоды»",
                            subtitle = "Быстрый переход по сериям внутри длинных склеек (2–3 часа).",
                            checked = settings.showTimecodesButton,
                            onCheckedChange = onTimecodesChange
                        )
                        SettingSwitchRow(
                            title = "Блокировщик рекламы (uBlock-фильтры)",
                            subtitle = if (settings.adBlockEnabled) {
                                "Включён: блокирует рекламные сети, прероллы, баннеры и попапы в онлайн-плеере. Заблокировано: $blockedAdsCount"
                            } else {
                                "Выключен: запросы и всплывающие окна плеера пропускаются без фильтрации."
                            },
                            checked = settings.adBlockEnabled,
                            onCheckedChange = onAdBlockChange
                        )
                        if (blockedAdsCount > 0) {
                            OutlinedButton(
                                onClick = onResetAdBlockCount,
                                modifier = Modifier.testTag("reset_adblock_counter_button")
                            ) {
                                Text("Сбросить счётчик рекламы ($blockedAdsCount)")
                            }
                        }
                        Text("RAM-кэш TorrServer", style = MaterialTheme.typography.labelLarge, color = colors.textMuted)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            listOf(64, 128, 256, 512).forEach { mb ->
                                val active = settings.ramCacheSizeMb == mb
                                Surface(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(10.dp))
                                        .clickable { onRamCacheChange(mb) }
                                        .border(
                                            1.dp,
                                            if (active) MaterialTheme.colorScheme.primary else colors.border,
                                            RoundedCornerShape(10.dp)
                                        ),
                                    color = if (active) MaterialTheme.colorScheme.primary.copy(alpha = 0.2f) else colors.surfaceElevated
                                ) {
                                    Text(
                                        text = "$mb МБ",
                                        style = MaterialTheme.typography.labelLarge,
                                        color = if (active) MaterialTheme.colorScheme.primary else colors.textPrimary,
                                        modifier = Modifier.padding(12.dp)
                                    )
                                }
                            }
                        }
                    }
                }

                item {
                    var jacredInput by remember(settings.jacRedUrl) { mutableStateOf(settings.jacRedUrl) }
                    SettingsCard(title = "JacRed и кэш") {
                        OutlinedTextField(
                            value = jacredInput,
                            onValueChange = { jacredInput = it },
                            label = { Text("Адрес JacRed") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                        OutlinedButton(onClick = { onJacRedUrlSave(jacredInput) }, modifier = Modifier.fillMaxWidth()) {
                            Text("Сохранить адрес JacRed")
                        }
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text("Занято кэшем: $cacheSizeText", style = MaterialTheme.typography.titleSmall, color = colors.textPrimary)
                                Text("Временные обложки. История и библиотека сохраняются.", style = MaterialTheme.typography.bodySmall, color = colors.textMuted)
                            }
                            OutlinedButton(
                                onClick = onClearCache,
                                modifier = Modifier.testTag("clear_cache_button")
                            ) {
                                Text("Очистить")
                            }
                        }
                    }
                }
            }

            SettingsTab.DATA -> {
                item {
                    SettingsCard(title = "Резервные копии и экспорт") {
                        Text(
                            text = "Формат JSON полностью совместим с резервными копиями macOS-версии AnimeStream.",
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textMuted
                        )
                        Button(
                            onClick = { exportJsonLauncher.launch("animestream-backup.json") },
                            modifier = Modifier.fillMaxWidth().testTag("export_json_button"),
                            colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary)
                        ) {
                            Icon(Icons.Default.Download, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text("Сохранить резервную копию (.json)")
                        }
                        OutlinedButton(
                            onClick = { importJsonLauncher.launch(arrayOf("application/json", "*/*")) },
                            modifier = Modifier.fillMaxWidth().testTag("import_json_button")
                        ) {
                            Icon(Icons.Default.Upload, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text("Восстановить из копии (.json)")
                        }
                        OutlinedButton(
                            onClick = { exportMdLauncher.launch("animestream-history.md") },
                            modifier = Modifier.fillMaxWidth().testTag("export_md_button")
                        ) {
                            Icon(Icons.Default.Description, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text("Экспорт истории в Markdown (.md)")
                        }
                    }
                }
            }

            SettingsTab.LOGS -> {
                item {
                    SettingsCard(title = "Журнал событий (${logs.size})") {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedButton(
                                onClick = {
                                    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                                    cm.setPrimaryClip(ClipData.newPlainText("AnimeStream Logs", AppLogger.exportText()))
                                },
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(Icons.Default.ContentCopy, contentDescription = null, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(6.dp))
                                Text("Копировать")
                            }
                            IconButton(onClick = { AppLogger.clear() }) {
                                Icon(Icons.Default.DeleteSweep, contentDescription = "Очистить логи", tint = colors.textPrimary)
                            }
                        }
                        if (logs.isEmpty()) {
                            Text("Логи пока пусты.", style = MaterialTheme.typography.bodySmall, color = colors.textMuted)
                        } else {
                            logs.take(120).forEach { entry ->
                                val tint = when (entry.level) {
                                    LogLevel.ERROR -> MaterialTheme.colorScheme.error
                                    LogLevel.WARN -> colors.statusColor(com.example.data.model.WatchStatus.PLANNED)
                                    LogLevel.INFO -> colors.textMuted
                                }
                                Text(
                                    text = "${entry.formattedTime()} [${entry.level.label}] ${entry.message}",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = tint
                                )
                            }
                        }
                    }
                }
            }
        }

        item { Spacer(Modifier.height(16.dp)) }
    }
}

@Composable
private fun SettingsCard(
    title: String,
    content: @Composable () -> Unit
) {
    val colors = LocalAnimeColors.current
    Surface(
        shape = RoundedCornerShape(16.dp),
        color = colors.surface,
        modifier = Modifier
            .fillMaxWidth()
            .border(1.dp, colors.border, RoundedCornerShape(16.dp))
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(
                text = title,
                style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold),
                color = colors.textPrimary
            )
            content()
        }
    }
}

@Composable
private fun SettingSwitchRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    val colors = LocalAnimeColors.current
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.titleSmall, color = colors.textPrimary)
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = colors.textMuted)
        }
        Switch(checked = checked, onCheckedChange = onCheckedChange)
    }
}
