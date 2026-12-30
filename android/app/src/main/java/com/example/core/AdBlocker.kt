package com.example.core

import android.net.Uri
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.Locale

// Built-in uBlock/EasyList-inspired request & cosmetic ad blocker for the WebView online player
object AdBlocker {
    private val _blockedCount = MutableStateFlow(0)
    val blockedCount: StateFlow<Int> = _blockedCount.asStateFlow()

    private val blockedHosts = setOf(
        "doubleclick.net",
        "googlesyndication.com",
        "googleadservices.com",
        "adservice.google.com",
        "googletagservices.com",
        "googletagmanager.com",
        "google-analytics.com",
        "an.yandex.ru",
        "yabs.yandex.ru",
        "yandexadexchange.net",
        "mc.yandex.ru",
        "adfox.ru",
        "adriver.ru",
        "adhigh.net",
        "betweendigital.com",
        "directadvert.ru",
        "marketgid.com",
        "mgid.com",
        "redtram.com",
        "trafmag.com",
        "kadam.net",
        "popads.net",
        "popcash.net",
        "propellerads.com",
        "adsterra.com",
        "exoclick.com",
        "juicyads.com",
        "trafficjunky.net",
        "trafficfactory.biz",
        "clickadu.com",
        "hilltopads.net",
        "adcash.com",
        "pushame.com",
        "alwingulla.com",
        "acint.net",
        "banners.adfox.ru",
        "syndication.exdynsrv.com",
        "a.realsrv.com",
        "creativecdn.com",
        "taboola.com",
        "outbrain.com",
        "criteo.com",
        "pubmatic.com",
        "rubiconproject.com",
        "openx.net",
        "smartadserver.com",
        "adnxs.com",
        "moatads.com",
        "scorecardresearch.com",
        "adroll.com",
        "clickiocdn.com",
        "rtbhouse.com",
        "mybestmv.com",
        "streamad.ru",
        "videoroll.net",
        "videonow.ru",
        "moe.video",
        "advideo.ru",
        "adv.kinopoisk.ru",
        "ads.vk.com",
        "top-fwz1.mail.ru",
        "counter.yadro.ru",
        "liveinternet.ru",
        "rambler.ru",
        "tizer",
        "teaser",
        "popunder",
        "clickunder",
        "1xbet",
        "melbet",
        "mostbet",
        "pin-up",
        "parimatch",
        "fonbet"
    )

    // Safe guard: never block actual video streams
    private val mediaWhitelistExt = listOf(".m3u8", ".mpd", ".mp4", ".webm", ".ts", ".m4s", ".vtt", ".srt")

    private val blockedPathKeywords = listOf(
        "/vast",
        "/vpaid",
        "/preroll",
        "/midroll",
        "/postroll",
        "/popunder",
        "/clickunder",
        "/pagead/",
        "/ads/",
        "/adserver",
        "/banner/",
        "/banners/",
        "ad_script",
        "ads.js",
        "adv.js",
        "pop.js",
        "popunder.js",
        "vast.xml",
        "ima3.js",
        "googlesyndication"
    )

    val cosmeticHideJs: String = """
        (function() {
          try {
            var styleId = 'animestream-ublock-style';
            if (document.getElementById(styleId)) return;
            var style = document.createElement('style');
            style.id = styleId;
            style.textContent = [
              '[id*="ad_"]', '[id*="ads_"]', '[id*="banner"]', '[id*="popunder"]',
              '[class*="ad-banner"]', '[class*="ads-"]', '[class*="popup-ad"]',
              '[class*="preroll"]', '[class*="vast-"]', '[class*="teaser"]',
              'iframe[src*="doubleclick"]', 'iframe[src*="yandex"]', 'iframe[src*="popads"]',
              'iframe[src*="exoclick"]', 'a[href*="1xbet"]', 'a[href*="melbet"]',
              'a[href*="mostbet"]', 'a[href*="pin-up"]', 'div[data-ad]'
            ].join(',') + ' { display: none !important; visibility: hidden !important; pointer-events: none !important; }';
            (document.head || document.documentElement).appendChild(style);
          } catch (e) {}
        })();
    """.trimIndent()

    fun shouldBlock(uri: Uri?): Boolean {
        if (uri == null) return false
        val full = uri.toString().lowercase(Locale.ROOT)
        val path = uri.path?.lowercase(Locale.ROOT).orEmpty()
        val host = uri.host?.lowercase(Locale.ROOT).orEmpty()

        // Allow direct media segments unless served directly from a known ad domain
        val isMedia = mediaWhitelistExt.any { path.endsWith(it) || path.contains("$it?") }

        val hostBlocked = blockedHosts.any { pattern ->
            host == pattern || host.endsWith(".$pattern") || host.contains(pattern)
        }
        if (hostBlocked) {
            recordBlocked()
            return true
        }
        if (isMedia) return false

        val pathBlocked = blockedPathKeywords.any { full.contains(it) }
        if (pathBlocked) {
            recordBlocked()
            return true
        }
        return false
    }

    private fun recordBlocked() {
        _blockedCount.value = _blockedCount.value + 1
    }

    fun resetCounter() {
        _blockedCount.value = 0
    }
}
