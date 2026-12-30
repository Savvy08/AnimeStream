package com.example.ui.player

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.Bitmap
import android.net.Uri
import android.net.http.SslError
import android.view.View
import android.view.ViewGroup
import android.webkit.ConsoleMessage
import android.webkit.CookieManager
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import java.io.ByteArrayInputStream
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
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.OpenInBrowser
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Shield
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.example.core.AdBlocker
import com.example.core.AppLogger
import com.example.data.model.YummyVideoItem
import com.example.ui.theme.LocalAnimeColors

@Composable
fun OnlinePlayerScreen(
    title: String,
    videos: List<YummyVideoItem>,
    isLoading: Boolean,
    watchedEpisodes: Int,
    adBlockEnabled: Boolean,
    blockedAdsCount: Int,
    onRetry: () -> Unit,
    onMarkWatchedUpTo: (Int) -> Unit,
    onBack: () -> Unit
) {
    val colors = LocalAnimeColors.current
    val context = LocalContext.current

    // Prioritize Kodik -> CVH -> other -> Alloha (Alloha often blocks non-RU/VPN IPs)
    val players = remember(videos) {
        videos.map { it.player }.distinct().sortedWith(
            compareBy<String> { name ->
                val lower = name.lowercase()
                when {
                    lower.contains("kodik") -> 0
                    lower.contains("cvh") -> 1
                    lower.contains("alloha") -> 3
                    else -> 2
                }
            }.thenBy { it }
        )
    }
    var selectedPlayer by remember(players) { mutableStateOf(players.firstOrNull()) }

    val dubbings = remember(videos, selectedPlayer) {
        videos.filter { it.player == selectedPlayer }.map { it.dubbing }.distinct()
    }
    var selectedDubbing by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(dubbings) {
        if (selectedDubbing == null || selectedDubbing !in dubbings) {
            selectedDubbing = dubbings.firstOrNull()
        }
    }

    val episodes = remember(videos, selectedPlayer, selectedDubbing) {
        videos.filter { it.player == selectedPlayer && it.dubbing == selectedDubbing }
            .sortedBy { it.episodeSortKey }
    }

    var activeVideo by remember { mutableStateOf<YummyVideoItem?>(null) }
    var useDirectUrlMode by remember { mutableStateOf(false) }
    var reloadNonce by remember { mutableIntStateOf(0) }
    var webProgress by remember { mutableIntStateOf(0) }
    var webError by remember { mutableStateOf<String?>(null) }
    var isWebLoading by remember { mutableStateOf(false) }
    var menuExpanded by remember { mutableStateOf(false) }

    var customFullscreenView by remember { mutableStateOf<View?>(null) }
    var customViewCallback by remember { mutableStateOf<WebChromeClient.CustomViewCallback?>(null) }

    // Keep same episode number when switching player/dubbing (parity with OnlinePlayerView.swift)
    LaunchedEffect(episodes) {
        val currentNum = activeVideo?.episodeNumber
        val matched = currentNum?.let { num -> episodes.firstOrNull { it.episodeNumber == num } }
        activeVideo = matched
            ?: episodes.firstOrNull { it.episodeSortKey >= (watchedEpisodes + 1).toDouble() }
            ?: episodes.firstOrNull()
        webError = null
    }

    LaunchedEffect(players) {
        if (selectedPlayer == null || selectedPlayer !in players) {
            selectedPlayer = players.firstOrNull()
        }
    }

    BackHandler {
        if (customFullscreenView != null) {
            customViewCallback?.onCustomViewHidden()
            customFullscreenView = null
        } else {
            onBack()
        }
    }

    DisposableEffect(Unit) {
        onDispose {
            (context as? Activity)?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.canvas)
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .windowInsetsPadding(WindowInsets.safeDrawing)
        ) {
            // Top bar
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(colors.sidebar)
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                IconButton(
                    onClick = onBack,
                    modifier = Modifier.testTag("online_player_back_button")
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                        contentDescription = "Назад",
                        tint = colors.textPrimary
                    )
                }
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = title,
                        style = MaterialTheme.typography.titleMedium,
                        color = colors.textPrimary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = activeVideo?.let { "${it.player} · ${it.dubbing} · Серия ${it.episodeNumber}" }
                            ?: "Онлайн-плеер YummyAnime",
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.textMuted,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                if (adBlockEnabled) {
                    Surface(
                        shape = RoundedCornerShape(8.dp),
                        color = colors.completedCheck.copy(alpha = 0.16f),
                        modifier = Modifier.padding(end = 4.dp)
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(3.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Default.Shield,
                                contentDescription = "Блокировщик рекламы активен",
                                tint = colors.completedCheck,
                                modifier = Modifier.size(13.dp)
                            )
                            Text(
                                text = blockedAdsCount.toString(),
                                style = MaterialTheme.typography.labelSmall,
                                color = colors.completedCheck
                            )
                        }
                    }
                }
                Box {
                    IconButton(
                        onClick = { menuExpanded = true },
                        modifier = Modifier.testTag("online_player_menu_button")
                    ) {
                        Icon(
                            imageVector = Icons.Default.Menu,
                            contentDescription = "Меню плеера",
                            tint = colors.textPrimary
                        )
                    }
                    DropdownMenu(
                        expanded = menuExpanded,
                        onDismissRequest = { menuExpanded = false }
                    ) {
                        DropdownMenuItem(
                            text = {
                                Text(if (useDirectUrlMode) "Режим: Прямой → iframe" else "Режим: iframe → Прямой")
                            },
                            leadingIcon = {
                                Icon(Icons.Default.SwapHoriz, contentDescription = null)
                            },
                            onClick = {
                                menuExpanded = false
                                useDirectUrlMode = !useDirectUrlMode
                                webError = null
                                reloadNonce++
                            },
                            modifier = Modifier.testTag("online_toggle_embed_mode")
                        )
                        DropdownMenuItem(
                            text = { Text("Открыть в браузере") },
                            leadingIcon = {
                                Icon(Icons.Default.OpenInBrowser, contentDescription = null)
                            },
                            enabled = activeVideo != null,
                            onClick = {
                                menuExpanded = false
                                activeVideo?.let { current ->
                                    val normalized = normalizeEmbedUrl(current.iframeUrl)
                                    runCatching {
                                        context.startActivity(
                                            Intent(Intent.ACTION_VIEW, Uri.parse(normalized))
                                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                        )
                                    }.onFailure {
                                        AppLogger.error("Не удалось открыть браузер: ${it.message}")
                                    }
                                }
                            },
                            modifier = Modifier.testTag("online_open_browser")
                        )
                        DropdownMenuItem(
                            text = { Text("Обновить список серий") },
                            leadingIcon = {
                                Icon(Icons.Default.Refresh, contentDescription = null)
                            },
                            onClick = {
                                menuExpanded = false
                                webError = null
                                reloadNonce++
                                onRetry()
                            },
                            modifier = Modifier.testTag("online_player_refresh_button")
                        )
                    }
                }
            }

            // Expanded video viewport filling all available space above bottom controls
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .background(Color.Black),
                contentAlignment = Alignment.Center
            ) {
                when {
                    isLoading -> CircularProgressIndicator(color = colors.yummyAccent)
                    activeVideo != null -> {
                        val video = activeVideo!!
                        EmbedIframeWebView(
                            iframeUrl = video.iframeUrl,
                            useDirectUrl = useDirectUrlMode,
                            adBlockEnabled = adBlockEnabled,
                            reloadNonce = reloadNonce,
                            modifier = Modifier.fillMaxSize(),
                            onLoadingChange = { loading -> isWebLoading = loading },
                            onProgressChange = { progress -> webProgress = progress },
                            onError = { message ->
                                webError = message
                                AppLogger.warn("WebView (${video.player}): $message")
                            },
                            onEnterFullscreen = { view, cb ->
                                customFullscreenView = view
                                customViewCallback = cb
                                (context as? Activity)?.requestedOrientation =
                                    ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                            },
                            onExitFullscreen = {
                                customFullscreenView = null
                                customViewCallback = null
                                (context as? Activity)?.requestedOrientation =
                                    ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                            }
                        )

                        if (isWebLoading && webProgress in 1..95) {
                            LinearProgressIndicator(
                                progress = { webProgress / 100f },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(3.dp)
                                    .align(Alignment.TopCenter),
                                color = colors.yummyAccent,
                                trackColor = Color.Transparent
                            )
                        }

                        webError?.let { err ->
                            Surface(
                                shape = RoundedCornerShape(12.dp),
                                color = Color.Black.copy(alpha = 0.84f),
                                modifier = Modifier
                                    .align(Alignment.BottomCenter)
                                    .padding(10.dp)
                                    .fillMaxWidth()
                            ) {
                                Text(
                                    text = err,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = Color.White,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp)
                                )
                            }
                        }
                    }
                    else -> Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.padding(16.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Default.PlayCircle,
                            contentDescription = null,
                            tint = Color.White.copy(alpha = 0.5f),
                            modifier = Modifier.size(40.dp)
                        )
                        Text(
                            text = "Плееры для этого тайтла пока не найдены",
                            style = MaterialTheme.typography.bodyMedium,
                            color = Color.White.copy(alpha = 0.8f)
                        )
                    }
                }
            }

            // Bottom-anchored controls panel (no wasted whitespace below)
            Surface(
                modifier = Modifier
                    .fillMaxWidth()
                    .border(1.dp, colors.border, RoundedCornerShape(topStart = 18.dp, topEnd = 18.dp)),
                shape = RoundedCornerShape(topStart = 18.dp, topEnd = 18.dp),
                color = colors.canvas,
                tonalElevation = 2.dp
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 360.dp)
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    // Smart Alloha region-restriction helper chip
                    val altPlayer = players.firstOrNull { !it.contains("alloha", ignoreCase = true) }
                    if (selectedPlayer?.contains("alloha", ignoreCase = true) == true && altPlayer != null) {
                        Surface(
                            onClick = {
                                selectedPlayer = altPlayer
                                webError = null
                            },
                            shape = RoundedCornerShape(10.dp),
                            color = colors.statusColor(com.example.data.model.WatchStatus.PLANNED).copy(alpha = 0.14f),
                            modifier = Modifier
                                .fillMaxWidth()
                                .border(
                                    1.dp,
                                    colors.statusColor(com.example.data.model.WatchStatus.PLANNED).copy(alpha = 0.4f),
                                    RoundedCornerShape(10.dp)
                                )
                                .testTag("alloha_fallback_button")
                        ) {
                            Text(
                                text = "Alloha может быть ограничен в регионе/VPN. Нажмите, чтобы перейти на $altPlayer.",
                                style = MaterialTheme.typography.bodySmall,
                                color = colors.textPrimary,
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp)
                            )
                        }
                    }

                    activeVideo?.let { current ->
                        val epNum = current.episodeSortKey.toInt().takeIf { it in 1..5000 } ?: 1
                        val isDone = watchedEpisodes >= epNum
                    Surface(
                        onClick = { onMarkWatchedUpTo(epNum) },
                        shape = RoundedCornerShape(12.dp),
                        color = if (isDone) colors.completedCheck.copy(alpha = 0.16f) else colors.surfaceElevated,
                        modifier = Modifier
                            .fillMaxWidth()
                            .border(
                                1.dp,
                                if (isDone) colors.completedCheck.copy(alpha = 0.45f) else colors.border,
                                RoundedCornerShape(12.dp)
                            )
                            .testTag("online_mark_watched_button")
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.Center
                        ) {
                            Icon(
                                imageVector = Icons.Default.CheckCircle,
                                contentDescription = null,
                                tint = if (isDone) colors.completedCheck else colors.textPrimary,
                                modifier = Modifier.size(18.dp)
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(
                                text = if (isDone) "Серия $epNum отмечена просмотренной" else "Отметить серию $epNum просмотренной",
                                style = MaterialTheme.typography.labelLarge,
                                color = if (isDone) colors.completedCheck else colors.textPrimary
                            )
                        }
                    }
                }

                // Player selector
                if (players.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            text = "Плеер",
                            style = MaterialTheme.typography.titleSmall,
                            color = colors.textMuted
                        )
                        LazyRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            contentPadding = PaddingValues(end = 8.dp)
                        ) {
                            items(players) { player ->
                                SelectorChip(
                                    label = player,
                                    selected = player == selectedPlayer,
                                    accent = colors.yummyAccent,
                                    onClick = {
                                        selectedPlayer = player
                                        webError = null
                                    }
                                )
                            }
                        }
                    }
                }

                // Dubbing selector
                if (dubbings.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            text = "Озвучка",
                            style = MaterialTheme.typography.titleSmall,
                            color = colors.textMuted
                        )
                        LazyRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            contentPadding = PaddingValues(end = 8.dp)
                        ) {
                            items(dubbings) { dub ->
                                SelectorChip(
                                    label = dub,
                                    selected = dub == selectedDubbing,
                                    accent = MaterialTheme.colorScheme.primary,
                                    onClick = {
                                        selectedDubbing = dub
                                        webError = null
                                    }
                                )
                            }
                        }
                    }
                }

                // Episodes grid strip
                if (episodes.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            text = "Серии (${episodes.size})",
                            style = MaterialTheme.typography.titleSmall,
                            color = colors.textMuted
                        )
                        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            items(episodes, key = { it.id }) { ep ->
                                val isCurrent = ep.id == activeVideo?.id
                                val epInt = ep.episodeSortKey.toInt()
                                val watched = epInt in 1..watchedEpisodes
                                Surface(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(10.dp))
                                        .clickable {
                                            activeVideo = ep
                                            webError = null
                                        }
                                        .border(
                                            1.dp,
                                            when {
                                                isCurrent -> colors.yummyAccent
                                                watched -> colors.completedCheck.copy(alpha = 0.5f)
                                                else -> colors.border
                                            },
                                            RoundedCornerShape(10.dp)
                                        ),
                                    color = when {
                                        isCurrent -> colors.yummyAccent.copy(alpha = 0.2f)
                                        watched -> colors.completedCheck.copy(alpha = 0.10f)
                                        else -> colors.surface
                                    }
                                ) {
                                    Box(
                                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Text(
                                            text = ep.episodeNumber,
                                            style = MaterialTheme.typography.labelLarge.copy(
                                                fontWeight = if (isCurrent) FontWeight.Bold else FontWeight.Medium
                                            ),
                                            color = when {
                                                isCurrent -> colors.yummyAccent
                                                watched -> colors.completedCheck
                                                else -> colors.textPrimary
                                            }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                    Spacer(Modifier.height(4.dp))
                }
            }
        }

        // Fullscreen custom view overlay
        customFullscreenView?.let { fsView ->
            AndroidView(
                factory = { ctx ->
                    FrameLayout(ctx).apply {
                        setBackgroundColor(android.graphics.Color.BLACK)
                        (fsView.parent as? ViewGroup)?.removeView(fsView)
                        addView(
                            fsView,
                            FrameLayout.LayoutParams(
                                ViewGroup.LayoutParams.MATCH_PARENT,
                                ViewGroup.LayoutParams.MATCH_PARENT
                            )
                        )
                    }
                },
                modifier = Modifier.fillMaxSize()
            )
        }
    }
}

