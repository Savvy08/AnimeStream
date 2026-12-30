package com.example.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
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
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Sort
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.MovieFilter
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import com.example.data.model.AppSettings
import com.example.data.model.AppWorkspace
import com.example.data.model.LibrarySortOrder
import com.example.data.model.LibraryTab
import com.example.data.model.TorrentRecord
import com.example.data.model.WatchStatus
import com.example.data.model.YummyLibraryEntry
import com.example.data.model.YummyProfile
import com.example.data.model.formatDuration
import com.example.ui.components.ContinueWatchingCard
import com.example.ui.components.PosterTileCard
import com.example.ui.components.WorkspaceSegmentedToggle
import com.example.ui.theme.LocalAnimeColors

private sealed interface ShowcaseItem {
    val key: String
    val title: String
    val subtitle: String
    val posterUrl: String?
    val status: WatchStatus
    val rightBadge: String?
    val updatedAt: Long
    val rating: Double
    val progress: Float

    data class Yummy(val entry: YummyLibraryEntry) : ShowcaseItem {
        override val key = "y_${entry.id}"
        override val title = entry.title
        override val subtitle = listOfNotNull(entry.year, entry.score?.let { "★ %.1f".format(it) }).joinToString(" · ")
        override val posterUrl = entry.posterUrl
        override val status = entry.status
        override val rightBadge = if (entry.totalEpisodes != null && entry.totalEpisodes > 0) {
            "${entry.watchedEpisodes}/${entry.totalEpisodes}"
        } else if (entry.watchedEpisodes > 0) "${entry.watchedEpisodes} сер." else null
        override val updatedAt = entry.updatedAtMillis
        override val rating = entry.score ?: 0.0
        override val progress = if (entry.totalEpisodes != null && entry.totalEpisodes > 0) {
            entry.watchedEpisodes.toFloat() / entry.totalEpisodes
        } else if (entry.watchedEpisodes > 0) 0.5f else 0f
    }

    data class Torrent(val record: TorrentRecord) : ShowcaseItem {
        override val key = "t_${record.hash}"
        override val title = record.title
        override val subtitle = if (record.resumeSeconds > 0) "стоп ${formatDuration(record.resumeSeconds)}" else record.source
        override val posterUrl = record.posterUrl
        override val status = record.status
        val total = record.totalEpisodesEstimate
        override val rightBadge = if (total > 0) "${record.watchedEpisodes.size}/$total" else "${record.videoFiles.size} ф."
        override val updatedAt = record.updatedAtMillis
        override val rating = 0.0
        override val progress = if (total > 0) record.watchedEpisodes.size.toFloat() / total else 0f
    }
}

