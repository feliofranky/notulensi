import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../l10n/app_strings.dart';
import '../models/meeting_note.dart';
import 'storage_service.dart';

class _GeminiApiException implements Exception {
  final int statusCode;
  final String apiStatus;
  final String message;

  _GeminiApiException({
    required this.statusCode,
    required this.apiStatus,
    required this.message,
  });

  bool get isInvalidKey {
    final lower = message.toLowerCase();
    return statusCode == 401 ||
        statusCode == 403 ||
        (statusCode == 400 && (lower.contains('api key') || lower.contains('api_key')));
  }

  bool get isQuotaOrRateLimit {
    final lower = message.toLowerCase();
    return statusCode == 429 ||
        apiStatus == 'RESOURCE_EXHAUSTED' ||
        lower.contains('exceeded your current quota') ||
        lower.contains('quota exceeded') ||
        lower.contains('rate limit') ||
        lower.contains('resource_exhausted');
  }

  bool get isRetryableWithFallback {
    final lower = message.toLowerCase();
    return isQuotaOrRateLimit ||
        statusCode == 503 ||
        statusCode == 500 ||
        statusCode == 504 ||
        statusCode == 404 ||
        lower.contains('high demand') ||
        lower.contains('no longer available') ||
        lower.contains('temporarily unavailable') ||
        lower.contains('overloaded') ||
        lower.contains('deadline exceeded') ||
        lower.contains('timeout');
  }

  @override
  String toString() => 'HTTP $statusCode ($apiStatus): $message';
}

class _UploadedFileInfo {
  final String name;
  final String uri;
  final String mimeType;

  _UploadedFileInfo({
    required this.name,
    required this.uri,
    required this.mimeType,
  });
}

class GeminiService {
  static const String _baseUrl = 'https://generativelanguage.googleapis.com/v1beta/models';
  static const String _filesUploadUrl = 'https://generativelanguage.googleapis.com/upload/v1beta/files';
  static const String _filesApiUrl = 'https://generativelanguage.googleapis.com/v1beta';
  static const MethodChannel _filesChannel = MethodChannel('com.herz.notulensi/files');

  /// Rantai model auto-fallback berdasarkan kuota Free Tier terbesar & kestabilan terbaru
  static const List<String> fallbackModels = [
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
    'gemini-4-hydrogen',
    'gemini-3.8-flash',
    'gemini-3.6-flash',
  ];

  static const int _inlineThresholdBytes = 8 * 1024 * 1024; // >8 MB pakai Resumable Files API
  static const int _wavCompressThresholdBytes = 15 * 1024 * 1024; // >15 MB WAV dikompresi ke M4A
  static const int _chunkThresholdSeconds = 50 * 60; // >50 menit dipecah otomatis
  static const int _chunkSegmentSeconds = 45 * 60; // 45 menit/bagian (~86K token, aman di bawah 250K TPM)
  static const int _largeWavThresholdBytes = 90 * 1024 * 1024;

  /// Cache status 429 sementara per pasangan (API Key + Model) agar fallback langsung loncat ke jalur sehat
  static final Map<String, DateTime> _quotaCooldowns = {};

  static void clearQuotaCooldowns() {
    _quotaCooldowns.clear();
  }

  static String _cooldownKey(String apiKey, String model) => '$apiKey::$model';

