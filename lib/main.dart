import 'dart:async';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await AppSettingsStore.load();
  runApp(DkAudioRecorderApp(initialSettings: settings));
}

enum RecorderUiState { idle, recording, paused }

enum RecordingQuality { low, medium, high }

enum RecordingFormat { mp3, wav }

enum ThemePreset { light, dark, ocean, forestGreen }

class AppSettings {
  const AppSettings({
    required this.quality,
    required this.format,
    required this.themePreset,
  });

  final RecordingQuality quality;
  final RecordingFormat format;
  final ThemePreset themePreset;

  AppSettings copyWith({
    RecordingQuality? quality,
    RecordingFormat? format,
    ThemePreset? themePreset,
  }) {
    return AppSettings(
      quality: quality ?? this.quality,
      format: format ?? this.format,
      themePreset: themePreset ?? this.themePreset,
    );
  }
}

class AppSettingsStore {
  static const _qualityKey = 'settings_quality';
  static const _formatKey = 'settings_format';
  static const _themeKey = 'settings_theme';

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppSettings(
      quality: _qualityFromString(prefs.getString(_qualityKey) ?? 'medium'),
      format: _formatFromString(prefs.getString(_formatKey) ?? 'mp3'),
      themePreset: _themeFromString(prefs.getString(_themeKey) ?? 'light'),
    );
  }

  static Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_qualityKey, settings.quality.name);
    await prefs.setString(_formatKey, settings.format.name);
    await prefs.setString(_themeKey, settings.themePreset.name);
  }

  static RecordingQuality _qualityFromString(String value) {
    return RecordingQuality.values.firstWhere(
      (item) => item.name == value,
      orElse: () => RecordingQuality.medium,
    );
  }

  static RecordingFormat _formatFromString(String value) {
    return RecordingFormat.values.firstWhere(
      (item) => item.name == value,
      orElse: () => RecordingFormat.mp3,
    );
  }

  static ThemePreset _themeFromString(String value) {
    return ThemePreset.values.firstWhere(
      (item) => item.name == value,
      orElse: () => ThemePreset.light,
    );
  }
}

class QualityConfig {
  const QualityConfig({
    required this.sampleRate,
    required this.recorderBitrate,
    required this.mp3BitrateKbps,
  });

  final int sampleRate;
  final int recorderBitrate;
  final int mp3BitrateKbps;
}

QualityConfig qualityConfig(RecordingQuality quality) {
  switch (quality) {
    case RecordingQuality.low:
      return const QualityConfig(
        sampleRate: 22050,
        recorderBitrate: 64000,
        mp3BitrateKbps: 96,
      );
    case RecordingQuality.medium:
      return const QualityConfig(
        sampleRate: 44100,
        recorderBitrate: 128000,
        mp3BitrateKbps: 160,
      );
    case RecordingQuality.high:
      return const QualityConfig(
        sampleRate: 48000,
        recorderBitrate: 192000,
        mp3BitrateKbps: 256,
      );
  }
}

class RecordingEntry {
  const RecordingEntry({
    required this.id,
    required this.displayName,
    required this.uri,
    required this.durationMs,
    required this.dateAddedMillis,
  });

  final int id;
  final String displayName;
  final String uri;
  final int durationMs;
  final int dateAddedMillis;

  String get baseName {
    final index = displayName.lastIndexOf('.');
    if (index <= 0) {
      return displayName;
    }
    return displayName.substring(0, index);
  }
}

class AndroidAudioBridge {
  static const _channel = MethodChannel('dk_audio_recorder/methods');

