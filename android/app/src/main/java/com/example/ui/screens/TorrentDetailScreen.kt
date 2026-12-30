package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Memory
import androidx.compose.material.icons.filled.OpenInNew
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.model.PlayerMode
import com.example.data.model.TorrentFileStat
import com.example.data.model.TorrentRecord
import com.example.data.model.WatchStatus
import com.example.data.model.formatBytes
import com.example.data.model.formatDuration
import com.example.ui.components.PosterImage
import com.example.ui.player.launchExternalVideoPlayer
import com.example.ui.player.launchMagnetIntent
import com.example.ui.theme.LocalAnimeColors

@Composable
fun TorrentDetailScreen(
    record: TorrentRecord,
    playerMode: PlayerMode,
    showTimecodesButton: Boolean,
    streamUrlFor: (TorrentFileStat) -> String,
    onPlayBuiltIn: (TorrentFileStat, Int) -> Unit,
    onPreload: (TorrentFileStat) -> Unit,
    onRefresh: () -> Unit,
    onDropCache: () -> Unit,
    onDelete: () -> Unit,
    onStatusChange: (WatchStatus) -> Unit,
    onToggleEpisodeWatched: (Int) -> Unit,
    onBack: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalAnimeColors.current
    val context = LocalContext.current
    var expandedPackFileId by remember { mutableStateOf<Int?>(null) }

    BackHandler { onBack() }

    LazyColumn(
        modifier = modifier
            .fillMaxSize()
            .background(colors.canvas),
        contentPadding = PaddingValues(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        // Top navigation bar
        item {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                IconButton(onClick = onBack, modifier = Modifier.testTag("torrent_detail_back")) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Назад", tint = colors.textPrimary)
                }
                Text(
                    text = "Раздача",
                    style = MaterialTheme.typography.titleLarge,
                    color = colors.textPrimary,
                    modifier = Modifier.weight(1f)
                )
                IconButton(onClick = onRefresh, modifier = Modifier.testTag("torrent_refresh_button")) {
                    Icon(Icons.Default.Refresh, contentDescription = "Обновить статистику", tint = colors.textPrimary)
                }
                IconButton(onClick = onDropCache, modifier = Modifier.testTag("torrent_drop_cache_button")) {
                    Icon(Icons.Default.Memory, contentDescription = "Сбросить RAM-кэш", tint = colors.textPrimary)
                }
                IconButton(onClick = onDelete, modifier = Modifier.testTag("torrent_delete_button")) {
                    Icon(Icons.Default.Delete, contentDescription = "Удалить", tint = MaterialTheme.colorScheme.error)
                }
            }
        }

        // Header card
        item {
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = colors.surface,
                modifier = Modifier
                    .fillMaxWidth()
                    .border(1.dp, colors.border, RoundedCornerShape(16.dp))
            ) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        PosterImage(
                            url = record.posterUrl,
                            contentDescription = record.title,
                            modifier = Modifier
                                .size(width = 76.dp, height = 106.dp)
                                .clip(RoundedCornerShape(10.dp))
                        )
                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(
                                text = record.title,
                                style = MaterialTheme.typography.titleMedium,
                                color = colors.textPrimary,
                                maxLines = 3,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                text = buildString {
                                    append(record.source)
                                    if (record.statSeeders > 0 || record.statPeers > 0) {
                                        append(" · ▲${record.statSeeders} ▼${record.statPeers}")
                                    }
                                    if (record.statBytesLoaded > 0) {
                                        append(" · ${formatBytes(record.statBytesLoaded)}")
                                    }
                                },
                                style = MaterialTheme.typography.labelSmall,
                                color = colors.textMuted
                            )
                            if (record.resumeSeconds > 0) {
                                Text(
                                    text = "Точка остановки: ${formatDuration(record.resumeSeconds)}",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.primary
                                )
                            }
                        }
                    }

                    // Status chips
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        items(WatchStatus.entries) { st ->
                            val selected = record.status == st
                            val stColor = colors.statusColor(st)
                            Surface(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .clickable { onStatusChange(st) }
                                    .border(1.dp, if (selected) stColor else colors.border, RoundedCornerShape(8.dp)),
                                color = if (selected) stColor.copy(alpha = 0.2f) else colors.surfaceElevated
                            ) {
                                Text(
                                    text = st.title,
                                    style = MaterialTheme.typography.labelMedium,
                                    color = if (selected) stColor else colors.textMuted,
                                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp)
                                )
                            }
                        }
                    }

                    if (record.magnet.isNotBlank()) {
                        OutlinedButton(
                            onClick = { launchMagnetIntent(context, record.magnet) },
                            modifier = Modifier.fillMaxWidth(),
                            shape = RoundedCornerShape(10.dp)
                        ) {
                            Icon(Icons.Default.OpenInNew, contentDescription = null, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(6.dp))
                            Text("Открыть magnet во внешнем приложении")
                        }
                    }
                }
            }
        }

        item {
            Text(
                text = "Видеофайлы (${record.videoFiles.size})",
                style = MaterialTheme.typography.titleMedium,
                color = colors.textPrimary
            )
        }

        if (record.videoFiles.isEmpty()) {
            item {
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = colors.surface,
                    modifier = Modifier.fillMaxWidth().border(1.dp, colors.border, RoundedCornerShape(12.dp))
                ) {
                    Column(
                        modifier = Modifier.padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = "Список файлов ещё загружается с TorrServer…",
                            style = MaterialTheme.typography.bodyMedium,
                            color = colors.textMuted
                        )
                        OutlinedButton(onClick = onRefresh) {
                            Text("Запросить метаданные")
                        }
                    }
                }
            }
        } else {
            items(record.videoFiles, key = { it.id }) { file ->
                val range = file.episodeRange
                val isWatched = range != null && (range.first..range.second).all { it in record.watchedEpisodes }
                val startSec = if (record.lastWatchedFileId == file.id) record.resumeSeconds else 0
                val isExpanded = expandedPackFileId == file.id

                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = colors.surface,
                    modifier = Modifier
                        .fillMaxWidth()
                        .border(
                            1.dp,
                            if (isWatched) colors.completedCheck.copy(alpha = 0.45f) else colors.border,
                            RoundedCornerShape(12.dp)
                        )
                ) {
                    Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Surface(
                                shape = RoundedCornerShape(8.dp),
                                color = if (isWatched) colors.completedCheck.copy(alpha = 0.2f) else MaterialTheme.colorScheme.primary.copy(alpha = 0.16f)
                            ) {
                                Text(
                                    text = file.shortBadge,
                                    style = MaterialTheme.typography.labelSmall,
                                    color = if (isWatched) colors.completedCheck else MaterialTheme.colorScheme.primary,
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp)
                                )
                            }
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = file.episodeLabel ?: file.fileName,
                                    style = MaterialTheme.typography.titleSmall,
                                    color = colors.textPrimary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    text = "${file.formattedSize}${if (startSec > 0) " · стоп ${formatDuration(startSec)}" else ""}",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = colors.textMuted,
                                    maxLines = 1
                                )
                            }
                            if (range != null) {
                                IconButton(
                                    onClick = { onToggleEpisodeWatched(range.first) },
                                    modifier = Modifier.testTag("torrent_toggle_ep_${file.id}")
                                ) {
                                    Icon(
                                        Icons.Default.CheckCircle,
                                        contentDescription = "Отметить серию",
                                        tint = if (isWatched) colors.completedCheck else colors.textMuted.copy(alpha = 0.5f)
                                    )
                                }
                            }
                        }

                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Button(
                                onClick = {
                                    if (playerMode == PlayerMode.BUILTIN) {
                                        onPlayBuiltIn(file, startSec)
                                    } else {
                                        launchExternalVideoPlayer(context, streamUrlFor(file), record.title, startSec)
                                    }
                                },
                                modifier = Modifier.weight(1f),
                                shape = RoundedCornerShape(8.dp),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                                colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary)
                            ) {
                                Icon(Icons.Default.PlayArrow, contentDescription = null, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(4.dp))
                                Text(if (startSec > 0) "Продолжить" else "Смотреть", maxLines = 1)
                            }
                            IconButton(
                                onClick = { onPreload(file) },
                                modifier = Modifier.testTag("torrent_preload_${file.id}")
                            ) {
                                Icon(Icons.Default.Bolt, contentDescription = "Предзагрузить буфер", tint = colors.textPrimary)
                            }
                            if (showTimecodesButton && file.isMergedPack) {
                                IconButton(onClick = {
                                    expandedPackFileId = if (isExpanded) null else file.id
                                }) {
                                    Icon(Icons.Default.Schedule, contentDescription = "Разбивка по сериям", tint = colors.yummyAccent)
                                }
                            }
                            IconButton(
                                onClick = {
                                    launchExternalVideoPlayer(context, streamUrlFor(file), record.title, startSec)
                                }
                            ) {
                                Icon(Icons.Default.OpenInNew, contentDescription = "Внешний плеер", tint = colors.textMuted)
                            }
                        }

                        // Merged pack episode breakdown (2-3h files split by episode count)
                        if (isExpanded && range != null && range.second > range.first) {
                            val totalEp = (range.second - range.first + 1)
                            val approxDurSec = (file.durationSeconds ?: (totalEp * 23 * 60.0)).toInt()
                            val perEpSec = (approxDurSec / totalEp).coerceAtLeast(1)
                            Text(
                                text = "Быстрый переход по склейке (~${perEpSec / 60} мин/серия):",
                                style = MaterialTheme.typography.bodySmall,
                                color = colors.textMuted
                            )
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                items((range.first..range.second).toList()) { epNum ->
                                    val idx = epNum - range.first
                                    val jumpSec = idx * perEpSec
                                    val done = epNum in record.watchedEpisodes
                                    Surface(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(8.dp))
                                            .clickable { onPlayBuiltIn(file, jumpSec) }
                                            .border(
                                                1.dp,
                                                if (done) colors.completedCheck else colors.border,
                                                RoundedCornerShape(8.dp)
                                            ),
                                        color = if (done) colors.completedCheck.copy(alpha = 0.16f) else colors.surfaceElevated
                                    ) {
                                        Text(
                                            text = "$epNum · ${formatDuration(jumpSec)}",
                                            style = MaterialTheme.typography.labelSmall,
                                            color = if (done) colors.completedCheck else colors.textPrimary,
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp)
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        item { Spacer(Modifier.height(16.dp)) }
    }
}
