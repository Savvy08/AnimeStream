# AnimeStream Android

Android-клиент AnimeStream на Kotlin + Jetpack Compose + Material 3 + Media3 (ExoPlayer) + Room + OkHttp/Moshi + Coil.

- `applicationId`: `com.aistudio.animestream.qxrktp`
- `minSdk`: `24`, `compileSdk` / `targetSdk`: `37`
- AGP `9.1.1`, Kotlin `2.4.21`, Gradle `9.3.1`

## Сборка APK

В GitHub Actions (`.github/workflows/build-android.yml`) при каждом push в `android/**` собирается debug APK с временным `debug.keystore` и публикуется в Artifacts и GitHub Release `android-v1.0`.

Локально:

1. Создать `android/debug.keystore` (пароль `android`, alias `androiddebugkey`):
   ```bash
   keytool -genkeypair -keystore debug.keystore -storepass android -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
   ```
2. Запустить `./gradlew assembleDebug`

Для release-сборки нужны `my-upload-key.jks` и переменные `KEYSTORE_PATH`, `STORE_PASSWORD`, `KEY_PASSWORD`.
