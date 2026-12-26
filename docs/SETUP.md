# Setting up your own Tally

Tally needs a Supabase project and a Google Cloud project of your own. The keys of the published app are not in this repository.

## 1. Supabase

1. Create a project at [supabase.com](https://supabase.com).
2. In the SQL editor, run every file in `supabase/migrations/` in order (or use `supabase db push`). They create the tables, Row Level Security, limits, and the default categories for new users.
3. Under **Authentication → Providers → Google**, enable the provider and enter the Web client ID and secret from step 2 below. Tick *Skip nonce check* if `signInWithIdToken` rejects the nonce.
4. Copy the **Project URL** and the **anon key** from the project settings.

## 2. Google Cloud

1. Create a project and enable the **Gmail API**.
2. Configure the OAuth consent screen (user type External) and add the `.../auth/gmail.readonly` scope. New projects start in **Testing** mode: add your address as a test user, and note that the permission expires after 7 days. Moving to **In production** lifts that, with a warning screen and a 100-user cap until Google verifies the app.
3. Create an **OAuth client ID of type Web**. This is `GOOGLE_WEB_CLIENT_ID`, and Supabase uses it too.
4. Create an **OAuth client ID of type Android** with package `com.jiiooo.expense_tracker` and the SHA-1 of your debug key, and another one for your release key:

   ```bash
   keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android | grep SHA1
   ```

## 3. Local configuration

Copy `env.example.json` to `env.json` (ignored by git), fill it in, then:

```bash
flutter run --dart-define-from-file=env.json
```

Without these values the app shows a message that the configuration is missing.

## 4. Release signing

A release build fails when `android/key.properties` is missing; the debug key is never used for releases.

1. Create the key once:

   ```bash
   bash tool/buat_kunci_rilis.sh
   ```

   The script asks for a password, creates `~/keys/tally-release.jks` and `android/key.properties`, and prints the SHA-1. It never overwrites existing files.

   **Back up the `.jks` file and its password.** Without them you cannot update an app that is already installed. `android/key.properties` holds the password in plain text and is ignored by git.

2. Register the printed SHA-1 as an Android OAuth client (step 2.4), or Google sign-in fails in release builds.

3. Build the APK for phones:

   ```bash
   flutter build apk --release --target-platform android-arm64 --dart-define-from-file=env.json --split-debug-info=symbols
   ```

   Use `android-x64` for an emulator. Keep the `symbols/` folder of each release to read stack traces.

A release APK cannot be installed over a debug build because the keys differ: remove the debug app first.

## 5. New-version notice

The app does not update itself. At most once a day it reads `version.json` from the site configured in `lib/core/update/update_info.dart` and shows a card when the `build` number there is higher than the installed one:

```json
{"build": 22, "versi": "1.11.0", "catatan": ["Up to three short notes, in Indonesian"], "catatan_en": ["The same notes in English (optional)"], "halaman": "https://jiiooo.github.io/tally-site/unduh.html"}
```

In a fork, change that address in Dart and in `TallyNotifyPlugin.kt`, which only opens pages on the same site.

## 6. README pictures

The screenshots and the demo GIF are rendered from the real UI code with made-up data, so no phone or account is involved:

```bash
TALLY_README_MEDIA=/tmp/readme flutter test test/features/readme_media_test.dart
cp /tmp/readme/*.png docs/screenshots/
ffmpeg -y -framerate 12.5 -i /tmp/readme/frames/%04d.png -vf "scale=300:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" docs/demo.gif
```
