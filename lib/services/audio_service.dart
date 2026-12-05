import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import '../l10n/app_strings.dart';

class AudioService {
  static const MethodChannel _recordingChannel = MethodChannel('com.herz.notulensi/recording');
  final AudioRecorder _recorder = AudioRecorder();
  String? _currentPath;
  DateTime? _startTime;

  AudioRecorder get recorder => _recorder;
  String? get currentPath => _currentPath;

  Future<bool> checkAndRequestPermission() async {
    final status = await Permission.microphone.request();
    return status.isGranted;
  }

  Future<String> startRecording({int sampleRate = 16000}) async {
    final hasPermission = await checkAndRequestPermission();
    if (!hasPermission) {
      throw Exception(AppStrings.current.micPermissionDenied);
    }

    final dir = await getApplicationDocumentsDirectory();
    final recordingsDir = Directory(p.join(dir.path, 'recordings'));
    if (!await recordingsDir.exists()) {
      await recordingsDir.create(recursive: true);
    }

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final filePath = p.join(recordingsDir.path, 'meeting_$timestamp.m4a');
    _currentPath = filePath;
    _startTime = DateTime.now();

    // AAC-LC .m4a (32 kbps @ 16kHz atau 64 kbps @ 44.1kHz): gunakan MediaRecorder murni (stabil di semua OEM)
    final bitRate = sampleRate >= 44100 ? 64000 : 32000;
    final config = RecordConfig(
      encoder: AudioEncoder.aacLc,
      bitRate: bitRate,
      sampleRate: sampleRate,
      numChannels: 1,
    );

    await _recorder.start(config, path: filePath);

    // Keep screen awake & start Android Foreground Service with WakeLock
    try {
      final tr = AppStrings.current;
      await _recordingChannel.invokeMethod('startRecordingService', {
        'title': tr.notifTitle,
        'text': tr.notifText,
        'channelName': tr.notifChannelName,
      });
    } catch (_) {}

    return filePath;
  }

  Future<void> pause() async {
    if (await _recorder.isRecording()) {
      await _recorder.pause();
    }
  }

  Future<void> resume() async {
    if (await _recorder.isPaused()) {
      await _recorder.resume();
    }
  }

  Future<void> ensureKeepAwake() async {
    try {
      final tr = AppStrings.current;
      await _recordingChannel.invokeMethod('startRecordingService', {
        'title': tr.notifTitle,
        'text': tr.notifText,
        'channelName': tr.notifChannelName,
      });
    } catch (_) {}
  }

  Future<void> releaseKeepAwake() async {
    try {
      await _recordingChannel.invokeMethod('stopRecordingService');
    } catch (_) {}
  }

  Future<String?> stop({bool releaseService = true}) async {
    if (releaseService) {
      await releaseKeepAwake();
    }

    try {
      final isRec = await _recorder.isRecording();
      final isPsd = await _recorder.isPaused();
      if (isRec || isPsd) {
        final path = await _recorder.stop().timeout(
          const Duration(seconds: 5),
          onTimeout: () => _currentPath,
        );
        if (path != null && path.isNotEmpty) {
          _currentPath = path;
        }
      }
    } catch (e) {
      // In case native recorder was already stopped, preserve _currentPath
    }

    return _currentPath;
  }

  Future<bool> isRecording() async {
    return await _recorder.isRecording();
  }

  Future<bool> isPaused() async {
    return await _recorder.isPaused();
  }

  Stream<Amplitude> get amplitudeStream {
    return _recorder.onAmplitudeChanged(const Duration(milliseconds: 100));
  }

  void dispose() {
    try {
      _recordingChannel.invokeMethod('stopRecordingService');
    } catch (_) {}
    _recorder.dispose();
  }
}