@Composable
fun HomeScreen(
    settings: AppSettings,
    profile: YummyProfile,
    activeTab: LibraryTab,
    yummyEntries: List<YummyLibraryEntry>,
    torrents: List<TorrentRecord>,
    torrServerVersion: String?,
    onSelectWorkspace: (AppWorkspace) -> Unit,
    onSelectTab: (LibraryTab) -> Unit,
    onSelectSort: (LibrarySortOrder) -> Unit,
    onOpenSearch: () -> Unit,
    onOpenProfile: () -> Unit,
    onOpenYummyEntry: (YummyLibraryEntry) -> Unit,
    onOpenTorrent: (TorrentRecord) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalAnimeColors.current
    var sortMenuExpanded by remember { mutableStateOf(false) }

    val allItems = remember(settings.combineWorkspaces, settings.activeWorkspace, yummyEntries, torrents) {
        val list = mutableListOf<ShowcaseItem>()
        if (settings.combineWorkspaces || settings.activeWorkspace == AppWorkspace.YUMMY_ANIME) {
            list += yummyEntries.map { ShowcaseItem.Yummy(it) }
        }
        if (settings.combineWorkspaces || settings.activeWorkspace == AppWorkspace.TORRENTS) {
            list += torrents.map { ShowcaseItem.Torrent(it) }
        }
        list
    }

    val continueItems = remember(allItems) {
        allItems.filter { it.status == WatchStatus.WATCHING }.sortedByDescending { it.updatedAt }.take(8)
    }

    val filteredSorted = remember(allItems, activeTab, settings.sortOrder) {
        val filtered = if (activeTab.status == null) allItems else allItems.filter { it.status == activeTab.status }
        when (settings.sortOrder) {
            LibrarySortOrder.UPDATED_AT -> filtered.sortedByDescending { it.updatedAt }
            LibrarySortOrder.TITLE -> filtered.sortedBy { it.title.lowercase() }
            LibrarySortOrder.RATING -> filtered.sortedByDescending { it.rating }
            LibrarySortOrder.PROGRESS -> filtered.sortedByDescending { it.progress }
        }
    }

    BoxWithConstraints(modifier = modifier.fillMaxSize().background(colors.canvas)) {
        val columns = when {
            maxWidth >= 900.dp -> 5
            maxWidth >= 680.dp -> 4
            maxWidth >= 460.dp -> 3
            else -> 2
        }

        LazyVerticalGrid(
            columns = GridCells.Fixed(columns),
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            // Header
            item(span = { GridItemSpan(maxLineSpan) }) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column {
                            Text(
                                text = "AnimeStream",
                                style = MaterialTheme.typography.headlineSmall,
                                color = colors.textPrimary
                            )
                            val statusText = when {
                                settings.combineWorkspaces -> "Общая библиотека · ${allItems.size}"
                                settings.activeWorkspace == AppWorkspace.TORRENTS ->
                                    if (torrServerVersion != null) "TorrServer: $torrServerVersion" else "TorrServer не подключён"
                                else -> if (profile.isConnected) "YummyAnime · ${profile.nickname}" else "Каталог YummyAnime"
                            }
                            Text(
                                text = statusText,
                                style = MaterialTheme.typography.bodySmall,
                                color = if (settings.activeWorkspace == AppWorkspace.TORRENTS && torrServerVersion != null) {
                                    colors.completedCheck
                                } else colors.textMuted
                            )
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box {
                                IconButton(
                                    onClick = { sortMenuExpanded = true },
                                    modifier = Modifier.testTag("home_sort_button")
                                ) {
                                    Icon(
                                        imageVector = Icons.AutoMirrored.Filled.Sort,
                                        contentDescription = "Сортировка",
                                        tint = colors.textPrimary
                                    )
                                }
                                DropdownMenu(
                                    expanded = sortMenuExpanded,
                                    onDismissRequest = { sortMenuExpanded = false }
                                ) {
                                    LibrarySortOrder.entries.forEach { order ->
                                        DropdownMenuItem(
                                            text = {
                                                Text(
                                                    text = order.title,
                                                    fontWeight = if (order == settings.sortOrder) FontWeight.Bold else FontWeight.Normal
                                                )
                                            },
                                            onClick = {
                                                sortMenuExpanded = false
                                                onSelectSort(order)
                                            }
                                        )
                                    }
                                }
                            }
                            IconButton(
                                onClick = onOpenProfile,
                                modifier = Modifier.testTag("home_profile_button")
                            ) {
                                if (!profile.avatarUrl.isNullOrBlank()) {
                                    AsyncImage(
                                        model = profile.avatarUrl,
                                        contentDescription = "Профиль YummyAnime",
                                        contentScale = ContentScale.Crop,
                                        modifier = Modifier.size(28.dp).clip(CircleShape)
                                    )
                                } else {
                                    Icon(
                                        imageVector = Icons.Default.AccountCircle,
                                        contentDescription = "Профиль YummyAnime",
                                        tint = if (profile.isConnected) colors.yummyAccent else colors.textPrimary
                                    )
                                }
                            }
                        }
                    }

                    if (!settings.combineWorkspaces) {
                        WorkspaceSegmentedToggle(
                            active = settings.activeWorkspace,
                            onSelect = onSelectWorkspace,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }

                    // Status filter chips
                    LazyRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        contentPadding = PaddingValues(end = 8.dp)
                    ) {
                        items(LibraryTab.entries) { tab ->
                            val selected = tab == activeTab
                            val count = if (tab.status == null) allItems.size else allItems.count { it.status == tab.status }
                            val accent = tab.status?.let { colors.statusColor(it) } ?: MaterialTheme.colorScheme.primary
                            Surface(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(10.dp))
                                    .clickable { onSelectTab(tab) }
                                    .border(
                                        1.dp,
                                        if (selected) accent else colors.border,
                                        RoundedCornerShape(10.dp)
                                    )
                                    .testTag("tab_${tab.name.lowercase()}"),
                                color = if (selected) accent.copy(alpha = 0.18f) else colors.surface
                            ) {
                                Text(
                                    text = "${tab.title} · $count",
                                    style = MaterialTheme.typography.labelLarge,
                                    color = if (selected) accent else colors.textMuted,
                                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 12.dp)
                                )
                            }
                        }
                    }
                }
            }

            // Continue watching strip
            if (continueItems.isNotEmpty()) {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            text = "Продолжить просмотр",
                            style = MaterialTheme.typography.titleMedium,
                            color = colors.textPrimary
                        )
                        LazyRow(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            items(continueItems, key = { it.key }) { item ->
                                val accent = if (item is ShowcaseItem.Yummy) colors.yummyAccent else MaterialTheme.colorScheme.primary
                                ContinueWatchingCard(
                                    title = item.title,
                                    subtitle = item.rightBadge ?: item.subtitle,
                                    posterUrl = item.posterUrl,
                                    progress = item.progress,
                                    accent = accent,
                                    onClick = {
                                        when (item) {
                                            is ShowcaseItem.Yummy -> onOpenYummyEntry(item.entry)
                                            is ShowcaseItem.Torrent -> onOpenTorrent(item.record)
                                        }
                                    }
                                )
                            }
                        }
                    }
                }
            }

            // Empty state or grid items
            if (filteredSorted.isEmpty()) {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Surface(
                        shape = RoundedCornerShape(18.dp),
                        color = colors.surface,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 24.dp)
                            .border(1.dp, colors.border, RoundedCornerShape(18.dp))
                    ) {
                        Column(
                            modifier = Modifier.padding(28.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(56.dp)
                                    .clip(CircleShape)
                                    .background(colors.yummyAccent.copy(alpha = 0.14f)),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(
                                    imageVector = Icons.Default.MovieFilter,
                                    contentDescription = null,
                                    tint = colors.yummyAccent,
                                    modifier = Modifier.size(28.dp)
                                )
                            }
                            Text(
                                text = "Пока нет добавленных тайтлов",
                                style = MaterialTheme.typography.titleMedium,
                                color = colors.textPrimary
                            )
                            Text(
                                text = "Откройте поиск, чтобы добавить раздачу через TorrServer или включить онлайн-просмотр с YummyAnime.",
                                style = MaterialTheme.typography.bodySmall,
                                color = colors.textMuted
                            )
                            Spacer(Modifier.height(4.dp))
                            Button(
                                onClick = onOpenSearch,
                                modifier = Modifier.testTag("empty_open_search_button"),
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = if (settings.activeWorkspace == AppWorkspace.YUMMY_ANIME) {
                                        colors.yummyAccent
                                    } else MaterialTheme.colorScheme.primary
                                ),
                                shape = RoundedCornerShape(10.dp)
                            ) {
                                Icon(Icons.Default.Search, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text("Открыть поиск")
                            }
                        }
                    }
                }
            } else {
                items(filteredSorted, key = { it.key }) { item ->
                    PosterTileCard(
                        title = item.title,
                        subtitle = item.subtitle,
                        posterUrl = item.posterUrl,
                        status = item.status,
                        rightBadge = item.rightBadge,
                        onClick = {
                            when (item) {
                                is ShowcaseItem.Yummy -> onOpenYummyEntry(item.entry)
                                is ShowcaseItem.Torrent -> onOpenTorrent(item.record)
                            }
                        }
                    )
                }
            }

            item(span = { GridItemSpan(maxLineSpan) }) {
                Spacer(Modifier.height(12.dp))
            }
        }
    }
}