private fun normalizeEmbedUrl(raw: String): String {
    var trimmed = raw.trim()
    if (trimmed.startsWith("//")) trimmed = "https:$trimmed"
    return trimmed
}

@Composable
private fun SelectorChip(
    label: String,
    selected: Boolean,
    accent: Color,
    onClick: () -> Unit
) {
    val colors = LocalAnimeColors.current
    Surface(
        modifier = Modifier
            .clip(RoundedCornerShape(10.dp))
            .clickable(onClick = onClick)
            .border(
                1.dp,
                if (selected) accent else colors.border,
                RoundedCornerShape(10.dp)
            ),
        color = if (selected) accent.copy(alpha = 0.18f) else colors.surface
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.labelLarge,
            color = if (selected) accent else colors.textPrimary,
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp)
        )
    }
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
private fun EmbedIframeWebView(
    iframeUrl: String,
    useDirectUrl: Boolean,
    adBlockEnabled: Boolean,
    reloadNonce: Int,
    modifier: Modifier = Modifier,
    onLoadingChange: (Boolean) -> Unit,
    onProgressChange: (Int) -> Unit,
    onError: (String) -> Unit,
    onEnterFullscreen: (View, WebChromeClient.CustomViewCallback) -> Unit,
    onExitFullscreen: () -> Unit
) {
    val normalizedUrl = remember(iframeUrl) { normalizeEmbedUrl(iframeUrl) }
    // Exact escaping parity with OnlinePlayerView.swift (& -> &amp;, " -> &quot;)
    val safeUrl = remember(normalizedUrl) {
        normalizedUrl.replace("&", "&amp;").replace("\"", "&quot;")
    }
    val html = remember(safeUrl) {
        """
        <!DOCTYPE html>
        <html>
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
          <meta name="referrer" content="origin" />
          <style>
            html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
            iframe { border: 0; width: 100%; height: 100%; display: block; }
          </style>
        </head>
        <body>
          <iframe src="$safeUrl" allow="autoplay; fullscreen; encrypted-media; picture-in-picture" allowfullscreen webkitallowfullscreen referrerpolicy="origin"></iframe>
        </body>
        </html>
        """.trimIndent()
    }

    val loadKey = "$useDirectUrl|$adBlockEnabled|$reloadNonce|$normalizedUrl"
    var lastLoadKey by remember { mutableStateOf("") }
    val currentUseDirectUrl by rememberUpdatedState(useDirectUrl)
    val currentNormalizedUrl by rememberUpdatedState(normalizedUrl)
    val currentAdBlockEnabled by rememberUpdatedState(adBlockEnabled)

    AndroidView(
        modifier = modifier,
        factory = { ctx ->
            WebView(ctx).apply {
                layoutParams = FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
                )
                setBackgroundColor(android.graphics.Color.BLACK)
                setLayerType(View.LAYER_TYPE_HARDWARE, null)

                // Third-party cookies are required by Kodik/Alloha/CVH inside iframe
                val cookieManager = CookieManager.getInstance()
                cookieManager.setAcceptCookie(true)
                cookieManager.setAcceptThirdPartyCookies(this, true)

                settings.apply {
                    javaScriptEnabled = true
                    domStorageEnabled = true
                    databaseEnabled = true
                    allowContentAccess = true
                    javaScriptCanOpenWindowsAutomatically = false
                    mediaPlaybackRequiresUserGesture = false
                    mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
                    loadWithOverviewMode = true
                    useWideViewPort = true
                    setSupportMultipleWindows(true)
                    userAgentString =
                        "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
                }

                webViewClient = object : WebViewClient() {
                    override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                        onLoadingChange(true)
                    }

                    override fun onPageFinished(view: WebView?, url: String?) {
                        onLoadingChange(false)
                        if (currentAdBlockEnabled) {
                            view?.evaluateJavascript(AdBlocker.cosmeticHideJs, null)
                        }
                    }

                    override fun shouldInterceptRequest(
                        view: WebView?,
                        request: WebResourceRequest?
                    ): WebResourceResponse? {
                        if (currentAdBlockEnabled && request?.isForMainFrame == false && AdBlocker.shouldBlock(request.url)) {
                            return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
                        }
                        return super.shouldInterceptRequest(view, request)
                    }

                    override fun shouldOverrideUrlLoading(
                        view: WebView?,
                        request: WebResourceRequest?
                    ): Boolean {
                        val isMainFrame = request?.isForMainFrame == true
                        val uri = request?.url ?: return false
                        val host = uri.host?.lowercase().orEmpty()
                        val scheme = uri.scheme?.lowercase().orEmpty()
                        if (!isMainFrame) return false
                        if (scheme == "about" || scheme == "data" || scheme == "blob") return false
                        if (host.contains("yummyani.me") || host.contains("yani.tv")) return false
                        val initialHost = Uri.parse(currentNormalizedUrl).host?.lowercase().orEmpty()
                        if (currentUseDirectUrl && initialHost.isNotEmpty() && host.endsWith(initialHost.substringAfter('.'))) {
                            return false
                        }
                        // When AdBlock is ON block top-level ad/redirect hijacks; when OFF allow normal navigation
                        return currentAdBlockEnabled
                    }

                    override fun onReceivedError(
                        view: WebView?,
                        request: WebResourceRequest?,
                        error: WebResourceError?
                    ) {
                        if (request?.isForMainFrame == true) {
                            onLoadingChange(false)
                            onError("Ошибка загрузки: ${error?.description ?: "сеть недоступна"}. Попробуйте другой плеер, режим или «В браузере».")
                        } else {
                            AppLogger.warn("WebView subresource error: ${request?.url} — ${error?.description}")
                        }
                    }

                    override fun onReceivedHttpError(
                        view: WebView?,
                        request: WebResourceRequest?,
                        errorResponse: WebResourceResponse?
                    ) {
                        if (request?.isForMainFrame == true && (errorResponse?.statusCode ?: 0) >= 400) {
                            onError("Сервер плеера вернул HTTP ${errorResponse?.statusCode}")
                        }
                    }

                    override fun onReceivedSslError(
                        view: WebView?,
                        handler: SslErrorHandler?,
                        error: SslError?
                    ) {
                        handler?.cancel()
                        onLoadingChange(false)
                        onError("Ошибка SSL-сертификата плеера. Откройте в браузере или выберите другой плеер.")
                    }
                }

                webChromeClient = object : WebChromeClient() {
                    override fun onProgressChanged(view: WebView?, newProgress: Int) {
                        onProgressChange(newProgress)
                        if (newProgress >= 100) onLoadingChange(false)
                    }

                    override fun onConsoleMessage(consoleMessage: ConsoleMessage?): Boolean {
                        val msg = consoleMessage ?: return false
                        if (msg.messageLevel() == ConsoleMessage.MessageLevel.ERROR) {
                            AppLogger.warn("WebView JS: ${msg.message()}")
                        }
                        return true
                    }

                    override fun onCreateWindow(
                        view: WebView?,
                        isDialog: Boolean,
                        isUserGesture: Boolean,
                        resultMsg: android.os.Message?
                    ): Boolean {
                        if (currentAdBlockEnabled) return false
                        // When AdBlock is disabled, open target URL in the current WebView
                        val hit = view?.hitTestResult?.extra
                        if (!hit.isNullOrBlank()) {
                            view.loadUrl(hit)
                        }
                        return false
                    }

                    override fun onShowCustomView(view: View?, callback: CustomViewCallback?) {
                        if (view != null && callback != null) {
                            onEnterFullscreen(view, callback)
                        }
                    }

                    override fun onHideCustomView() {
                        onExitFullscreen()
                    }
                }
            }
        },
        update = { webView ->
            webView.settings.setSupportMultipleWindows(adBlockEnabled)
            if (lastLoadKey != loadKey) {
                lastLoadKey = loadKey
                AppLogger.info("OnlinePlayer load (direct=$useDirectUrl): $normalizedUrl")
                if (useDirectUrl) {
                    webView.loadUrl(
                        normalizedUrl,
                        mapOf("Referer" to "https://old.yummyani.me/")
                    )
                } else {
                    webView.loadDataWithBaseURL(
                        "https://old.yummyani.me/",
                        html,
                        "text/html",
                        "UTF-8",
                        null
                    )
                }
            }
        },
        onRelease = { webView ->
            webView.stopLoading()
            webView.destroy()
        }
    )
}
