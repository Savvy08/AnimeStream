package com.example.ui.player

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.net.Uri
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.OpenInNew
import androidx.compose.material.icons.filled.ScreenRotation
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import com.example.core.AppLogger
import com.example.data.model.formatDuration
import com.example.ui.theme.LocalAnimeColors
import kotlinx.coroutines.delay

@OptIn(UnstableApi::class)
@Composable
fun MediaPlayerScreen(
    title: String,
    streamUrl: String,
    startSeconds: Int,
    lightweightMode: Boolean,
    episodeLabel: String?,
    isEpisodeWatched: Boolean,
    onProgressTick: (positionSeconds: Int, durationSeconds: Int) -> Unit,
    onToggleWatched: () -> Unit,
    onBack: () -> Unit
) {
    val context = LocalContext.current
    val colors = LocalAnimeColors.current
    var isBuffering by remember { mutableStateOf(true) }
    var errorText by remember { mutableStateOf<String?>(null) }
    var currentPosSec by remember { mutableStateOf(startSeconds) }
    var isLandscape by remember { mutableStateOf(false) }

    val exoPlayer = remember(streamUrl, lightweightMode) {
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                if (lightweightMode) 8_000 else 15_000,
                if (lightweightMode) 25_000 else 50_000,
                2_000,
                4_000
            )
            .build()
        ExoPlayer.Builder(context)
            .setLoadControl(loadControl)
            .build()
            .apply {
                val item = MediaItem.fromUri(streamUrl)
                setMediaItem(item)
                if (startSeconds > 0) {
                    seekTo(startSeconds * 1000L)
                }
                prepare()
                playWhenReady = true
            }
    }

    // Immersive system bars & clean release
    DisposableEffect(Unit) {
        val activity = context as? Activity
        val window = activity?.window
        val insetsController = window?.let { WindowCompat.getInsetsController(it, it.decorView) }
        insetsController?.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        insetsController?.hide(WindowInsetsCompat.Type.systemBars())
        onDispose {
            val pos = (exoPlayer.currentPosition / 1000L).toInt().coerceAtLeast(0)
            val dur = (exoPlayer.duration / 1000L).toInt().coerceAtLeast(0)
            onProgressTick(pos, dur)
            exoPlayer.release()
            insetsController?.show(WindowInsetsCompat.Type.systemBars())
            activity?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        }
    }

    DisposableEffect(exoPlayer) {
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                isBuffering = playbackState == Player.STATE_BUFFERING
                if (playbackState == Player.STATE_READY) {
                    errorText = null
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                AppLogger.error("Media3 ошибка: ${error.errorCodeName} ${error.message}")
                errorText = "Не удалось воспроизвести поток (${error.errorCodeName}). Попробуйте внешний плеер."
                isBuffering = false
            }
        }
        exoPlayer.addListener(listener)
        onDispose { exoPlayer.removeListener(listener) }
    }

    // Real-time progress polling (replaces MpvIPCClient Unix socket on macOS)
    LaunchedEffect(exoPlayer) {
        while (true) {
            delay(3_000L)
            val pos = (exoPlayer.currentPosition / 1000L).toInt().coerceAtLeast(0)
            val dur = (exoPlayer.duration / 1000L).toInt().coerceAtLeast(0)
            if (pos > 0) {
                currentPosSec = pos
                onProgressTick(pos, dur)
            }
        }
    }

    BackHandler { onBack() }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
    ) {
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { ctx ->
                PlayerView(ctx).apply {
                    player = exoPlayer
                    useController = true
                    setShowBuffering(PlayerView.SHOW_BUFFERING_NEVER)
                    layoutParams = FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT
                    )
                }
            },
            update = { view -> view.player = exoPlayer }
        )

        // Top overlay controls
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(Color.Black.copy(alpha = 0.55f))
                .windowInsetsPadding(WindowInsets.safeDrawing)
                .padding(horizontal = 8.dp, vertical = 4.dp)
                .align(Alignment.TopCenter),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            IconButton(
                onClick = onBack,
                modifier = Modifier.testTag("player_back_button")
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = "Назад",
                    tint = Color.White
                )
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    style = MaterialTheme.typography.titleSmall,
                    color = Color.White,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                val sub = buildString {
                    if (!episodeLabel.isNullOrBlank()) append(episodeLabel)
                    if (currentPosSec > 0) {
                        if (isNotEmpty()) append(" · ")
                        append(formatDuration(currentPosSec))
                    }
                    if (lightweightMode) {
                        if (isNotEmpty()) append(" · ")
                        append("Лёгкий режим")
                    }
                }
                if (sub.isNotEmpty()) {
                    Text(
                        text = sub,
                        style = MaterialTheme.typography.labelSmall,
                        color = Color.White.copy(alpha = 0.78f),
                        maxLines = 1
                    )
                }
            }
            IconButton(
                onClick = onToggleWatched,
                modifier = Modifier.testTag("player_mark_watched_button")
            ) {
                Icon(
                    imageVector = Icons.Default.CheckCircle,
                    contentDescription = "Отметить серию просмотренной",
                    tint = if (isEpisodeWatched) colors.completedCheck else Color.White.copy(alpha = 0.8f)
                )
            }
            IconButton(
                onClick = {
                    val activity = context as? Activity
                    isLandscape = !isLandscape
                    activity?.requestedOrientation = if (isLandscape) {
                        ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                    } else {
                        ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                    }
                },
                modifier = Modifier.testTag("player_rotate_button")
            ) {
                Icon(
                    imageVector = Icons.Default.ScreenRotation,
                    contentDescription = "Повернуть экран",
                    tint = Color.White
                )
            }
            IconButton(
                onClick = { launchExternalVideoPlayer(context, streamUrl, title, currentPosSec) },
                modifier = Modifier.testTag("player_external_button")
            ) {
                Icon(
                    imageVector = Icons.Default.OpenInNew,
                    contentDescription = "Открыть во внешнем плеере",
                    tint = Color.White
                )
            }
        }

        if (isBuffering && errorText == null) {
            CircularProgressIndicator(
                modifier = Modifier
                    .size(44.dp)
                    .align(Alignment.Center),
                color = MaterialTheme.colorScheme.primary
            )
        }

        errorText?.let { err ->
            Surface(
                modifier = Modifier
                    .align(Alignment.Center)
                    .padding(24.dp),
                shape = RoundedCornerShape(16.dp),
                color = colors.surface.copy(alpha = 0.94f)
            ) {
                Column(
                    modifier = Modifier.padding(20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Text(
                        text = err,
                        style = MaterialTheme.typography.bodyMedium,
                        color = colors.textPrimary
                    )
                    Surface(
                        onClick = { launchExternalVideoPlayer(context, streamUrl, title, currentPosSec) },
                        shape = RoundedCornerShape(10.dp),
                        color = MaterialTheme.colorScheme.primary
                    ) {
                        Text(
                            text = "Открыть во внешнем плеере",
                            style = MaterialTheme.typography.labelLarge,
                            color = Color.White,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp)
                        )
                    }
                }
            }
        }
    }
}

fun launchExternalVideoPlayer(context: Context, url: String, title: String, positionSeconds: Int = 0) {
    val intent = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(Uri.parse(url), "video/*")
        putExtra("title", title)
        if (positionSeconds > 0) {
            putExtra("position", positionSeconds * 1000)
        }
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    try {
        context.startActivity(Intent.createChooser(intent, "Выберите видеоплеер"))
        AppLogger.info("Запущен внешний плеер: $title")
    } catch (e: Exception) {
        AppLogger.error("Внешний плеер не найден: ${e.message}")
    }
}

fun launchMagnetIntent(context: Context, magnet: String) {
    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(magnet)).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    try {
        context.startActivity(Intent.createChooser(intent, "Открыть magnet-ссылку"))
        AppLogger.info("Открыта magnet-ссылка во внешнем приложении")
    } catch (e: Exception) {
        AppLogger.error("Нет приложения для magnet-ссылок: ${e.message}")
    }
}
