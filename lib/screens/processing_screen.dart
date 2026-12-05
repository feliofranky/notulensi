import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../l10n/app_strings.dart';
import '../models/meeting_note.dart';
import '../services/audio_service.dart';
import '../services/gemini_service.dart';
import '../services/storage_service.dart';
import 'result_screen.dart';
import 'settings_screen.dart';

class ProcessingScreen extends StatefulWidget {
  final MeetingNote draftNote;

  const ProcessingScreen({super.key, required this.draftNote});

  @override
  State<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends State<ProcessingScreen> {
  final AudioService _audioService = AudioService();
  bool _isProcessing = true;
  int _elapsedSeconds = 0;
  Timer? _timer;
  String _statusText = AppStrings.current.stepPreparingAudio;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _startProcessing();
  }

  Future<void> _startProcessing() async {
    final tr = AppStrings.current;
    final apiKeys = await StorageService.getApiKeys();
    if (apiKeys.isEmpty) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = tr.errNoApiKeyDraft;
        });
      }
      return;
    }

    final audioPath = widget.draftNote.audioPath;
    if (audioPath == null || !File(audioPath).existsSync()) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = tr.errDraftAudioMissing;
        });
      }
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _elapsedSeconds = 0;
      _statusText = tr.stepPreparingAudio;
    });

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isProcessing) {
        setState(() => _elapsedSeconds++);
      }
    });

    try {
      await _audioService.ensureKeepAwake();

      final note = await GeminiService.processMeetingAudio(
        audioPath: audioPath,
        durationSeconds: widget.draftNote.durationSeconds,
        apiKeys: apiKeys,
        existingId: widget.draftNote.id,
        existingDate: widget.draftNote.date,
        onProgress: (status) {
          if (mounted && _isProcessing) {
            setState(() => _statusText = status);
          }
        },
      );

      note.isDraft = false;
      await StorageService.saveNote(note);

      // Atomic Swap: hapus WAV lama hanya setelah M4A hasil kompresi & notulensi sukses tersimpan
      if (note.audioPath != null && note.audioPath != audioPath) {
        try {
          final oldWav = File(audioPath);
          if (await oldWav.exists()) {
            await oldWav.delete();
          }
        } catch (_) {}
      }

      _timer?.cancel();
      await _audioService.releaseKeepAwake();

      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => ResultScreen(note: note)),
        );
      }
    } catch (e) {
      _timer?.cancel();
      await _audioService.releaseKeepAwake();
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _audioService.releaseKeepAwake();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tr = AppStrings.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFF0F1115),
      appBar: _isProcessing
          ? null
          : AppBar(
              title: Text(tr.processDraftTitle, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              backgroundColor: const Color(0xFF181B21),
              foregroundColor: const Color(0xFFF1F5F9),
              elevation: 0,
            ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: _isProcessing ? _buildLoadingBody(tr) : _buildErrorBody(tr),
        ),
      ),
    );
  }

  Widget _buildLoadingBody(AppStringsData tr) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Spacer(),
        const SizedBox(
          width: 68,
          height: 68,
          child: CircularProgressIndicator(
            strokeWidth: 3.5,
            color: Color(0xFF10B981),
          ),
        ),
        const SizedBox(height: 32),
        Text(
          tr.creatingMinutesTitle,
          style: const TextStyle(
            color: Color(0xFFF1F5F9),
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '$_statusText (${_elapsedSeconds}s)',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFF10B981),
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF181B21),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            tr.creatingMinutesDesc,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12, height: 1.5),
          ),
        ),
        const Spacer(),
        TextButton.icon(
          onPressed: () {
            _timer?.cancel();
            _audioService.releaseKeepAwake();
            Navigator.pop(context, true);
          },
          icon: const Icon(Icons.bookmark_border, size: 16, color: Color(0xFF94A3B8)),
          label: Text(
            tr.keepInDraftAndBack,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildErrorBody(AppStringsData tr) {
    final errLower = (_errorMessage ?? '').toLowerCase();
    final showSettingsShortcut = errLower.contains('api key') ||
        errLower.contains('kuota') ||
        errLower.contains('quota');

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: Color(0xFF26191B),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.error_outline, size: 42, color: Color(0xFFF87171)),
        ),
        const SizedBox(height: 20),
        Text(
          tr.cannotProcessYet,
          style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF181B21),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            _errorMessage ?? tr.genericProcessError,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 13, height: 1.5),
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton.icon(
            onPressed: _startProcessing,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(tr.retryNow, style: const TextStyle(fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (showSettingsShortcut)
          TextButton(
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
            },
            child: Text(tr.openSettings, style: const TextStyle(color: Color(0xFF10B981))),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr.leaveInDraftAndBack, style: const TextStyle(color: Color(0xFF94A3B8))),
        ),
      ],
    );
  }
}
