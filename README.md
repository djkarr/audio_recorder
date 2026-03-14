# DK Audio Recorder

Android-only Flutter app with:
- Record / Pause / Resume / Stop
- Save / Cancel / Delete session flow
- Foreground service notification while recording
- Public, user-visible storage via MediaStore in `Music/DK Audio Recorder/`
- Recordings list, playback, rename, and multi-delete
- Persisted settings (quality, format, theme)

## Run

1. Install Flutter + Android SDK.
2. From project root:

```bash
flutter pub get
flutter run -d <android_device_id>
```

Build APK:

```bash
flutter build apk --debug
```

Output APK:
- `build/app/outputs/flutter-apk/app-debug.apk`

## Storage

Saved recordings are written with scoped storage to:
- `Music/DK Audio Recorder/`

Files are inserted through Android MediaStore, so they are visible in Files apps and over USB/MTP.

## Settings

- Quality: Low / Medium / High
- Format: `.mp3` / `.wav` (applies to new saves)
- Theme: Light / Dark / Ocean / Forest Green

Settings persist using `shared_preferences`.

## Android notes

### Permissions
- `RECORD_AUDIO`
- `FOREGROUND_SERVICE`
- `FOREGROUND_SERVICE_MICROPHONE`
- `POST_NOTIFICATIONS`

The app requests microphone and notification permission at runtime when recording starts.

### Foreground recording
- Recording runs in a foreground service (`RecordingForegroundService`) with a persistent notification.
- If app goes to background while recording, recording continues.

### Build config
- `minSdk = 24`
- `ndkVersion = "27.0.12077973"`

## Dependencies used

- `permission_handler`: runtime microphone/notification permissions
- `shared_preferences`: persist app settings
- `just_audio`: playback with play/pause/stop/seek
- `ffmpeg_kit_flutter_new_min_gpl`: convert temp recording to selected output (`.mp3`/`.wav`) before MediaStore save
- `intl`: timestamp formatting for default filenames and list display