  static Future<Map<String, dynamic>> getState() async {
    final result = await _channel.invokeMethod<dynamic>('getState');
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<void> startRecording({required QualityConfig quality}) {
    return _channel.invokeMethod<void>('startRecording', {
      'sampleRate': quality.sampleRate,
      'bitrate': quality.recorderBitrate,
    });
  }

  static Future<void> pauseRecording() {
    return _channel.invokeMethod<void>('pauseRecording');
  }

  static Future<void> resumeRecording() {
    return _channel.invokeMethod<void>('resumeRecording');
  }

  static Future<Map<String, dynamic>> prepareStop() async {
    final result = await _channel.invokeMethod<dynamic>('prepareStop');
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<Map<String, dynamic>> finalizeStop() async {
    final result = await _channel.invokeMethod<dynamic>('finalizeStop');
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<void> discardCurrent() {
    return _channel.invokeMethod<void>('discardCurrent');
  }

  static Future<void> cleanupFile(String path) {
    return _channel.invokeMethod<void>('cleanupFile', {'path': path});
  }

  static Future<Map<String, dynamic>> saveFileToMediaStore({
    required String sourcePath,
    required String desiredBaseName,
    required String extension,
    required String mimeType,
  }) async {
    final result = await _channel
        .invokeMethod<dynamic>('saveFileToMediaStore', {
          'sourcePath': sourcePath,
          'desiredBaseName': desiredBaseName,
          'extension': extension,
          'mimeType': mimeType,
        });
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<List<RecordingEntry>> listRecordings() async {
    final raw = await _channel.invokeMethod<dynamic>('listRecordings');
    final list = List<Map<dynamic, dynamic>>.from(raw as List);
    return list
        .map(
          (item) => RecordingEntry(
            id: (item['id'] as num).toInt(),
            displayName: item['displayName'] as String,
            uri: item['uri'] as String,
            durationMs: (item['durationMs'] as num?)?.toInt() ?? 0,
            dateAddedMillis: (item['dateAddedMillis'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
  }

  static Future<void> renameRecording({
    required int id,
    required String desiredBaseName,
  }) {
    return _channel.invokeMethod<void>('renameRecording', {
      'id': id,
      'desiredBaseName': desiredBaseName,
    });
  }

  static Future<void> deleteRecordings(List<int> ids) {
    return _channel.invokeMethod<void>('deleteRecordings', {'ids': ids});
  }
}

class DkAudioRecorderApp extends StatefulWidget {
  const DkAudioRecorderApp({super.key, required this.initialSettings});

  final AppSettings initialSettings;

  @override
  State<DkAudioRecorderApp> createState() => _DkAudioRecorderAppState();
}

class _DkAudioRecorderAppState extends State<DkAudioRecorderApp> {
  late AppSettings _settings;

  @override
  void initState() {
    super.initState();
    _settings = widget.initialSettings;
  }

  Future<void> _updateSettings(AppSettings next) async {
    setState(() {
      _settings = next;
    });
    await AppSettingsStore.save(next);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'DK Audio Recorder',
      theme: buildThemeData(_settings.themePreset),
      home: HomeScreen(settings: _settings, onSettingsChanged: _updateSettings),
    );
  }
}

ThemeData buildThemeData(ThemePreset preset) {
  final ColorScheme colorScheme;
  final Brightness brightness;

  switch (preset) {
    case ThemePreset.light:
      colorScheme = ColorScheme.fromSeed(seedColor: Colors.red);
      brightness = Brightness.light;
    case ThemePreset.dark:
      colorScheme = ColorScheme.fromSeed(
        seedColor: Colors.blueGrey,
        brightness: Brightness.dark,
      );
      brightness = Brightness.dark;
    case ThemePreset.ocean:
      colorScheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF0077B6),
        brightness: Brightness.light,
      );
      brightness = Brightness.light;
    case ThemePreset.forestGreen:
      colorScheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF2D6A4F),
        brightness: Brightness.light,
      );
      brightness = Brightness.light;
  }

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colorScheme,
  );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.settings,
    required this.onSettingsChanged,
  });

  final AppSettings settings;
  final Future<void> Function(AppSettings) onSettingsChanged;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;
  final ValueNotifier<int> _recordingsRefresh = ValueNotifier<int>(0);

  void _notifyRecordingsChanged() {
    _recordingsRefresh.value = _recordingsRefresh.value + 1;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('DK Audio Recorder')),
      body: IndexedStack(
        index: _index,
        children: [
          RecordTab(
            settings: widget.settings,
            onRecordingSaved: _notifyRecordingsChanged,
          ),
          RecordingsTab(refreshListenable: _recordingsRefresh),
          SettingsTab(
            settings: widget.settings,
            onSettingsChanged: widget.onSettingsChanged,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.mic), label: 'Record'),
          NavigationDestination(
            icon: Icon(Icons.library_music),
            label: 'Recordings',
          ),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
        onDestinationSelected: (value) {
          setState(() {
            _index = value;
          });
        },
      ),
    );
  }
}