  static bool _isInCooldown(String apiKey, String model) {
    final key = _cooldownKey(apiKey, model);
    final until = _quotaCooldowns[key];
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _quotaCooldowns.remove(key);
      return false;
    }
    return true;
  }

  static void _markCooldown(String apiKey, String model, String rawError) {
    final parsed = _extractRetryDuration(rawError);
    Duration cooldown;
    if (parsed != null && parsed.inSeconds > 0 && parsed.inMinutes < 5) {
      // Limit RPM/TPM sementara: cooldown sesuai durasi tunggu (minimal 45 detik)
      cooldown = parsed.inSeconds < 45 ? const Duration(seconds: 45) : parsed;
    } else {
      // Kuota harian (RPD) habis: skip selama 15 menit pada sesi ini
      cooldown = const Duration(minutes: 15);
    }
    _quotaCooldowns[_cooldownKey(apiKey, model)] = DateTime.now().add(cooldown);
  }

  static Duration? _extractRetryDuration(String raw) {
    final match = RegExp(r'retry in\s+([0-9hms\.]+)', caseSensitive: false).firstMatch(raw);
    if (match == null) return null;
    final token = match.group(1) ?? '';
    final hMatch = RegExp(r'(\d+)h').firstMatch(token);
    final mMatch = RegExp(r'(\d+)m').firstMatch(token);
    final sMatch = RegExp(r'(\d+(?:\.\d+)?)s').firstMatch(token);
    final hours = int.tryParse(hMatch?.group(1) ?? '0') ?? 0;
    final mins = int.tryParse(mMatch?.group(1) ?? '0') ?? 0;
    final secs = double.tryParse(sMatch?.group(1) ?? '0')?.round() ?? 0;
    final dur = Duration(hours: hours, minutes: mins, seconds: secs);
    return dur.inSeconds > 0 ? dur : null;
  }

  /// Uji keabsahan API Key dengan endpoint ringan /models (0 token)
  static Future<bool> testApiKey(String apiKey) async {
    final tr = AppStrings.current;
    final cleanKey = apiKey.replaceAll(RegExp(r'\s+'), '').trim();
    if (cleanKey.isEmpty) {
      throw Exception(tr.aiErrEmptyKey);
    }
    if (cleanKey.contains('•')) {
      throw Exception(tr.aiErrCorruptKey);
    }

    final url = Uri.parse('$_baseUrl?key=$cleanKey');
    http.Response response;
    try {
      response = await http.get(url).timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw Exception(tr.aiErrTimeout),
      );
    } on SocketException {
      throw Exception(tr.aiErrNoInternet);
    }

    if (response.statusCode == 200) {
      return true;
    } else if (response.statusCode == 400 || response.statusCode == 401) {
      throw Exception(tr.aiErrInvalidKey);
    } else if (response.statusCode == 403) {
      throw Exception(tr.aiErrForbidden);
    } else if (response.statusCode == 429 || response.statusCode == 503) {
      throw Exception(tr.aiErrServerBusy(response.statusCode));
    } else {
      String errorMsg = tr.aiHttpError(response.statusCode);
      try {
        final errJson = jsonDecode(response.body);
        if (errJson['error']?['message'] != null) {
          errorMsg = errJson['error']['message'];
        }
      } catch (_) {}
      throw Exception(_sanitizeError(errorMsg));
    }
  }

  /// Proses audio rapat (mendukung rekaman singkat hingga 10+ jam) dengan Multi-API Key & Auto-Fallback
  static Future<MeetingNote> processMeetingAudio({
    required String audioPath,
    required int durationSeconds,
    required List<String> apiKeys,
    void Function(String status)? onProgress,
    String? existingId,
    DateTime? existingDate,
  }) async {
    final tr = AppStrings.current;
    final aiLanguage = await StorageService.getAiLanguage();

    final cleanKeys = apiKeys
        .map((k) => k.replaceAll(RegExp(r'\s+'), '').trim())
        .where((k) => k.isNotEmpty && !k.contains('•'))
        .toList();

    if (cleanKeys.isEmpty) {
      throw Exception(tr.aiNoKeyConfigured);
    }

    final file = File(audioPath);
    if (!await file.exists()) {
      throw Exception(tr.aiAudioMissing);
    }

    onProgress?.call(tr.aiProgChecking);
    int effectiveDuration = durationSeconds;
    if (effectiveDuration <= 0) {
      effectiveDuration = await _probeAudioDurationSeconds(audioPath);
    }
    final originalSize = await file.length();

    // Kompresi otomatis WAV >15 MB ke M4A (AAC-LC) dengan pengaman Atomic Swap:
    // WAV asli tidak dihapus di sini; baru dihapus oleh pemanggil setelah notulensi sukses tersimpan.
    String workingAudioPath = audioPath;
    String? createdCompressedM4a;
    if (audioPath.toLowerCase().endsWith('.wav') && originalSize > _wavCompressThresholdBytes) {
      onProgress?.call(tr.aiProgCompressing);
      try {
        final compressedOutPath = p.join(
          p.dirname(audioPath),
          '${p.basenameWithoutExtension(audioPath)}_opt_${DateTime.now().millisecondsSinceEpoch}.m4a',
        );
        final compressedPath = await _filesChannel.invokeMethod<String>(
          'compressWavToM4a',
          {'wavPath': audioPath, 'outPath': compressedOutPath},
        );
        if (compressedPath != null && compressedPath.isNotEmpty && File(compressedPath).existsSync()) {
          workingAudioPath = compressedPath;
          createdCompressedM4a = compressedPath;
        }
      } catch (_) {
        workingAudioPath = audioPath;
        createdCompressedM4a = null;
      }
    }

    final workingSize = await File(workingAudioPath).length();

    // Tentukan apakah perlu pemecahan audio otomatis (rapat panjang >50 menit / WAV >90 MB)
    // atau remux bersih M4A (menghapus CSD-0 stray sample & atom co64 dari MediaRecorder Xiaomi)
    final needsSplit = effectiveDuration > _chunkThresholdSeconds || workingSize > _largeWavThresholdBytes;
    final lowerWorking = workingAudioPath.toLowerCase();
    final needsRemuxM4a = (lowerWorking.endsWith('.m4a') || lowerWorking.endsWith('.mp4')) && createdCompressedM4a == null;
    List<String> chunkPaths = [workingAudioPath];
    Directory? tempChunkDir;

    if (needsSplit || needsRemuxM4a) {
      onProgress?.call(needsSplit ? tr.aiProgSplitting : tr.aiProgContainer);
      try {
        final tempRoot = await getTemporaryDirectory();
        tempChunkDir = Directory(p.join(tempRoot.path, 'herznote_chunks_${DateTime.now().millisecondsSinceEpoch}'));
        if (!await tempChunkDir.exists()) {
          await tempChunkDir.create(recursive: true);
        }
        final result = await _filesChannel.invokeMethod<List<dynamic>>(
          'splitAudio',
          {
            'path': workingAudioPath,
            'segmentSeconds': _chunkSegmentSeconds,
            'outputDir': tempChunkDir.path,
            'forceRemux': needsRemuxM4a,
          },
        );
        if (result != null && result.isNotEmpty) {
          chunkPaths = result.map((e) => e.toString()).where((pStr) => File(pStr).existsSync()).toList();
        }
      } catch (_) {
        chunkPaths = [workingAudioPath];
      }
      if (chunkPaths.isEmpty) {
        chunkPaths = [workingAudioPath];
      }
    }

    try {
      if (chunkPaths.length == 1) {
        final rawText = await _executeWithFallback(
          apiKeys: cleanKeys,
          audioFilePath: chunkPaths.first,
          prompt: _buildFullMeetingPrompt(aiLanguage),
          onProgress: onProgress,
        );
        onProgress?.call(tr.aiProgFormatting);
        return _parseResult(
          rawText: rawText,
          audioPath: workingAudioPath,
          durationSeconds: effectiveDuration,
          existingId: existingId,
          existingDate: existingDate,
        );
      }

      // MODE RAPAT PANJANG (Map-Reduce per segmen 45 menit)
      final int totalParts = chunkPaths.length;
      final List<Map<String, dynamic>> partResults = [];

      for (int idx = 0; idx < totalParts; idx++) {
        final partNum = idx + 1;
        final startMin = idx * (_chunkSegmentSeconds ~/ 60);
        final endMinEst = (idx + 1) * (_chunkSegmentSeconds ~/ 60);
        final windowLabel = '${_formatMinutesLabel(startMin)} - ${_formatMinutesLabel(endMinEst)}';

        // Rotasi key awal antar segmen agar tidak menabrak limit TPM per-menit di 1 akun saja
        final rotatedKeys = _rotateKeys(cleanKeys, idx);

        final rawPart = await _executeWithFallback(
          apiKeys: rotatedKeys,
          audioFilePath: chunkPaths[idx],
          prompt: _buildChunkPrompt(partNum, totalParts, windowLabel, aiLanguage),
          progressPrefix: tr.aiPartPrefix(partNum, totalParts),
          onProgress: onProgress,
        );

        final parsedPart = _extractJsonMap(rawPart);
        if (parsedPart != null) {
          final isEmpty = parsedPart['is_empty_audio'] == true;
          if (!isEmpty) {
            parsedPart['_window'] = windowLabel;
            parsedPart['_part'] = partNum;
            partResults.add(parsedPart);
          }
        } else if (rawPart.trim().isNotEmpty) {
          partResults.add({
            '_window': windowLabel,
            '_part': partNum,
            'summary': rawPart.trim(),
            'agenda': <String>[],
            'decisions': <String>[],
            'action_items': <dynamic>[],
            'transcript': rawPart.trim(),
          });
        }

        // Jeda singkat antar segmen jika hanya ada 1 API Key agar TPM/RPM tidak padat
        if (idx < totalParts - 1 && cleanKeys.length == 1) {
          onProgress?.call(tr.aiPreparingNextPart(partNum + 1, totalParts));
          await Future.delayed(const Duration(seconds: 3));
        }
      }

      if (partResults.isEmpty) {
        throw Exception(tr.aiNoSpeechDetected);
      }

      onProgress?.call(tr.aiMergingParts(totalParts));
      final mergedRaw = await _executeWithFallback(
        apiKeys: cleanKeys,
        audioFilePath: null, // Tahap Reduce hanya teks ringan
        prompt: _buildReducePrompt(partResults, effectiveDuration, aiLanguage),
        onProgress: onProgress,
      );

      return _parseResult(
        rawText: mergedRaw,
        audioPath: workingAudioPath,
        durationSeconds: effectiveDuration,
        existingId: existingId,
        existingDate: existingDate,
      );
    } catch (e) {
      // Jika AI gagal, bersihkan file M4A hasil kompresi sementara agar WAV asli tetap utuh
      if (createdCompressedM4a != null) {
        try {
          final cf = File(createdCompressedM4a);
          if (await cf.exists()) await cf.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      // Hapus seluruh berkas potongan sementara di cache HP (berkas asli tetap aman)
      if (tempChunkDir != null) {
        try {
          if (await tempChunkDir.exists()) {
            await tempChunkDir.delete(recursive: true);
          }
        } catch (_) {}
      }
    }
  }

  static Future<int> _probeAudioDurationSeconds(String path) async {
    try {
      final dur = await _filesChannel.invokeMethod<int>('getAudioDuration', {'path': path});
      return dur ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static List<String> _rotateKeys(List<String> keys, int offset) {
    if (keys.length <= 1) return keys;
    final shift = offset % keys.length;
    if (shift == 0) return keys;
    return [...keys.sublist(shift), ...keys.sublist(0, shift)];
  }

  static String _formatMinutesLabel(int totalMinutes) {
    final h = totalMinutes ~/ 60;
    final m = totalMinutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  /// Eksekutor 2 Dimensi: mencoba seluruh model fallback pada tiap API Key secara berurutan
  static Future<String> _executeWithFallback({
    required List<String> apiKeys,
    required String? audioFilePath,
    required String prompt,
    String progressPrefix = '',
    void Function(String status)? onProgress,
  }) async {
    final tr = AppStrings.current;
    String? inlineBase64;
    String? mimeType;
    int fileLength = 0;
    bool useFilesApi = false;

    if (audioFilePath != null) {
      final f = File(audioFilePath);
      fileLength = await f.length();
      mimeType = _detectMimeType(audioFilePath);
      if (fileLength > _inlineThresholdBytes) {
        useFilesApi = true;
      } else {
        onProgress?.call(tr.aiProgPreparingUpload(progressPrefix));
        final bytes = await f.readAsBytes();
        inlineBase64 = base64Encode(bytes);
      }
    }

    // Cache fileUri per API Key selama proses ini agar pergantian model tidak mengulang upload
    final Map<String, _UploadedFileInfo> uploadedPerKey = {};

    bool sawQuotaError = false;
    bool sawInvalidKeyError = false;
    int invalidKeyCount = 0;
    String? retryDelayHint;
    String lastSafeError = tr.aiGenericProcessFail;

    // Jaring pengaman: jika SEMUA kombinasi (key + model) sedang cooldown, reset cache agar tetap bisa probe ulang
    final hasAnyReadyRoute = apiKeys.any(
      (k) => fallbackModels.any((m) => !_isInCooldown(k, m)),
    );
    if (!hasAnyReadyRoute) {
      clearQuotaCooldowns();
    }

    try {
      bool isFirstAttempt = true;
      for (int keyIdx = 0; keyIdx < apiKeys.length; keyIdx++) {
        final currentKey = apiKeys[keyIdx];
        final activeModelsForKey = fallbackModels.where((m) => !_isInCooldown(currentKey, m)).toList();
        if (activeModelsForKey.isEmpty) {
          sawQuotaError = true;
          continue; // Seluruh model di API Key ini sedang cooldown 429, langsung loncat tanpa upload!
        }

        bool keyFailedAllModels = false;

        // Upload ke Gemini Files API sekali per API Key (jika ukuran > 8 MB)
        _UploadedFileInfo? uploadedInfo;
        if (audioFilePath != null && useFilesApi) {
          if (uploadedPerKey.containsKey(currentKey)) {
            uploadedInfo = uploadedPerKey[currentKey];
          } else {
            try {
              uploadedInfo = await _uploadToFilesApi(
                filePath: audioFilePath,
                mimeType: mimeType!,
                apiKey: currentKey,
                progressPrefix: progressPrefix,
                onProgress: onProgress,
              );
              uploadedPerKey[currentKey] = uploadedInfo;
            } catch (e) {
              if (e is _GeminiApiException) {
                if (e.isInvalidKey) {
                  sawInvalidKeyError = true;
                  invalidKeyCount++;
                  lastSafeError = _sanitizeError(e.message);
                  continue; // Langsung pindah ke API Key berikutnya
                }
                if (e.isQuotaOrRateLimit) {
                  sawQuotaError = true;
                  retryDelayHint ??= _extractRetryHint(e.message);
                  for (final m in activeModelsForKey) {
                    _markCooldown(currentKey, m, e.message);
                  }
                  lastSafeError = _sanitizeError(e.message);
                  continue;
                }
                if (!e.isRetryableWithFallback) {
                  throw Exception(_sanitizeError(e.message));
                }
                lastSafeError = _sanitizeError(e.message);
                continue;
              }
              lastSafeError = _sanitizeError(e.toString());
              continue;
            }
          }
        }

        for (int modelIdx = 0; modelIdx < activeModelsForKey.length; modelIdx++) {
          final currentModel = activeModelsForKey[modelIdx];
          if (isFirstAttempt) {
            onProgress?.call(tr.aiProgAnalyzing(progressPrefix));
            isFirstAttempt = false;
          } else {
            onProgress?.call(tr.aiProgFallback(progressPrefix, keyIdx + 1, modelIdx + 1));
            await Future.delayed(const Duration(milliseconds: 300));
          }

          try {
            final text = await _callGenerateContent(
              apiKey: currentKey,
              model: currentModel,
              prompt: prompt,
              inlineBase64: inlineBase64,
              inlineMimeType: mimeType,
              uploadedFile: uploadedInfo,
            );
            return text;
          } on _GeminiApiException catch (e) {
            lastSafeError = _sanitizeError(e.message);

            if (e.isInvalidKey) {
              sawInvalidKeyError = true;
              invalidKeyCount++;
              break; // Key ini tidak valid, langsung lanjut ke API Key berikutnya
            }

            if (e.isQuotaOrRateLimit) {
              sawQuotaError = true;
              retryDelayHint ??= _extractRetryHint(e.message);
              _markCooldown(currentKey, currentModel, e.message);
            }

            if (!e.isRetryableWithFallback) {
              throw Exception(lastSafeError);
            }

            if (modelIdx == activeModelsForKey.length - 1) {
              keyFailedAllModels = true;
            }
          } catch (e) {
            final raw = e.toString();
            lastSafeError = _sanitizeError(raw);
            final lower = raw.toLowerCase();
            final isNetworkOrTimeout = lower.contains('timeout') ||
                lower.contains('socketexception') ||
                lower.contains('connection') ||
                lower.contains('deadline');

            if (!isNetworkOrTimeout) {
              throw Exception(lastSafeError);
            }
            if (modelIdx == activeModelsForKey.length - 1) {
              keyFailedAllModels = true;
            }
          }
        }

        if (keyFailedAllModels && keyIdx < apiKeys.length - 1) {
          onProgress?.call(tr.aiProgNextKey(progressPrefix, keyIdx + 1, keyIdx + 2));
        }
      }

      if (sawQuotaError) {
        throw Exception(_buildQuotaExhaustedMessage(retryDelayHint, apiKeys.length));
      }
      if (sawInvalidKeyError && invalidKeyCount >= apiKeys.length) {
        throw Exception(tr.aiAllKeysInvalid);
      }
      throw Exception(lastSafeError);
    } finally {
      // Bersihkan berkas sementara yang diunggah ke server Gemini Files API
      for (final entry in uploadedPerKey.entries) {
        _deleteRemoteFile(entry.value.name, entry.key);
      }
    }
  }

  /// Upload streaming bertahap (kelipatan 8 MB sesuai X-Goog-Upload-Chunk-Granularity) via Gemini Resumable Files API
  static Future<_UploadedFileInfo> _uploadToFilesApi({
    required String filePath,
    required String mimeType,
    required String apiKey,
    required String progressPrefix,
    void Function(String status)? onProgress,
  }) async {
    final tr = AppStrings.current;
    final file = File(filePath);
    final totalBytes = await file.length();
    final displayName = p.basename(filePath);

    onProgress?.call(tr.aiUploadingPct(progressPrefix, 0));

    // 1. Mulai sesi Resumable Upload
    final startRes = await http
        .post(
          Uri.parse('$_filesUploadUrl?key=$apiKey'),
          headers: {
            'X-Goog-Upload-Protocol': 'resumable',
            'X-Goog-Upload-Command': 'start',
            'X-Goog-Upload-Header-Content-Length': totalBytes.toString(),
            'X-Goog-Upload-Header-Content-Type': mimeType,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'file': {'display_name': displayName},
          }),
        )
        .timeout(const Duration(seconds: 30));

    if (startRes.statusCode != 200) {
      throw _parseApiException(startRes);
    }

    String? uploadUrl;
    int chunkGranularity = 8 * 1024 * 1024; // Default 8 MiB (8,388,608 bytes) sesuai batas server Google
    startRes.headers.forEach((k, v) {
      final lk = k.toLowerCase();
      if (lk == 'x-goog-upload-url') {
        uploadUrl = v;
      } else if (lk == 'x-goog-upload-chunk-granularity') {
        final parsed = int.tryParse(v.trim());
        if (parsed != null && parsed > 0) {
          chunkGranularity = parsed;
        }
      }
    });
    if (uploadUrl == null || uploadUrl!.isEmpty) {
      throw Exception(tr.aiStartUploadFailed);
    }

    // Pastikan ukuran chunk selalu kelipatan utuh dari chunkGranularity (minimal ~8 MB)
    const int targetChunkBytes = 8 * 1024 * 1024;
    final int multiplier = targetChunkBytes >= chunkGranularity ? (targetChunkBytes ~/ chunkGranularity) : 1;
    final int uploadChunkSize = chunkGranularity * multiplier;

    // 2. Kirim file bertahap sesuai granularitas server agar RAM tetap rendah & kebal timeout
    final raf = await file.open(mode: FileMode.read);
    http.Response? finalUploadRes;

    try {
      int offset = 0;
      while (offset < totalBytes) {
        final remaining = totalBytes - offset;
        final currentLen = remaining < uploadChunkSize ? remaining : uploadChunkSize;
        final isLast = (offset + currentLen) >= totalBytes;
        final chunkBytes = await raf.read(currentLen);

        finalUploadRes = await http
            .post(
              Uri.parse(uploadUrl!),
              headers: {
                'Content-Length': currentLen.toString(),
                'X-Goog-Upload-Offset': offset.toString(),
                'X-Goog-Upload-Command': isLast ? 'upload, finalize' : 'upload',
              },
              body: chunkBytes,
            )
            .timeout(const Duration(seconds: 180));

        final okStatus = isLast
            ? (finalUploadRes.statusCode == 200 || finalUploadRes.statusCode == 201)
            : (finalUploadRes.statusCode == 200 || finalUploadRes.statusCode == 308);
        if (!okStatus) {
          throw _parseApiException(finalUploadRes);
        }

        offset += currentLen;
        final pct = ((offset * 100) / totalBytes).clamp(0, 100).round();
        onProgress?.call(tr.aiUploadingPct(progressPrefix, pct));
      }
    } finally {
      await raf.close();
    }

    if (finalUploadRes == null) {
      throw Exception(tr.aiUploadFailed);
    }

    final uploadJson = jsonDecode(finalUploadRes.body);
    final fileMap = uploadJson['file'] as Map<String, dynamic>?;
    if (fileMap == null) {
      throw Exception(tr.aiUploadInvalidResp);
    }

    String fileName = (fileMap['name'] ?? '').toString();
    String fileUri = (fileMap['uri'] ?? '').toString();
    String state = (fileMap['state'] ?? 'ACTIVE').toString().toUpperCase();

    // 3. Tunggu jika server masih memproses indeks audio
    int pollAttempts = 0;
    while (state == 'PROCESSING' && pollAttempts < 30) {
      onProgress?.call(tr.aiServerIndexing(progressPrefix));
      await Future.delayed(const Duration(seconds: 2));
      final statusRes = await http
          .get(Uri.parse('$_filesApiUrl/$fileName?key=$apiKey'))
          .timeout(const Duration(seconds: 20));
      if (statusRes.statusCode == 200) {
        final statusJson = jsonDecode(statusRes.body);
        final inner = statusJson['file'] is Map ? statusJson['file'] : statusJson;
        state = (inner['state'] ?? 'ACTIVE').toString().toUpperCase();
        fileUri = (inner['uri'] ?? fileUri).toString();
      }
      pollAttempts++;
    }

    if (state == 'FAILED') {
      throw Exception(tr.aiServerFailedAudio);
    }

    return _UploadedFileInfo(name: fileName, uri: fileUri, mimeType: mimeType);
  }

  static Future<void> _deleteRemoteFile(String fileName, String apiKey) async {
    if (fileName.isEmpty) return;
    try {
      await http
          .delete(Uri.parse('$_filesApiUrl/$fileName?key=$apiKey'))
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  static Future<String> _callGenerateContent({
    required String apiKey,
    required String model,
    required String prompt,
    String? inlineBase64,
    String? inlineMimeType,
    _UploadedFileInfo? uploadedFile,
  }) async {
    final url = Uri.parse('$_baseUrl/$model:generateContent?key=$apiKey');
    final List<Map<String, dynamic>> parts = [];

    if (uploadedFile != null) {
      parts.add({
        'fileData': {
          'mimeType': uploadedFile.mimeType,
          'fileUri': uploadedFile.uri,
        }
      });
    } else if (inlineBase64 != null && inlineMimeType != null) {
      parts.add({
        'inlineData': {
          'mimeType': inlineMimeType,
          'data': inlineBase64,
        }
      });
    }

    parts.add({'text': prompt});

    final payload = {
      'contents': [
        {'parts': parts}
      ],
      'generationConfig': {
        'temperature': 0.1,
        'responseMimeType': 'application/json',
      }
    };

    final response = await http
        .post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(
          const Duration(seconds: 300),
          onTimeout: () => throw _GeminiApiException(
            statusCode: 504,
            apiStatus: 'DEADLINE_EXCEEDED',
            message: AppStrings.current.aiRequestTimeout,
          ),
        );

    if (response.statusCode != 200) {
      throw _parseApiException(response);
    }

    final responseData = jsonDecode(response.body);
    final candidates = responseData['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) {
      throw Exception(AppStrings.current.aiNoResult);
    }

    return candidates[0]['content']?['parts']?[0]?['text'] as String? ?? '';
  }

  static _GeminiApiException _parseApiException(http.Response response) {
    String errorMessage = AppStrings.current.aiHttpError(response.statusCode);
    String apiStatus = '';
    try {
      final errJson = jsonDecode(response.body);
      if (errJson['error'] is Map) {
        apiStatus = (errJson['error']['status'] ?? '').toString();
        if (errJson['error']['message'] != null) {
          errorMessage = errJson['error']['message'].toString();
        }
      }
    } catch (_) {
      if (response.body.isNotEmpty) {
        errorMessage = response.body;
      }
    }
    return _GeminiApiException(
      statusCode: response.statusCode,
      apiStatus: apiStatus,
      message: errorMessage,
    );
  }

  static String? _extractRetryHint(String raw) {
    final match = RegExp(r'retry in\s+([0-9hms\.]+)', caseSensitive: false).firstMatch(raw);
    if (match == null) return null;
    final token = match.group(1) ?? '';
    final hMatch = RegExp(r'(\d+)h').firstMatch(token);
    final mMatch = RegExp(r'(\d+)m').firstMatch(token);
    final sMatch = RegExp(r'(\d+(?:\.\d+)?)s').firstMatch(token);

    final hours = int.tryParse(hMatch?.group(1) ?? '0') ?? 0;
    final mins = int.tryParse(mMatch?.group(1) ?? '0') ?? 0;
    final secs = double.tryParse(sMatch?.group(1) ?? '0')?.round() ?? 0;

    final totalDuration = Duration(hours: hours, minutes: mins, seconds: secs);
    if (totalDuration.inSeconds <= 0) return null;

    final resetAt = DateTime.now().add(totalDuration);
    final hh = resetAt.hour.toString().padLeft(2, '0');
    final mm = resetAt.minute.toString().padLeft(2, '0');

    final tr = AppStrings.current;
    if (hours > 0) {
      return tr.aiRetryInHm(hh, mm, hours, mins);
    } else if (mins > 0) {
      return tr.aiRetryInMin(hh, mm, mins);
    }
    return tr.aiRetryInSec(secs);
  }

  static String _buildQuotaExhaustedMessage(String? retryHint, int keyCount) {
    final resetInfo = retryHint ?? _estimateDailyResetLocal();
    return AppStrings.current.aiQuotaExhausted(resetInfo, keyCount);
  }

  static String _estimateDailyResetLocal() {
    // Reset harian Google AI Studio: 00:00 PST (UTC-8 = 08:00 UTC)
    final nowUtc = DateTime.now().toUtc();
    var nextResetUtc = DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day, 8, 0);
    if (!nextResetUtc.isAfter(nowUtc)) {
      nextResetUtc = nextResetUtc.add(const Duration(days: 1));
    }
    final diff = nextResetUtc.difference(nowUtc);
    final localReset = nextResetUtc.toLocal();
    final hh = localReset.hour.toString().padLeft(2, '0');
    final mm = localReset.minute.toString().padLeft(2, '0');
    return AppStrings.current.aiRetryInHm(hh, mm, diff.inHours, diff.inMinutes % 60);
  }

  /// Pastikan API Key & URL mentah tidak akan pernah bocor ke layar error
  static String _sanitizeError(String raw) {
    final tr = AppStrings.current;
    final lower = raw.toLowerCase();
    if (lower.contains('connection abort') ||
        lower.contains('connection closed') ||
        lower.contains('connection reset') ||
        lower.contains('broken pipe') ||
        lower.contains('socketexception') ||
        lower.contains('failed host lookup')) {
      return tr.aiErrConnectionLost;
    }
    if (lower.contains('high demand') || lower.contains('503') || lower.contains('overloaded')) {
      return tr.aiErrOverloaded;
    }
    if (lower.contains('429') ||
        lower.contains('resource_exhausted') ||
        lower.contains('exceeded your current quota') ||
        lower.contains('quota exceeded')) {
      return _buildQuotaExhaustedMessage(_extractRetryHint(raw), 1);
    }
    if (lower.contains('401') || lower.contains('api key not valid') || lower.contains('api_key_invalid')) {
      return tr.aiErrKeyCheckSettings;
    }
    var cleaned = raw.replaceAll('Exception: ', '');
    cleaned = cleaned.replaceAll(RegExp(r'key=[^\s,&\)]+'), 'key=[REDACTED]');
    cleaned = cleaned.replaceAll(RegExp(r',?\s*uri=https?://[^\s\)]+'), '');
    return cleaned.trim();
  }

  static String _detectMimeType(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.wav')) return 'audio/wav';
    if (lower.endsWith('.mp3')) return 'audio/mp3';
    if (lower.endsWith('.m4a') || lower.endsWith('.mp4')) return 'audio/mp4';
    if (lower.endsWith('.ogg') || lower.endsWith('.opus')) return 'audio/ogg';
    if (lower.endsWith('.flac')) return 'audio/flac';
    if (lower.endsWith('.aac')) return 'audio/aac';
    if (lower.endsWith('.amr') || lower.endsWith('.3gp')) return 'audio/amr';
    return 'audio/mp4';
  }

  static String _languageDirective(String aiLanguage) {
    if (aiLanguage == AppStrings.aiLangId) {
      return 'Output language requirement: Write ALL text values in the JSON (title, agenda, summary, decisions, action_items, and transcript) strictly in formal, polished Indonesian (Bahasa Indonesia baku). Translate or formalize casual/regional speech accurately into clear standard Indonesian.';
    }
    if (aiLanguage == AppStrings.aiLangEn) {
      return 'Output language requirement: Write ALL text values in the JSON (title, agenda, summary, decisions, action_items, and transcript) strictly in formal, polished executive English. Accurately translate non-English speech if present while preserving proper nouns and technical terms.';
    }
    return 'Output language requirement (Auto-Match): Detect the dominant language spoken in the meeting audio and write ALL text values in the JSON (title, agenda, summary, decisions, action_items, and transcript) in that primary spoken language using a formal, executive tone (for instance: formal English if the meeting is in English; formal Indonesian if the meeting is in Indonesian or mixed Indonesian/regional speech). Preserve technical terms and proper nouns accurately.';
  }

  static String _buildFullMeetingPrompt(String aiLanguage) {
    if (aiLanguage == AppStrings.aiLangId) {
      return '''
Kamu adalah asisten notulensi rapat eksekutif profesional.
Tugasmu menganalisis rekaman audio percakapan rapat ini secara akurat:

0. ATURAN ANTI-HALUSINASI (WAJIB):
   - Jika rekaman audio kosong, hening, hanya berisi suara latar/noise, atau tidak ada percakapan manusia yang dapat dipahami, DILARANG KERAS mengarang, menebak, atau membuat-buat isi rapat!
   - Untuk kondisi tersebut, kembalikan JSON dengan "is_empty_audio": true, serta string kosong untuk title/summary/transcript dan array kosong untuk decisions/action_items.

1. TRANSKRIPSI & BAHASA:
   - Dengarkan seluruh percakapan. Percakapan mungkin bercampur bahasa Indonesia, bahasa daerah, bahasa Inggris, istilah teknis, dan gaya santai.
   - Pahami maksud utama pembicara dan rapikan seluruh teks output (title, agenda, summary, decisions, action_items, transcript) ke dalam bahasa Indonesia formal yang baik tanpa mengubah esensi.

2. PENYARINGAN CERDAS:
   - Abaikan candaan, obrolan santai tidak relevan, dan filler words ("anu", "nganu", "apa namanya", "hmmm").
   - Fokuskan analisis pada esensi rapat, kesepakatan, argumen kunci, dan tanggung jawab tugas.
   - DILARANG menggunakan emoji apa pun pada semua teks output.

3. KELUARAN WAJIB JSON:
   Keluarkan HANYA JSON valid sesuai format ini:
{
  "is_empty_audio": false,
  "title": "Topik atau Judul Utama Rapat yang Ringkas dan Jelas (tanpa emoji)",
  "agenda": [
    "Poin agenda atau pokok bahasan utama 1",
    "Poin agenda 2...",
    "Poin agenda 3..."
  ],
  "summary": "Ringkasan eksekutif jalannya rapat dalam 1-3 paragraf padat tentang latar belakang, pembahasan utama, dan kesimpulan.",
  "decisions": [
    "Poin keputusan 1 yang disepakati",
    "Poin keputusan 2..."
  ],
  "action_items": [
    {
      "task": "Tugas atau pekerjaan yang harus dieksekusi",
      "pic": "Nama orang atau tim penanggung jawab (atau 'Tim' jika tidak disebut nama)",
      "deadline": "Batas waktu tugas (contoh: 'Jumat ini', '25 Nov', atau '-' jika tidak ada)"
    }
  ],
  "transcript": "Alur pembahasan rapat yang terstruktur rapi secara kronologis, WAJIB dipisah menjadi beberapa paragraf berurutan menggunakan baris baru (\\n\\n) per sesi (misal: 1. Pembukaan & Agenda: ...\\n\\n2. Paparan Utama: ...\\n\\n3. Diskusi & Pertimbangan: ...\\n\\n4. Arahan & Penutup: ...) dengan narasi jelas dan mudah dibaca."
}
''';
    }

    final langRule = _languageDirective(aiLanguage);
    return '''
You are an executive meeting minutes assistant.
Your task is to analyze this meeting audio recording accurately and produce structured professional minutes.

0. ANTI-HALLUCINATION RULE (STRICT):
   - If the audio recording is empty, silent, contains only background noise, or has no intelligible human speech, DO NOT invent, guess, or fabricate any content.
   - In that case, return JSON with "is_empty_audio": true, empty strings for title/summary/transcript, and empty arrays for agenda/decisions/action_items.

1. LANGUAGE & CLARITY:
   - Listen to the full conversation carefully. Speakers may use casual speech, mixed terms, technical jargon, or non-native phrasing.
   - $langRule

2. SMART FILTERING:
   - Omit irrelevant banter, jokes, off-topic chatter, and filler words.
   - Focus on substance: meeting context, key arguments, finalized decisions, and assigned responsibilities.
   - DO NOT include any emojis in any output text.

3. STRICT JSON OUTPUT:
   Return ONLY valid JSON matching this schema:
{
  "is_empty_audio": false,
  "title": "Concise, clear meeting title (no emojis)",
  "agenda": [
    "Key agenda topic 1",
    "Key agenda topic 2"
  ],
  "summary": "Executive summary of the meeting in 1-3 cohesive paragraphs covering context, key discussions, and outcomes.",
  "decisions": [
    "Agreed decision 1",
    "Agreed decision 2"
  ],
  "action_items": [
    {
      "task": "Specific deliverable or task to execute",
      "pic": "Responsible person or team (or 'Team' if unnamed)",
      "deadline": "Target date or timeframe (e.g. 'This Friday', 'Nov 25', or '-' if none mentioned)"
    }
  ],
  "transcript": "Chronological discussion flow structured clearly into numbered sections, MUST be separated into multiple paragraphs using double newlines (\\n\\n) per phase (e.g., 1. Opening & Context: ...\\n\\n2. Key Presentations: ...\\n\\n3. Discussion & Review: ...\\n\\n4. Closing & Next Steps: ...) in clean, readable prose."
}
''';
  }

  static String _buildChunkPrompt(int partNum, int totalParts, String windowLabel, String aiLanguage) {
    if (aiLanguage == AppStrings.aiLangId) {
      return '''
Kamu adalah asisten notulensi rapat eksekutif profesional.
Audio ini adalah BAGIAN $partNum dari $totalParts (rentang waktu sekitar $windowLabel) dari sebuah rapat berdurasi panjang.

0. ATURAN ANTI-HALUSINASI (WAJIB):
   - Jika segmen audio ini kosong, hening, atau hanya berisi noise tanpa percakapan manusia yang jelas, kembalikan JSON dengan "is_empty_audio": true.

1. FOKUS ANALISIS BAGIAN INI:
   - Tangkap seluruh topik bahasan, keputusan yang disepakati, action items (tugas, PIC, deadline), dan alur diskusi kronologis khusus pada bagian ini dalam bahasa Indonesia formal tanpa emoji.

2. KELUARAN WAJIB JSON:
{
  "is_empty_audio": false,
  "title": "Sub-topik utama bagian $partNum",
  "agenda": ["Pokok bahasan pada bagian ini..."],
  "summary": "Ringkasan padat pembahasan pada bagian $partNum.",
  "decisions": ["Keputusan yang dibuat pada bagian ini..."],
  "action_items": [
    {
      "task": "Tugas yang disepakati",
      "pic": "Penanggung jawab atau 'Tim'",
      "deadline": "Batas waktu atau '-'"
    }
  ],
  "transcript": "Alur pembahasan kronologis pada bagian $partNum ($windowLabel) secara jelas dan terstruktur."
}
''';
    }

    final langRule = _languageDirective(aiLanguage);
    return '''
You are an executive meeting minutes assistant.
This audio segment is PART $partNum of $totalParts (time window approx. $windowLabel) of a long meeting recording.

0. ANTI-HALLUCINATION RULE (STRICT):
   - If this audio segment is silent or contains only noise without clear human speech, return JSON with "is_empty_audio": true.

1. SEGMENT ANALYSIS & LANGUAGE:
   - Capture all discussion topics, agreed decisions, action items (task, owner, deadline), and chronological discussion flow for this segment without emojis.
   - $langRule

2. STRICT JSON OUTPUT:
{
  "is_empty_audio": false,
  "title": "Main sub-topic of part $partNum",
  "agenda": ["Topics covered in this segment..."],
  "summary": "Concise summary of discussions in part $partNum.",
  "decisions": ["Decisions made in this segment..."],
  "action_items": [
    {
      "task": "Assigned task",
      "pic": "Owner or 'Team'",
      "deadline": "Due date or '-'"
    }
  ],
  "transcript": "Chronological discussion flow during part $partNum ($windowLabel) in structured, clear paragraphs."
}
''';
  }

  static String _buildReducePrompt(List<Map<String, dynamic>> parts, int durationSeconds, String aiLanguage) {
    final durMin = (durationSeconds / 60).round();
    final partsJson = jsonEncode(parts);

    if (aiLanguage == AppStrings.aiLangId) {
      return '''
Kamu adalah asisten notulensi rapat eksekutif profesional.
Berikut adalah hasil analisis per bagian dari rekaman rapat berdurasi sekitar $durMin menit (${parts.length} bagian kronologis):

DATA BAGIAN RAPAT:
$partsJson

TUGAS PENGGABUNGAN (REDUCE):
1. Gabungkan seluruh bagian di atas menjadi SATU dokumen notulensi rapat resmi yang utuh, kohesif, dan bebas pengulangan dalam bahasa Indonesia formal tanpa emoji.
2. Buat 1 judul utama yang paling merepresentasikan keseluruhan rapat.
3. Rangkum 2-6 poin agenda utama keseluruhan rapat.
4. Susun ringkasan eksekutif 2-4 paragraf yang menyatukan alur dari awal hingga penutup rapat.
5. Gabungkan dan rapikan daftar keputusan serta action items (hapus duplikat jika sama).
6. Susun "transcript" menjadi alur pembahasan kronologis yang runtut dari awal hingga akhir, WAJIB dipisah menjadi beberapa paragraf menggunakan baris baru (\n\n) per sesi/babak pembahasan agar mudah dibaca.

Keluarkan HANYA JSON valid sesuai format:
{
  "is_empty_audio": false,
  "title": "Judul Utama Rapat (tanpa emoji)",
  "agenda": ["Agenda 1", "Agenda 2"],
  "summary": "Ringkasan eksekutif lengkap...",
  "decisions": ["Keputusan 1", "Keputusan 2"],
  "action_items": [
    {"task": "Tugas", "pic": "PIC", "deadline": "Deadline"}
  ],
  "transcript": "Alur pembahasan kronologis lengkap..."
}
''';
    }

    final langRule = _languageDirective(aiLanguage);
    return '''
You are an executive meeting minutes assistant.
Below are the per-segment analysis results for a ~$durMin-minute meeting recording (${parts.length} chronological parts):

MEETING SEGMENTS DATA:
$partsJson

CONSOLIDATION TASK (REDUCE):
1. Merge all parts above into ONE cohesive, executive-ready meeting minutes document with zero redundancy and no emojis.
2. $langRule
3. Create 1 clear overall title representing the entire meeting.
4. Summarize 2-6 main agenda items covering the full meeting.
5. Write a cohesive 2-4 paragraph executive summary connecting the meeting from opening to closing.
6. Consolidate and deduplicate decisions and action items.
7. Structure "transcript" chronologically from start to finish, MUST be split into readable paragraphs separated by double newlines (\n\n) per discussion phase.

Return ONLY valid JSON:
{
  "is_empty_audio": false,
  "title": "Main Meeting Title (no emojis)",
  "agenda": ["Agenda 1", "Agenda 2"],
  "summary": "Comprehensive executive summary...",
  "decisions": ["Decision 1", "Decision 2"],
  "action_items": [
    {"task": "Task", "pic": "Owner", "deadline": "Deadline"}
  ],
  "transcript": "Complete chronological discussion flow..."
}
''';
  }

  static Map<String, dynamic>? _extractJsonMap(String rawText) {
    String cleaned = rawText.trim();
    if (cleaned.startsWith('```json')) {
      cleaned = cleaned.substring(7);
    }
    if (cleaned.startsWith('```')) {
      cleaned = cleaned.substring(3);
    }
    if (cleaned.endsWith('```')) {
      cleaned = cleaned.substring(0, cleaned.length - 3);
    }
    cleaned = cleaned.trim();

    try {
      final startIndex = cleaned.indexOf('{');
      final endIndex = cleaned.lastIndexOf('}');
      if (startIndex != -1 && endIndex != -1 && endIndex > startIndex) {
        final jsonSub = cleaned.substring(startIndex, endIndex + 1);
        return Map<String, dynamic>.from(jsonDecode(jsonSub));
      }
    } catch (_) {}
    return null;
  }

  /// Parser tangguh yang bisa mengekstrak JSON maupun teks berformat markdown
  static MeetingNote _parseResult({
    required String rawText,
    required String audioPath,
    required int durationSeconds,
    String? existingId,
    DateTime? existingDate,
  }) {
    final tr = AppStrings.current;
    final noteId = existingId ?? DateTime.now().millisecondsSinceEpoch.toString();
    final now = existingDate ?? DateTime.now();

    final parsedMap = _extractJsonMap(rawText);

    if (parsedMap != null) {
      final isEmptyAudio = parsedMap['is_empty_audio'] == true;
      final title = (parsedMap['title'] ?? '').toString().trim();
      final summary = (parsedMap['summary'] ?? '').toString().trim();

      if (isEmptyAudio || (title.isEmpty && summary.isEmpty)) {
        throw Exception(tr.aiNoSpeechDetected);
      }

      final decisions = <String>[];
      if (parsedMap['decisions'] is List) {
        for (var item in parsedMap['decisions']) {
          decisions.add(item.toString());
        }
      }

      final agenda = <String>[];
      if (parsedMap['agenda'] is List) {
        for (var item in parsedMap['agenda']) {
          final str = item.toString().trim();
          if (str.isNotEmpty) agenda.add(str);
        }
      }

      final actionItems = <ActionItem>[];
      if (parsedMap['action_items'] is List) {
        for (var item in parsedMap['action_items']) {
          if (item is Map) {
            actionItems.add(ActionItem(
              task: (item['task'] ?? '').toString(),
              pic: (item['pic'] ?? tr.defaultPicTeam).toString(),
              deadline: (item['deadline'] ?? '-').toString(),
            ));
          } else {
            actionItems.add(ActionItem(
              task: item.toString(),
              pic: tr.defaultPicTeam,
              deadline: '-',
            ));
          }
        }
      }

      final transcript = (parsedMap['transcript'] ?? '').toString();

      return MeetingNote(
        id: noteId,
        title: title.isEmpty ? tr.defaultNoteTitle : title,
        date: now,
        durationSeconds: durationSeconds,
        audioPath: audioPath,
        agenda: agenda,
        summary: summary,
        decisions: decisions,
        actionItems: actionItems,
        transcript: transcript,
        rawResponse: rawText,
      );
    }

    // Fallback jika model menjawab dalam format teks biasa
    return MeetingNote(
      id: noteId,
      title: tr.defaultNoteTitle,
      date: now,
      durationSeconds: durationSeconds,
      audioPath: audioPath,
      summary: rawText,
      decisions: [tr.aiFallbackDecisionText],
      actionItems: [],
      transcript: rawText,
      rawResponse: rawText,
    );
  }
}
