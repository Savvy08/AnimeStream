package com.example.ui.screens

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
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
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.FileOpen
import androidx.compose.material.icons.filled.OpenInNew
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.model.AnimeCard
import com.example.data.model.MetadataProvider
import com.example.data.model.SearchResult
import com.example.ui.SearchUiState
import com.example.ui.components.PosterImage
import com.example.ui.player.launchMagnetIntent
import com.example.ui.theme.LocalAnimeColors

@Composable
fun SearchScreen(
    state: SearchUiState,
    provider: MetadataProvider,
    torrServerOnline: Boolean,
    onQueryChange: (String) -> Unit,
    onMagnetChange: (String) -> Unit,
    onSearch: () -> Unit,
    onCardClick: (AnimeCard) -> Unit,
    onAddTorrent: (SearchResult) -> Unit,
    onAddManualMagnet: () -> Unit,
    onUploadTorrentFile: (Uri) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalAnimeColors.current
    val context = LocalContext.current
    val keyboard = LocalSoftwareKeyboardController.current

    val torrentPicker = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri != null) onUploadTorrentFile(uri)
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
                text = "Поиск и добавление",
                style = MaterialTheme.typography.headlineSmall,
                color = colors.textPrimary
            )
        }

        // Search input row
        item {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OutlinedTextField(
                    value = state.query,
                    onValueChange = onQueryChange,
                    placeholder = { Text("Название аниме, качество, озвучка…") },
                    singleLine = true,
                    leadingIcon = { Icon(Icons.Default.Search, contentDescription = null) },
                    trailingIcon = {
                        if (state.query.isNotEmpty()) {
                            IconButton(onClick = { onQueryChange("") }) {
                                Icon(Icons.Default.Close, contentDescription = "Очистить")
                            }
                        }
                    },
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = {
                        keyboard?.hide()
                        onSearch()
                    }),
                    modifier = Modifier
                        .weight(1f)
                        .testTag("search_query_input"),
                    shape = RoundedCornerShape(12.dp)
                )
                Button(
                    onClick = {
                        keyboard?.hide()
                        onSearch()
                    },
                    enabled = !state.isSearching && state.query.isNotBlank(),
                    modifier = Modifier
                        .height(54.dp)
                        .testTag("search_submit_button"),
                    shape = RoundedCornerShape(12.dp)
                ) {
                    if (state.isSearching) {
                        CircularProgressIndicator(modifier = Modifier.size(18.dp), color = Color.White, strokeWidth = 2.dp)
                    } else {
                        Text("Найти")
                    }
                }
            }
        }

        if (!torrServerOnline) {
            item {
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = colors.statusColor(com.example.data.model.WatchStatus.PLANNED).copy(alpha = 0.14f),
                    modifier = Modifier
                        .fillMaxWidth()
                        .border(
                            1.dp,
                            colors.statusColor(com.example.data.model.WatchStatus.PLANNED).copy(alpha = 0.35f),
                            RoundedCornerShape(12.dp)
                        )
                ) {
                    Text(
                        text = "TorrServer не запущен (в предпросмотре AI Studio его нет). На реальном устройстве запустите TorrServe или укажите LAN-адрес в Настройках — а пока доступны magnet-ссылки и онлайн-плеер YummyAnime.",
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.textPrimary,
                        modifier = Modifier.padding(12.dp)
                    )
                }
            }
        }

        state.error?.let { err ->
            item {
                Text(
                    text = err,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.error
                )
            }
        }

        // Anime cards row
        if (state.animeCards.isNotEmpty()) {
            item {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        text = "Аниме (${provider.title}) — нажмите для деталей или онлайн-плеера",
                        style = MaterialTheme.typography.titleSmall,
                        color = colors.textMuted
                    )
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        items(state.animeCards, key = { "${it.sourceProvider}_${it.id}" }) { card ->
                            SearchAnimeCardItem(card = card, onClick = { onCardClick(card) })
                        }
                    }
                }
            }
        }

        // Torrent results header
        item {
            Text(
                text = "Найденные раздачи (${state.torrentResults.size})",
                style = MaterialTheme.typography.titleMedium,
                color = colors.textPrimary
            )
        }

        if (state.torrentResults.isEmpty()) {
            item {
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = colors.surface,
                    modifier = Modifier
                        .fillMaxWidth()
                        .border(1.dp, colors.border, RoundedCornerShape(12.dp))
                ) {
                    Text(
                        text = if (state.isSearching) {
                            "Ищу раздачи на NNM-Club, Rutor, Nyaa и JacRed…"
                        } else {
                            "Введите название аниме сверху или добавьте magnet / .torrent ниже"
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.textMuted,
                        modifier = Modifier.padding(16.dp)
                    )
                }
            }
        } else {
            items(state.torrentResults) { res ->
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = colors.surface,
                    modifier = Modifier
                        .fillMaxWidth()
                        .border(1.dp, colors.border, RoundedCornerShape(12.dp))
                ) {
                    Column(
                        modifier = Modifier.padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = res.title,
                            style = MaterialTheme.typography.titleSmall,
                            color = colors.textPrimary,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Surface(
                                shape = RoundedCornerShape(6.dp),
                                color = MaterialTheme.colorScheme.primary.copy(alpha = 0.16f)
                            ) {
                                Text(
                                    text = res.source,
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.primary,
                                    modifier = Modifier.padding(horizontal = 6.dp, vertical = 3.dp)
                                )
                            }
                            if (res.size.isNotBlank()) {
                                Text(res.size, style = MaterialTheme.typography.bodySmall, color = colors.textMuted)
                            }
                            if (res.seeders > 0 || res.peers > 0) {
                                Text(
                                    text = "▲${res.seeders}  ▼${res.peers}",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = colors.completedCheck
                                )
                            }
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Button(
                                onClick = { onAddTorrent(res) },
                                shape = RoundedCornerShape(8.dp),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(Icons.Default.Add, contentDescription = null, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(4.dp))
                                Text("В TorrServer", maxLines = 1)
                            }
                            OutlinedButton(
                                onClick = { launchMagnetIntent(context, res.magnet) },
                                shape = RoundedCornerShape(8.dp),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp)
                            ) {
                                Icon(Icons.Default.OpenInNew, contentDescription = "Открыть magnet", modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(4.dp))
                                Text("Magnet", maxLines = 1)
                            }
                        }
                    }
                }
            }
        }

        // Manual magnet / .torrent section
        item {
            Surface(
                shape = RoundedCornerShape(14.dp),
                color = colors.surface,
                modifier = Modifier
                    .fillMaxWidth()
                    .border(1.dp, colors.border, RoundedCornerShape(14.dp))
            ) {
                Column(
                    modifier = Modifier.padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Text(
                        text = "Добавить вручную (magnet-ссылка или .torrent файл)",
                        style = MaterialTheme.typography.titleSmall,
                        color = colors.textPrimary
                    )
                    OutlinedTextField(
                        value = state.magnetInput,
                        onValueChange = onMagnetChange,
                        placeholder = { Text("magnet:?xt=… или ссылка на .torrent") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth().testTag("manual_magnet_input"),
                        shape = RoundedCornerShape(10.dp)
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(
                            onClick = onAddManualMagnet,
                            enabled = state.magnetInput.isNotBlank(),
                            modifier = Modifier.weight(1f).testTag("add_magnet_button"),
                            colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary),
                            shape = RoundedCornerShape(10.dp)
                        ) {
                            Text("Добавить")
                        }
                        OutlinedButton(
                            onClick = { torrentPicker.launch(arrayOf("application/x-bittorrent", "*/*")) },
                            modifier = Modifier.testTag("pick_torrent_file_button"),
                            shape = RoundedCornerShape(10.dp)
                        ) {
                            Icon(Icons.Default.FileOpen, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(".torrent")
                        }
                    }
                }
            }
        }

        item { Spacer(Modifier.height(16.dp)) }
    }
}