class RecordTab extends StatefulWidget {
  const RecordTab({
    super.key,
    required this.settings,
    required this.onRecordingSaved,
  });

  final AppSettings settings;
  final VoidCallback onRecordingSaved;

  @override
  State<RecordTab> createState() => _RecordTabState();
}

class _RecordTabState extends State<RecordTab> with WidgetsBindingObserver {
  RecorderUiState _state = RecorderUiState.idle;
  Duration _elapsed = Duration.zero;
  Timer? _timer;
  bool _saving = false;
  final TextEditingController _saveNameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncState();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _saveNameController.dispose();
    super.dispose();
  }

  Future<void> _syncState() async {
    try {
      final data = await AndroidAudioBridge.getState();
      final stateValue = data['state'] as String? ?? 'idle';
      final elapsedMs = (data['elapsedMs'] as num?)?.toInt() ?? 0;
      setState(() {
        _state = _stateFromPlatform(stateValue);
        _elapsed = Duration(milliseconds: elapsedMs);
      });
      _configureTimer();
    } on PlatformException {
      if (!mounted) return;
      await _showPersistentError(
        title: 'Recorder Error',
        message: 'Could not sync recorder state.',
      );
    }
  }

  RecorderUiState _stateFromPlatform(String value) {
    switch (value) {
      case 'recording':
        return RecorderUiState.recording;
      case 'paused':
        return RecorderUiState.paused;
      default:
        return RecorderUiState.idle;
    }
  }

  void _configureTimer() {
    _timer?.cancel();
    if (_state != RecorderUiState.recording) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _state != RecorderUiState.recording) return;
      setState(() {
        _elapsed = _elapsed + const Duration(seconds: 1);
      });
    });
  }

  Future<void> _showPersistentError({
    required String title,
    required String message,
  }) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(child: SelectableText(message)),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: message));
              },
              child: const Text('Copy'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Dismiss'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _handleRecordPressed() async {
    if (_saving) return;
    if (_state == RecorderUiState.idle) {
      await Permission.notification.request();
      final micStatus = await Permission.microphone.request();
      if (!micStatus.isGranted) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Microphone permission is required.')),
        );
        return;
      }
      try {
        await AndroidAudioBridge.startRecording(
          quality: qualityConfig(widget.settings.quality),
        );
        setState(() {
          _state = RecorderUiState.recording;
          _elapsed = Duration.zero;
        });
        _configureTimer();
      } on PlatformException catch (error) {
        if (!mounted) return;
        await _showPersistentError(
          title: 'Start Recording Failed',
          message: error.message ?? error.code,
        );
      }
      return;
    }
    if (_state == RecorderUiState.recording) {
      await _handlePausePressed();
      return;
    }
    if (_state == RecorderUiState.paused) {
      try {
        await AndroidAudioBridge.resumeRecording();
        setState(() {
          _state = RecorderUiState.recording;
        });
        _configureTimer();
      } on PlatformException catch (error) {
        if (!mounted) return;
        await _showPersistentError(
          title: 'Resume Recording Failed',
          message: error.message ?? error.code,
        );
      }
    }
  }

  Future<void> _handlePausePressed() async {
    if (_saving || _state != RecorderUiState.recording) return;
    try {
      await AndroidAudioBridge.pauseRecording();
      setState(() {
        _state = RecorderUiState.paused;
      });
      _configureTimer();
    } on PlatformException catch (error) {
      if (!mounted) return;
      await _showPersistentError(
        title: 'Pause Recording Failed',
        message: error.message ?? error.code,
      );
    }
  }

  Future<void> _handleStopPressed() async {
    if (_saving || _state == RecorderUiState.idle) return;
    try {
      final data = await AndroidAudioBridge.prepareStop();
      final elapsedMs =
          (data['elapsedMs'] as num?)?.toInt() ?? _elapsed.inMilliseconds;
      setState(() {
        _state = RecorderUiState.paused;
        _elapsed = Duration(milliseconds: elapsedMs);
      });
      _configureTimer();
    } on PlatformException catch (error) {
      if (!mounted) return;
      await _showPersistentError(
        title: 'Prepare Save Failed',
        message: error.message ?? error.code,
      );
      return;
    }

    if (!mounted) return;
    final action = await _showSaveDialog();
    switch (action) {
      case _SaveAction.cancel:
      case null:
        return;
      case _SaveAction.delete:
        await _discardCurrent();
        return;
      case _SaveAction.save:
        await _saveCurrentRecording(_saveNameController.text);
    }
  }

  Future<_SaveAction?> _showSaveDialog() async {
    _saveNameController.text = '';
    return showDialog<_SaveAction>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Text('Save recording'),
          content: TextField(
            controller: _saveNameController,
            decoration: const InputDecoration(
              labelText: 'Filename (without extension)',
            ),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(_SaveAction.delete),
              child: const Text('Delete'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(_SaveAction.cancel),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(_SaveAction.save),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _discardCurrent() async {
    try {
      await AndroidAudioBridge.discardCurrent();
      setState(() {
        _state = RecorderUiState.idle;
        _elapsed = Duration.zero;
      });
      _configureTimer();
    } on PlatformException catch (error) {
      if (!mounted) return;
      await _showPersistentError(
        title: 'Discard Failed',
        message: error.message ?? error.code,
      );
    }
  }

  Future<void> _saveCurrentRecording(String rawName) async {
    setState(() {
      _saving = true;
    });

    final desiredBaseName = _buildDefaultedName(rawName);
    var outputFormat = widget.settings.format;
    var extension = outputFormat.name;
    var mimeType = outputFormat == RecordingFormat.mp3
        ? 'audio/mpeg'
        : 'audio/wav';
    String? fallbackNotice;

    String? sourcePath;
    String? convertedPath;

    try {
      final stopData = await AndroidAudioBridge.finalizeStop();
      sourcePath = stopData['tempPath'] as String;
      convertedPath = sourcePath.replaceFirst(
        RegExp(r'\.[^.]+$'),
        '_final.$extension',
      );
      try {
        await _runConversionWithFallback(
          inputPath: sourcePath,
          outputPath: convertedPath,
          quality: qualityConfig(widget.settings.quality),
          format: outputFormat,
        );
      } catch (error) {
        if (outputFormat != RecordingFormat.mp3 ||
            !_isMp3EncoderUnavailable(error.toString())) {
          rethrow;
        }

        try {
          await AndroidAudioBridge.cleanupFile(convertedPath);
        } catch (_) {}

        outputFormat = RecordingFormat.wav;
        extension = outputFormat.name;
        mimeType = 'audio/wav';
        convertedPath = sourcePath.replaceFirst(
          RegExp(r'\.[^.]+$'),
          '_final.$extension',
        );
        await _runConversionWithFallback(
          inputPath: sourcePath,
          outputPath: convertedPath,
          quality: qualityConfig(widget.settings.quality),
          format: outputFormat,
        );
        fallbackNotice =
            'MP3 encoder is unavailable in this FFmpeg build. Saved as WAV instead.';
      }

      final saveResult = await AndroidAudioBridge.saveFileToMediaStore(
        sourcePath: convertedPath,
        desiredBaseName: desiredBaseName,
        extension: extension,
        mimeType: mimeType,
      );

      await AndroidAudioBridge.cleanupFile(sourcePath);
      await AndroidAudioBridge.cleanupFile(convertedPath);
      final savedName =
          saveResult['displayName'] as String? ?? '$desiredBaseName.$extension';

      if (!mounted) return;
      setState(() {
        _state = RecorderUiState.idle;
        _elapsed = Duration.zero;
      });
      _configureTimer();
      widget.onRecordingSaved();
      if (fallbackNotice != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(fallbackNotice)));
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Saved: $savedName')));
    } catch (error) {
      if (sourcePath != null) {
        try {
          await AndroidAudioBridge.cleanupFile(sourcePath);
        } catch (_) {}
      }
      if (convertedPath != null) {
        try {
          await AndroidAudioBridge.cleanupFile(convertedPath);
        } catch (_) {}
      }
      try {
        await AndroidAudioBridge.discardCurrent();
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _state = RecorderUiState.idle;
        _elapsed = Duration.zero;
      });
      _configureTimer();
      await _showPersistentError(
        title: 'Save Failed',
        message: error.toString(),
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  bool _isMp3EncoderUnavailable(String error) {
    final message = error.toLowerCase();
    return message.contains("unknown encoder 'libmp3lame'") &&
        message.contains("unknown encoder 'libshine'") &&
        message.contains("unknown encoder 'mp3'");
  }

  Future<void> _runConversionWithFallback({
    required String inputPath,
    required String outputPath,
    required QualityConfig quality,
    required RecordingFormat format,
  }) async {
    final encoders = format == RecordingFormat.mp3
        ? const ['libmp3lame', 'libshine', 'mp3']
        : const <String?>[null];
    final failures = <String>[];

    for (final encoder in encoders) {
      final args = _buildFfmpegArgs(
        inputPath: inputPath,
        outputPath: outputPath,
        quality: quality,
        format: format,
        mp3Encoder: encoder,
      );

      final session = await FFmpegKit.executeWithArguments(args);
      final returnCode = await session.getReturnCode();
      if (ReturnCode.isSuccess(returnCode)) {
        return;
      }

      final output = await session.getOutput();
      final details = (output == null || output.trim().isEmpty)
          ? 'No FFmpeg output.'
          : output;
      final label = encoder ?? 'default';
      failures.add('Encoder $label failed:\n$details');

      try {
        await AndroidAudioBridge.cleanupFile(outputPath);
      } catch (_) {}
    }

    throw Exception('Audio conversion failed.\n\n${failures.join('\n\n')}');
  }

  List<String> _buildFfmpegArgs({
    required String inputPath,
    required String outputPath,
    required QualityConfig quality,
    required RecordingFormat format,
    String? mp3Encoder,
  }) {
    if (format == RecordingFormat.wav) {
      return [
        '-y',
        '-i',
        inputPath,
        '-acodec',
        'pcm_s16le',
        '-ar',
        '${quality.sampleRate}',
        '-ac',
        '1',
        outputPath,
      ];
    }
    return [
      '-y',
      '-i',
      inputPath,
      '-codec:a',
      mp3Encoder ?? 'libmp3lame',
      '-b:a',
      '${quality.mp3BitrateKbps}k',
      outputPath,
    ];
  }

  String _buildDefaultedName(String rawName) {
    final sanitized = sanitizeBaseFilename(rawName);
    if (sanitized.isNotEmpty) return sanitized;
    return 'Recording_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}';
  }

  @override
  Widget build(BuildContext context) {
    final isRecording = _state == RecorderUiState.recording;
    final isPaused = _state == RecorderUiState.paused;
    final recordLabel = _state == RecorderUiState.paused
        ? 'Resume'
        : (isRecording ? 'Pause' : 'Record');

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            formatDuration(_elapsed),
            style: Theme.of(context).textTheme.displaySmall,
          ),
          const SizedBox(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: isRecording && !_saving ? _handlePausePressed : null,
                icon: const Icon(Icons.pause),
                label: const Text('Pause'),
              ),
              const SizedBox(width: 24),
              SizedBox(
                width: 120,
                height: 120,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    shape: const CircleBorder(),
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: !_saving ? _handleRecordPressed : null,
                  child: Text(recordLabel),
                ),
              ),
              const SizedBox(width: 24),
              FilledButton.icon(
                onPressed: (_state != RecorderUiState.idle && !_saving)
                    ? _handleStopPressed
                    : null,
                icon: const Icon(Icons.stop),
                label: const Text('Stop'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_saving) const CircularProgressIndicator(),
          if (isPaused)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Paused - tap Resume or Stop'),
            ),
        ],
      ),
    );
  }
}

