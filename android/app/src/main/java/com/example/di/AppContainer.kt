package com.example.di

import android.content.Context
import com.example.data.local.AppDatabase
import com.example.data.local.SettingsStore
import com.example.data.remote.MetadataClient
import com.example.data.remote.TorrServerClient
import com.example.data.repository.AnimeRepository
import okhttp3.OkHttpClient
import java.util.concurrent.TimeUnit

class AppContainer(context: Context) {
    val okHttpClient: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(25, TimeUnit.SECONDS)
            .writeTimeout(25, TimeUnit.SECONDS)
            .followRedirects(true)
            .build()
    }

    val imageOkHttpClient: OkHttpClient by lazy {
        okHttpClient.newBuilder()
            .addInterceptor { chain ->
                val orig = chain.request()
                val rawUrl = orig.url.toString()
                    .replace("https://shikimori.one/", "https://shikimori.io/")
                    .replace("http://shikimori.one/", "https://shikimori.io/")
                val reqBuilder = orig.newBuilder()
                    .url(rawUrl)
                    .header("User-Agent", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15")
                    .header("Accept", "image/jpeg,image/png,image/webp,*/*;q=0.8")
                if (rawUrl.contains("yani.tv")) {
                    reqBuilder.header("Referer", "https://yummyani.me/")
                }
                chain.proceed(reqBuilder.build())
            }
            .build()
    }

    val database: AppDatabase by lazy { AppDatabase.build(context) }
    val settingsStore: SettingsStore by lazy { SettingsStore(context) }
    val metadataClient: MetadataClient by lazy { MetadataClient(okHttpClient) }
    val torrServerClient: TorrServerClient by lazy { TorrServerClient(okHttpClient) }

    val repository: AnimeRepository by lazy {
        AnimeRepository(
            db = database,
            settingsStore = settingsStore,
            metadataClient = metadataClient,
            torrServerClient = torrServerClient
        )
    }
}
