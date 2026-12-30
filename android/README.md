# AnimeStream Android

Android-клиент AnimeStream (`arm64-v8a`) на Kotlin + Jetpack Compose + Material 3 + Media3 (ExoPlayer) + Room + OkHttp/Moshi + Coil со встроенным TorrServer MatriX.153 (`Foreground Service`).

- `applicationId`: `com.aistudio.animestream.qxrktp` (сохранен для обновления поверх без потери данных)
- `minSdk`: `24`, `compileSdk` / `targetSdk`: `37`
- AGP `9.1.1`, Kotlin `2.4.21`, Gradle `9.3.1`

## Сборка APK

В GitHub Actions (`.github/workflows/build-android.yml`) при каждом push в `android/**`:
- подтягивается `TorrServer-android-arm64` (`MatriX.153`) как `jniLibs/arm64-v8a/libtorrserver.so` (в git бинарник не хранится);
- APK подписывается постоянным ключом из GitHub Secrets (`ANDROID_KEYSTORE_*`), чтобы все следующие версии обновлялись поверх без удаления данных;
- готовый `AnimeStream-v1.2.0-android.apk` публикуется в Artifacts и GitHub Release `v1.2.0`.

Внутри приложения (`Настройки -> Система -> Обновление приложения`) есть проверка и установка новых APK из GitHub Releases через `FileProvider`.