enum _SaveAction { save, cancel, delete }

class RecordingsTab extends StatefulWidget {
  const RecordingsTab({super.key, required this.refreshListenable});

  final ValueListenable<int> refreshListenable;

  @override
  State<RecordingsTab> createState() => _RecordingsTabState();
}

class _RecordingsTabState extends State<RecordingsTab> {
  final AudioPlayer _player = AudioPlayer();
  final Set<int> _selectedIds = <int>{};
  List<RecordingEntry> _items = const [];
  bool _loading = true;
  int? _playingId;
  late final StreamSubscription<PlayerState> _playerStateSubscription;
  bool _resettingAfterCompletion = false;

  @override
  void initState() {
    super.initState();
    _playerStateSubscription = _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _handlePlaybackCompleted();
      }
    });
    widget.refreshListenable.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.refreshListenable.removeListener(_load);
    _playerStateSubscription.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
    });
    try {
      final items = await AndroidAudioBridge.listRecordings();
      if (!mounted) return;
      setState(() {
        _items = items;
        _selectedIds.removeWhere((id) => !_items.any((e) => e.id == id));
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to load recordings: ${error.message ?? error.code}',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _togglePlay(RecordingEntry item) async {
    if (_playingId == item.id && _player.playing) {
      await _player.pause();
      return;
    }

    if (_playingId != item.id) {
      await _player.setAudioSource(AudioSource.uri(Uri.parse(item.uri)));
      setState(() {
        _playingId = item.id;
      });
    }
    await _player.play();
  }

  Future<void> _restartPlayback() async {
    if (_playingId == null) return;
    await _player.seek(Duration.zero);
    await _player.play();
  }

  Future<void> _stopPlayback() async {
    await _player.pause();
    await _player.seek(Duration.zero);
  }

  Future<void> _handlePlaybackCompleted() async {
    if (_resettingAfterCompletion) return;
    _resettingAfterCompletion = true;
    try {
      await _stopPlayback();
    } finally {
      _resettingAfterCompletion = false;
    }
  }

  Future<void> _confirmDeleteSelected() async {
    if (_selectedIds.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete recordings'),
          content: Text('Delete ${_selectedIds.length} selected recording(s)?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;
    try {
      await AndroidAudioBridge.deleteRecordings(_selectedIds.toList());
      await _stopPlayback();
      setState(() {
        _selectedIds.clear();
      });
      await _load();
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Delete failed: ${error.message ?? error.code}'),
        ),
      );
    }
  }

  Future<void> _rename(RecordingEntry item) async {
    final controller = TextEditingController(text: item.baseName);
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Rename recording'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Filename (without extension)',
            ),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: const Text('Rename'),
            ),
          ],
        );
      },
    );

    final desired = sanitizeBaseFilename(result ?? '');
    if (desired.isEmpty) return;
    try {
      await AndroidAudioBridge.renameRecording(
        id: item.id,
        desiredBaseName: desired,
      );
      await _load();
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Rename failed: ${error.message ?? error.code}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_items.isEmpty) return const Center(child: Text('No recordings yet'));

    return Column(
      children: [
        if (_selectedIds.isNotEmpty)
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.secondaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Text('${_selectedIds.length} selected'),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _confirmDeleteSelected,
                  icon: const Icon(Icons.delete),
                  label: const Text('Delete selected'),
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: _items.length,
            itemBuilder: (context, index) {
              final item = _items[index];
              final selected = _selectedIds.contains(item.id);
              return ListTile(
                leading: Checkbox(
                  value: selected,
                  onChanged: (value) {
                    setState(() {
                      if (value == true) {
                        _selectedIds.add(item.id);
                      } else {
                        _selectedIds.remove(item.id);
                      }
                    });
                  },
                ),
                title: Text(item.displayName),
                subtitle: Text(
                  '${formatDuration(Duration(milliseconds: item.durationMs))} • ${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.fromMillisecondsSinceEpoch(item.dateAddedMillis))}',
                ),
                onTap: () => _togglePlay(item),
                trailing: IconButton(
                  onPressed: () => _rename(item),
                  icon: const Icon(Icons.edit),
                ),
              );
            },
          ),
        ),
        _buildPlayerControls(),
      ],
    );
  }

  Widget _buildPlayerControls() {
    if (_playingId == null) return const SizedBox.shrink();
    final current = _items.firstWhereOrNull((item) => item.id == _playingId);
    if (current == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            current.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          StreamBuilder<Duration?>(
            stream: _player.durationStream,
            builder: (context, durationSnapshot) {
              final duration = durationSnapshot.data ?? Duration.zero;
              return StreamBuilder<Duration>(
                stream: _player.positionStream,
                builder: (context, positionSnapshot) {
                  final position = positionSnapshot.data ?? Duration.zero;
                  final maxMs = duration.inMilliseconds == 0
                      ? 1
                      : duration.inMilliseconds;
                  final value = position.inMilliseconds
                      .clamp(0, maxMs)
                      .toDouble();
                  return Column(
                    children: [
                      Slider(
                        value: value,
                        max: maxMs.toDouble(),
                        onChanged: (newValue) {
                          _player.seek(
                            Duration(milliseconds: newValue.toInt()),
                          );
                        },
                      ),
                      Row(
                        children: [
                          Text(formatDuration(position)),
                          const Spacer(),
                          Text(formatDuration(duration)),
                        ],
                      ),
                    ],
                  );
                },
              );
            },
          ),
          Row(
            children: [
              StreamBuilder<bool>(
                stream: _player.playingStream,
                builder: (context, snapshot) {
                  final isPlaying = snapshot.data ?? false;
                  return FilledButton.icon(
                    onPressed: () {
                      if (isPlaying) {
                        _player.pause();
                      } else {
                        _player.play();
                      }
                    },
                    icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
                    label: Text(isPlaying ? 'Pause' : 'Play'),
                  );
                },
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _restartPlayback,
                icon: const Icon(Icons.restart_alt),
                label: const Text('Restart'),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _stopPlayback,
                icon: const Icon(Icons.stop),
                label: const Text('Stop'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class SettingsTab extends StatelessWidget {
  const SettingsTab({
    super.key,
    required this.settings,
    required this.onSettingsChanged,
  });

  final AppSettings settings;
  final Future<void> Function(AppSettings) onSettingsChanged;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<RecordingQuality>(
          value: settings.quality,
          decoration: const InputDecoration(labelText: 'Recording quality'),
          items: const [
            DropdownMenuItem(value: RecordingQuality.low, child: Text('Low')),
            DropdownMenuItem(
              value: RecordingQuality.medium,
              child: Text('Medium'),
            ),
            DropdownMenuItem(value: RecordingQuality.high, child: Text('High')),
          ],
          onChanged: (value) {
            if (value != null) {
              onSettingsChanged(settings.copyWith(quality: value));
            }
          },
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<RecordingFormat>(
          value: settings.format,
          decoration: const InputDecoration(labelText: 'Format'),
          items: const [
            DropdownMenuItem(value: RecordingFormat.mp3, child: Text('.mp3')),
            DropdownMenuItem(value: RecordingFormat.wav, child: Text('.wav')),
          ],
          onChanged: (value) {
            if (value != null) {
              onSettingsChanged(settings.copyWith(format: value));
            }
          },
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<ThemePreset>(
          value: settings.themePreset,
          decoration: const InputDecoration(labelText: 'Theme preset'),
          items: const [
            DropdownMenuItem(value: ThemePreset.light, child: Text('Light')),
            DropdownMenuItem(value: ThemePreset.dark, child: Text('Dark')),
            DropdownMenuItem(value: ThemePreset.ocean, child: Text('Ocean')),
            DropdownMenuItem(
              value: ThemePreset.forestGreen,
              child: Text('Forest Green'),
            ),
          ],
          onChanged: (value) {
            if (value != null) {
              onSettingsChanged(settings.copyWith(themePreset: value));
            }
          },
        ),
      ],
    );
  }
}

String sanitizeBaseFilename(String input) {
  final normalized = input.trim().replaceAll(
    RegExp(r'[<>:"/\\|?*\x00-\x1F]'),
    '_',
  );
  final compact = normalized.replaceAll(RegExp(r'\s+'), ' ');
  return compact.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
}

String formatDuration(Duration value) {
  final totalSeconds = value.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}

extension FirstWhereOrNullExtension<T> on List<T> {
  T? firstWhereOrNull(bool Function(T value) test) {
    for (final item in this) {
      if (test(item)) return item;
    }
    return null;
  }
}