@Composable
private fun SearchAnimeCardItem(
    card: AnimeCard,
    onClick: () -> Unit
) {
    val colors = LocalAnimeColors.current
    Column(
        modifier = Modifier
            .width(126.dp)
            .clip(RoundedCornerShape(12.dp))
            .clickable(onClick = onClick)
            .background(colors.surface)
            .border(1.dp, colors.border, RoundedCornerShape(12.dp))
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(0.72f)
                .clip(RoundedCornerShape(topStart = 12.dp, topEnd = 12.dp))
        ) {
            PosterImage(url = card.posterUrl, contentDescription = card.displayTitle, modifier = Modifier.fillMaxSize())
            card.score?.let { score ->
                Surface(
                    shape = RoundedCornerShape(6.dp),
                    color = Color.Black.copy(alpha = 0.72f),
                    modifier = Modifier.align(Alignment.TopEnd).padding(6.dp)
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 5.dp, vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            Icons.Default.Star,
                            contentDescription = null,
                            tint = Color(0xFFFFB74D),
                            modifier = Modifier.size(11.dp)
                        )
                        Spacer(Modifier.width(2.dp))
                        Text(score, style = MaterialTheme.typography.labelSmall, color = Color.White)
                    }
                }
            }
        }
        Text(
            text = card.displayTitle,
            style = MaterialTheme.typography.bodySmall,
            color = colors.textPrimary,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(8.dp)
        )
    }
}
