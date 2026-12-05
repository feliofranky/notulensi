import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../l10n/app_strings.dart';
import '../models/meeting_note.dart';
import '../services/audio_export_service.dart';
import '../services/docx_service.dart';
import '../services/pdf_service.dart';
import '../services/storage_service.dart';

class ResultScreen extends StatefulWidget {
  final MeetingNote note;
  final bool isNew;

  const ResultScreen({
    super.key,
    required this.note,
    this.isNew = false,
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> with SingleTickerProviderStateMixin {
  static const MethodChannel _playerChannel = MethodChannel('com.herz.notulensi/audio_player');

  late MeetingNote _note;
  late TabController _tabController;
  bool _isExportingPdf = false;
  bool _isExportingWord = false;

  // Mini Audio Player state
  bool _hasAudioFile = false;
  bool _isPlaying = false;
  bool _isBoosted = false;
  int _positionMs = 0;
  int _durationMs = 0;
  double _playbackSpeed = 1.0;
  static const List<double> _speedOptions = [1.0, 1.25, 1.5, 2.0];
  Timer? _playerTimer;

  @override
  void initState() {
    super.initState();
    _note = widget.note;
    _tabController = TabController(length: 2, vsync: this);
    _durationMs = _note.durationSeconds * 1000;
    _checkAudioFile();
  }

  void _checkAudioFile() {
    final path = _note.audioPath;
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      _hasAudioFile = true;
    }
  }

  @override
  void dispose() {
    _playerTimer?.cancel();
    _stopAudioPlayer();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _stopAudioPlayer() async {
    try {
      await _playerChannel.invokeMethod('stop');
    } catch (_) {}
  }

  Future<void> _togglePlayPause() async {
    final path = _note.audioPath;
    if (path == null || !File(path).existsSync()) return;

    try {
      if (_isPlaying) {
        final status = await _playerChannel.invokeMethod<Map<dynamic, dynamic>>('pause');
        _applyPlayerStatus(status);
        _playerTimer?.cancel();
      } else {
        final status = await _playerChannel.invokeMethod<Map<dynamic, dynamic>>(
          'play',
          {'path': path, 'speed': _playbackSpeed},
        );
        _applyPlayerStatus(status);
        _startPlayerPolling();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFEF4444),
            content: Text(AppStrings.of(context).audioPlaybackError),
          ),
        );
      }
    }
  }

  Future<void> _cyclePlaybackSpeed() async {
    final nextIdx = (_speedOptions.indexOf(_playbackSpeed) + 1) % _speedOptions.length;
    final nextSpeed = _speedOptions[nextIdx];
    setState(() => _playbackSpeed = nextSpeed);
    try {
      await _playerChannel.invokeMethod('setSpeed', {'speed': nextSpeed});
    } catch (_) {}
  }

  Future<void> _toggleBoost() async {
    final nextBoost = !_isBoosted;
    setState(() => _isBoosted = nextBoost);
    try {
      final status = await _playerChannel.invokeMethod<Map<dynamic, dynamic>>(
        'setBoost',
        {'boost': nextBoost},
      );
      _applyPlayerStatus(status);
    } catch (_) {}
  }

  String _formatSpeedLabel(double speed) {
    if (speed == 1.0) return '1x';
    if (speed == 2.0) return '2x';
    return '${speed}x';
  }

  void _startPlayerPolling() {
    _playerTimer?.cancel();
    _playerTimer = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      if (!mounted) {
        _playerTimer?.cancel();
        return;
      }
      try {
        final status = await _playerChannel.invokeMethod<Map<dynamic, dynamic>>('getStatus');
        _applyPlayerStatus(status);
        if (!_isPlaying) {
          _playerTimer?.cancel();
        }
      } catch (_) {
        _playerTimer?.cancel();
      }
    });
  }

  Future<void> _seekAudio(double valueMs) async {
    final targetMs = valueMs.round();
    setState(() => _positionMs = targetMs);
    try {
      final status = await _playerChannel.invokeMethod<Map<dynamic, dynamic>>('seek', {'positionMs': targetMs});
      _applyPlayerStatus(status);
    } catch (_) {}
  }

  void _applyPlayerStatus(Map<dynamic, dynamic>? status) {
    if (status == null || !mounted) return;
    setState(() {
      _isPlaying = status['isPlaying'] == true;
      if (status['isBoosted'] is bool) {
        _isBoosted = status['isBoosted'] == true;
      }
      final pos = (status['positionMs'] is int) ? status['positionMs'] as int : 0;
      final dur = (status['durationMs'] is int) ? status['durationMs'] as int : 0;
      if (dur > 0) _durationMs = dur;
      _positionMs = pos.clamp(0, _durationMs > 0 ? _durationMs : pos);
    });
  }

  String _formatMs(int ms) {
    final totalSeconds = (ms / 1000).floor();
    final mins = totalSeconds ~/ 60;
    final secs = totalSeconds % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  void _copyWhatsAppFormat() {
    final tr = AppStrings.of(context);
    Clipboard.setData(ClipboardData(text: _note.toWhatsAppFormat()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF10B981),
        content: Text(tr.waCopied),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _shareNotulensi() {
    final tr = AppStrings.of(context);
    Share.share(
      _note.toWhatsAppFormat(),
      subject: tr.pdfShareSubject(_note.title),
    );
  }

  Future<void> _exportPdf() async {
    setState(() => _isExportingPdf = true);
    try {
      await PdfService.showPdfOptionsSheet(context, _note);
    } finally {
      if (mounted) {
        setState(() => _isExportingPdf = false);
      }
    }
  }

  Future<void> _exportWord() async {
    setState(() => _isExportingWord = true);
    try {
      await DocxService.exportDocx(_note, context);
    } finally {
      if (mounted) {
        setState(() => _isExportingWord = false);
      }
    }
  }

  Future<void> _editMeetingInfo() async {
    final tr = AppStrings.of(context);
    final locCtrl = TextEditingController(text: _note.location);
    final leaderCtrl = TextEditingController(text: _note.leader);
    final notetakerCtrl = TextEditingController(text: _note.notetaker);
    final partCtrl = TextEditingController(text: _note.participants);

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          decoration: const BoxDecoration(
            color: Color(0xFF181B21),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF334155),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                tr.meetingInfoSheetTitle,
                style: const TextStyle(
                  color: Color(0xFFF1F5F9),
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                tr.meetingInfoSheetSubtitle,
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: locCtrl,
                style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14),
                decoration: InputDecoration(
                  labelText: tr.metaLocationLabel,
                  labelStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  hintText: tr.metaLocationHint,
                  hintStyle: const TextStyle(color: Color(0xFF475569), fontSize: 13),
                  filled: true,
                  fillColor: const Color(0xFF0F1115),
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: leaderCtrl,
                      style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14),
                      decoration: InputDecoration(
                        labelText: tr.metaLeaderLabel,
                        labelStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                        hintText: tr.metaLeaderHint,
                        hintStyle: const TextStyle(color: Color(0xFF475569), fontSize: 13),
                        filled: true,
                        fillColor: const Color(0xFF0F1115),
                        contentPadding: const EdgeInsets.all(12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: notetakerCtrl,
                      style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14),
                      decoration: InputDecoration(
                        labelText: tr.metaNotetakerLabel,
                        labelStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                        hintText: tr.metaNotetakerHint,
                        hintStyle: const TextStyle(color: Color(0xFF475569), fontSize: 13),
                        filled: true,
                        fillColor: const Color(0xFF0F1115),
                        contentPadding: const EdgeInsets.all(12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: partCtrl,
                style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14),
                decoration: InputDecoration(
                  labelText: tr.attendeesFieldLabel,
                  labelStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  hintText: tr.attendeesHint,
                  hintStyle: const TextStyle(color: Color(0xFF475569), fontSize: 13),
                  filled: true,
                  fillColor: const Color(0xFF0F1115),
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(tr.cancel, style: const TextStyle(color: Color(0xFF94A3B8))),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      elevation: 0,
                    ),
                    onPressed: () {
                      _note.location = locCtrl.text.trim();
                      _note.leader = leaderCtrl.text.trim();
                      _note.notetaker = notetakerCtrl.text.trim();
                      _note.participants = partCtrl.text.trim();
                      Navigator.pop(ctx, true);
                    },
                    child: Text(tr.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (saved == true) {
      setState(() {});
      await StorageService.saveNote(_note);
    }
  }

  Future<void> _editOrAddAgenda({int? index}) async {
    final tr = AppStrings.of(context);
    final isEdit = index != null;
    final initialText = isEdit ? _note.agenda[index] : '';
    final controller = TextEditingController(text: initialText);

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF181B21),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          tr.editAddAgendaTitle(isEdit),
          style: const TextStyle(color: Color(0xFFF1F5F9), fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14),
          decoration: InputDecoration(
            hintText: tr.agendaFieldHint,
            hintStyle: const TextStyle(color: Color(0xFF475569), fontSize: 13),
            filled: true,
            fillColor: const Color(0xFF0F1115),
            contentPadding: const EdgeInsets.all(14),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          ),
        ),
        actions: [
          if (isEdit)
            TextButton(
              onPressed: () => Navigator.pop(ctx, {'action': 'delete'}),
              child: Text(tr.delete, style: const TextStyle(color: Color(0xFFF87171))),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.cancel, style: const TextStyle(color: Color(0xFF94A3B8))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, {'action': 'save', 'text': controller.text.trim()}),
            child: Text(tr.save),
          ),
        ],
      ),
    );

    if (result == null) return;
    if (result['action'] == 'delete' && isEdit) {
      setState(() => _note.agenda.removeAt(index));
      await StorageService.saveNote(_note);
    } else if (result['action'] == 'save') {
      final text = (result['text'] ?? '').toString();
      if (text.isEmpty) return;
      setState(() {
        if (isEdit) {
          _note.agenda[index] = text;
        } else {
          _note.agenda.add(text);
        }
      });
      await StorageService.saveNote(_note);
    }
  }

  Future<void> _editTitle() async {
    final tr = AppStrings.of(context);
    final controller = TextEditingController(text: _note.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF181B21),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(tr.editTitleDialog, style: const TextStyle(color: Color(0xFFF1F5F9), fontWeight: FontWeight.bold)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Color(0xFFF1F5F9)),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFF0F1115),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.cancel, style: const TextStyle(color: Color(0xFF94A3B8))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(tr.save),
          ),
        ],
      ),
    );

    if (newTitle != null && newTitle.isNotEmpty) {
      setState(() => _note.title = newTitle);
      await StorageService.saveNote(_note);
    }
  }

  Future<void> _editOrAddDecision({int? index}) async {
    final tr = AppStrings.of(context);
    final isEdit = index != null;
    final controller = TextEditingController(text: isEdit ? _note.decisions[index] : '');

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF181B21),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          tr.editAddDecisionTitle(isEdit),
          style: const TextStyle(color: Color(0xFFF1F5F9), fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          minLines: 2,
          style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14),
          decoration: InputDecoration(
            hintText: tr.decisionFieldHint,
            hintStyle: const TextStyle(color: Color(0xFF64748B)),
            filled: true,
            fillColor: const Color(0xFF0F1115),
            contentPadding: const EdgeInsets.all(14),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          ),
        ),
        actions: [
          if (isEdit)
            TextButton(
              onPressed: () => Navigator.pop(ctx, {'action': 'delete'}),
              child: Text(tr.delete, style: const TextStyle(color: Color(0xFFF87171))),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.cancel, style: const TextStyle(color: Color(0xFF94A3B8))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, {'action': 'save', 'text': controller.text.trim()}),
            child: Text(tr.save),
          ),
        ],
      ),
    );

    if (result == null) return;
    if (result['action'] == 'delete' && isEdit) {
      setState(() => _note.decisions.removeAt(index));
      await StorageService.saveNote(_note);
    } else if (result['action'] == 'save') {
      final txt = (result['text'] ?? '').toString();
      if (txt.isEmpty) return;
      setState(() {
        if (isEdit) {
          _note.decisions[index] = txt;
        } else {
          _note.decisions.add(txt);
        }
      });
      await StorageService.saveNote(_note);
    }
  }

  Future<void> _editOrAddActionItem({int? index}) async {
    final tr = AppStrings.of(context);
    final isEdit = index != null;
    final existing = isEdit ? _note.actionItems[index] : null;
    final taskCtrl = TextEditingController(text: existing?.task ?? '');
    final picCtrl = TextEditingController(text: existing?.pic ?? '');
    final dlCtrl = TextEditingController(text: (existing?.deadline ?? '-') == '-' ? '' : existing!.deadline);

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF181B21),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          tr.editAddActionTitle(isEdit),
          style: const TextStyle(color: Color(0xFFF1F5F9), fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: taskCtrl,
                autofocus: true,
                maxLines: 3,
                minLines: 1,
                style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14),
                decoration: InputDecoration(
                  labelText: tr.taskFieldLabel,
                  labelStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  filled: true,
                  fillColor: const Color(0xFF0F1115),
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: picCtrl,
                style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14),
                decoration: InputDecoration(
                  labelText: tr.picFieldLabel,
                  labelStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  hintText: tr.picFieldHint,
                  hintStyle: const TextStyle(color: Color(0xFF475569), fontSize: 13),
                  filled: true,
                  fillColor: const Color(0xFF0F1115),
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: dlCtrl,
                style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14),
                decoration: InputDecoration(
                  labelText: tr.deadlineFieldLabel,
                  labelStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  hintText: tr.deadlineFieldHint,
                  hintStyle: const TextStyle(color: Color(0xFF475569), fontSize: 13),
                  filled: true,
                  fillColor: const Color(0xFF0F1115),
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (isEdit)
            TextButton(
              onPressed: () => Navigator.pop(ctx, {'action': 'delete'}),
              child: Text(tr.delete, style: const TextStyle(color: Color(0xFFF87171))),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.cancel, style: const TextStyle(color: Color(0xFF94A3B8))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, {
              'action': 'save',
              'task': taskCtrl.text.trim(),
              'pic': picCtrl.text.trim().isEmpty ? tr.defaultPicTeam : picCtrl.text.trim(),
              'deadline': dlCtrl.text.trim().isEmpty ? '-' : dlCtrl.text.trim(),
            }),
            child: Text(tr.save),
          ),
        ],
      ),
    );

    if (result == null) return;
    if (result['action'] == 'delete' && isEdit) {
      setState(() => _note.actionItems.removeAt(index));
      await StorageService.saveNote(_note);
    } else if (result['action'] == 'save') {
      final task = (result['task'] ?? '').toString();
      if (task.isEmpty) return;
      setState(() {
        if (isEdit) {
          _note.actionItems[index].task = task;
          _note.actionItems[index].pic = result['pic'];
          _note.actionItems[index].deadline = result['deadline'];
        } else {
          _note.actionItems.add(ActionItem(
            task: task,
            pic: result['pic'],
            deadline: result['deadline'],
          ));
        }
      });
      await StorageService.saveNote(_note);
    }
  }

  Future<void> _editSummary() async {
    final tr = AppStrings.of(context);
    final controller = TextEditingController(text: _note.summary);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF181B21),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(tr.editSummaryDialog, style: const TextStyle(color: Color(0xFFF1F5F9), fontWeight: FontWeight.bold, fontSize: 16)),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 6,
          minLines: 3,
          style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFF0F1115),
            contentPadding: const EdgeInsets.all(14),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.cancel, style: const TextStyle(color: Color(0xFF94A3B8))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(tr.save),
          ),
        ],
      ),
    );

    if (updated != null) {
      setState(() => _note.summary = updated);
      await StorageService.saveNote(_note);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = AppStrings.of(context);
    return WillPopScope(
      onWillPop: () async {
        Navigator.pop(context, true);
        return false;
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0F1115),
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context, true),
          ),
          title: Text(tr.resultTitle, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          backgroundColor: const Color(0xFF181B21),
          foregroundColor: const Color(0xFFF1F5F9),
          elevation: 0,
          actions: [
            IconButton(
              tooltip: tr.editTitleTooltip,
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: _editTitle,
            ),
            IconButton(
              tooltip: tr.exportWordMenu,
              icon: _isExportingWord
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF10B981)),
                    )
                  : const Icon(Icons.description_outlined, size: 20),
              onPressed: _isExportingWord ? null : _exportWord,
            ),
            IconButton(
              tooltip: tr.exportPdfMenu,
              icon: _isExportingPdf
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF10B981)),
                    )
                  : const Icon(Icons.picture_as_pdf_outlined, size: 20),
              onPressed: _isExportingPdf ? null : _exportPdf,
            ),
            IconButton(
              tooltip: tr.share,
              icon: const Icon(Icons.share_outlined, size: 20),
              onPressed: _shareNotulensi,
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            indicatorColor: const Color(0xFF10B981),
            indicatorWeight: 2.5,
            labelColor: const Color(0xFF10B981),
            unselectedLabelColor: const Color(0xFF94A3B8),
            labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            tabs: [
              Tab(text: tr.tabMinutes),
              Tab(text: tr.tabDiscussionFlow),
            ],
          ),
        ),
        bottomNavigationBar: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          color: const Color(0xFF181B21),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _copyWhatsAppFormat,
                  icon: const Icon(Icons.copy, size: 16),
                  label: Text(tr.copyWaFormat, maxLines: 1, overflow: TextOverflow.ellipsis),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 0,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _isExportingWord ? null : _exportWord,
                icon: _isExportingWord
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF10B981)))
                    : const Icon(Icons.description, size: 16),
                label: const Text('Word'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF262A34),
                  foregroundColor: const Color(0xFFF1F5F9),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  elevation: 0,
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _isExportingPdf ? null : _exportPdf,
                icon: _isExportingPdf
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF10B981)))
                    : const Icon(Icons.picture_as_pdf, size: 16),
                label: const Text('PDF'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF262A34),
                  foregroundColor: const Color(0xFFF1F5F9),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  elevation: 0,
                ),
              ),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildStructuredView(tr),
            _buildDiscussionFlowView(tr),
          ],
        ),
      ),
    );
  }

  Widget _buildStructuredView(AppStringsData tr) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // TITLE CARD
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF181B21),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _note.title,
                  style: const TextStyle(
                    color: Color(0xFFF1F5F9),
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.calendar_today, size: 13, color: Color(0xFF94A3B8)),
                    const SizedBox(width: 5),
                    Text(
                      _note.formattedDate,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                    ),
                    const SizedBox(width: 16),
                    const Icon(Icons.schedule, size: 13, color: Color(0xFF94A3B8)),
                    const SizedBox(width: 5),
                    Text(
                      _note.formattedDuration,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                    ),
                  ],
                ),
                if (_note.location.trim().isEmpty &&
                    _note.leader.trim().isEmpty &&
                    _note.notetaker.trim().isEmpty &&
                    _note.participants.trim().isEmpty) ...[
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: _editMeetingInfo,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F1115),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF262A34)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.add_circle_outline, size: 13, color: Color(0xFF10B981)),
                          const SizedBox(width: 6),
                          Text(
                            tr.addMeetingInfoBtn,
                            style: const TextStyle(color: Color(0xFF10B981), fontSize: 11.5, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // INFORMASI TAMBAHAN RAPAT (Card Elegan & Rapi Sejajar Kolom)
          if (_note.location.trim().isNotEmpty ||
              _note.leader.trim().isNotEmpty ||
              _note.notetaker.trim().isNotEmpty ||
              _note.participants.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF181B21),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: Color(0xFF10B981),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            tr.sectionMeetingInfo,
                            style: const TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ],
                      ),
                      InkWell(
                        onTap: _editMeetingInfo,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Row(
                            children: [
                              const Icon(Icons.edit_outlined, size: 13, color: Color(0xFF10B981)),
                              const SizedBox(width: 4),
                              Text(tr.edit, style: const TextStyle(color: Color(0xFF10B981), fontSize: 11.5, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_note.location.trim().isNotEmpty)
                    _buildMetaRow(Icons.place_outlined, tr.metaLocationLabel, _note.location.trim()),
                  if (_note.leader.trim().isNotEmpty)
                    _buildMetaRow(Icons.person_outline, tr.metaLeaderLabel, _note.leader.trim()),
                  if (_note.notetaker.trim().isNotEmpty)
                    _buildMetaRow(Icons.edit_note_rounded, tr.metaNotetakerLabel, _note.notetaker.trim()),
                  if (_note.participants.trim().isNotEmpty)
                    _buildMetaRow(Icons.groups_outlined, tr.metaParticipantsLabel, _note.participants.trim()),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          // DECISIONS CARD (Editable + Addable)
          _buildSectionHeader(
            tr.sectionDecisions,
            Icons.gavel_rounded,
            actionLabel: tr.add,
            actionIcon: Icons.add,
            onAction: () => _editOrAddDecision(),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF181B21),
              borderRadius: BorderRadius.circular(14),
            ),
            child: _note.decisions.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      tr.emptyDecisionsHint,
                      style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                    ),
                  )
                : Column(
                    children: List.generate(_note.decisions.length, (idx) {
                      final decision = _note.decisions[idx];
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _editOrAddDecision(index: idx),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7.0, horizontal: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                margin: const EdgeInsets.only(top: 2),
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF0F291E),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.check, size: 12, color: Color(0xFF10B981)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  decision,
                                  style: const TextStyle(
                                    color: Color(0xFFF1F5F9),
                                    fontSize: 14,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.edit_outlined, size: 14, color: Color(0xFF475569)),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
          ),

          const SizedBox(height: 16),

          // ACTION ITEMS & PIC CARD (Editable + Addable)
          _buildSectionHeader(
            tr.sectionActionItems,
            Icons.task_alt,
            actionLabel: tr.add,
            actionIcon: Icons.add,
            onAction: () => _editOrAddActionItem(),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF181B21),
              borderRadius: BorderRadius.circular(14),
            ),
            child: _note.actionItems.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                    child: Text(
                      tr.emptyActionItemsHint,
                      style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                    ),
                  )
                : Column(
                    children: List.generate(_note.actionItems.length, (idx) {
                      final item = _note.actionItems[idx];
                      return Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F1115),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _editOrAddActionItem(index: idx),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Checkbox(
                                    value: item.isCompleted,
                                    activeColor: const Color(0xFF10B981),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                                    onChanged: (val) {
                                      setState(() {
                                        item.isCompleted = val ?? false;
                                      });
                                      StorageService.saveNote(_note);
                                    },
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.task,
                                          style: TextStyle(
                                            color: item.isCompleted ? const Color(0xFF64748B) : const Color(0xFFF1F5F9),
                                            fontSize: 14,
                                            decoration: item.isCompleted ? TextDecoration.lineThrough : null,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF132238),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                'PIC: ${item.pic}',
                                                style: const TextStyle(
                                                  color: Color(0xFF38BDF8),
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                            if (item.deadline != '-')
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF241E3D),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  '${tr.waDeadlinePrefix}: ${item.deadline}',
                                                  style: const TextStyle(
                                                    color: Color(0xFFA5B4FC),
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ),
                                            if (item.isCompleted)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF0F291E),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  tr.statusDone,
                                                  style: const TextStyle(
                                                    color: Color(0xFF10B981),
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Padding(
                                    padding: EdgeInsets.only(top: 4),
                                    child: Icon(Icons.edit_outlined, size: 14, color: Color(0xFF475569)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
          ),

          const SizedBox(height: 16),

          // AGENDA RAPAT (Editable + Addable, Right Above Summary)
          _buildSectionHeader(
            tr.sectionAgenda,
            Icons.format_list_numbered_rounded,
            actionLabel: tr.add,
            actionIcon: Icons.add,
            onAction: () => _editOrAddAgenda(),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF181B21),
              borderRadius: BorderRadius.circular(14),
            ),
            child: _note.agenda.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      tr.emptyAgendaHint,
                      style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                    ),
                  )
                : Column(
                    children: List.generate(_note.agenda.length, (idx) {
                      final item = _note.agenda[idx];
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _editOrAddAgenda(index: idx),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7.0, horizontal: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${idx + 1}.',
                                style: const TextStyle(
                                  color: Color(0xFF10B981),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  item,
                                  style: const TextStyle(
                                    color: Color(0xFFF1F5F9),
                                    fontSize: 13.5,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.edit_outlined, size: 14, color: Color(0xFF475569)),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
          ),

          const SizedBox(height: 16),

          // SUMMARY CARD (Editable)
          _buildSectionHeader(
            tr.sectionSummary,
            Icons.notes,
            actionLabel: tr.edit,
            actionIcon: Icons.edit_outlined,
            onAction: _editSummary,
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF181B21),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              _note.summary.trim().isEmpty ? tr.emptySummaryHint : _note.summary.trim(),
              textAlign: TextAlign.justify,
              style: const TextStyle(
                color: Color(0xFFF1F5F9),
                fontSize: 14,
                height: 1.6,
              ),
            ),
          ),

          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildMiniAudioPlayer(AppStringsData tr) {
    final maxMs = _durationMs > 0 ? _durationMs.toDouble() : 1.0;
    final currentMs = _positionMs.toDouble().clamp(0.0, maxMs);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF181B21),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: _togglePlayPause,
            borderRadius: BorderRadius.circular(22),
            child: Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                color: Color(0xFF10B981),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      tr.originalAudioLabel,
                      style: const TextStyle(
                        color: Color(0xFFF1F5F9),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () => AudioExportService.showAudioExportSheet(context, _note),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF262A34),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.ios_share, size: 12, color: Color(0xFF38BDF8)),
                                const SizedBox(width: 4),
                                Text(
                                  tr.exportAudioPill,
                                  style: const TextStyle(
                                    color: Color(0xFFCBD5E1),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: _toggleBoost,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: _isBoosted ? const Color(0xFF0F291E) : const Color(0xFF262A34),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.volume_up_rounded,
                                  size: 12,
                                  color: _isBoosted ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  tr.boostPill,
                                  style: TextStyle(
                                    color: _isBoosted ? const Color(0xFF10B981) : const Color(0xFFCBD5E1),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: _cyclePlaybackSpeed,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: _playbackSpeed > 1.0 ? const Color(0xFF0F291E) : const Color(0xFF262A34),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              _formatSpeedLabel(_playbackSpeed),
                              style: TextStyle(
                                color: _playbackSpeed > 1.0 ? const Color(0xFF10B981) : const Color(0xFFF1F5F9),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                    activeTrackColor: const Color(0xFF10B981),
                    inactiveTrackColor: const Color(0xFF262A34),
                    thumbColor: const Color(0xFF10B981),
                  ),
                  child: Slider(
                    value: currentMs,
                    min: 0.0,
                    max: maxMs,
                    onChanged: (v) => _seekAudio(v),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatMs(_positionMs),
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5, fontFamily: 'monospace'),
                    ),
                    Text(
                      _formatMs(_durationMs),
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5, fontFamily: 'monospace'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiscussionFlowView(AppStringsData tr) {
    final text = _note.transcript.trim();
    final paragraphs = text.isEmpty
        ? <String>[]
        : text.split(RegExp(r'\n+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          if (_hasAudioFile) _buildMiniAudioPlayer(tr),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFF181B21),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.timeline, size: 16, color: Color(0xFF10B981)),
                    const SizedBox(width: 8),
                    Text(
                      tr.sectionTimeline,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.1,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (paragraphs.isEmpty)
                  Text(
                    tr.emptyTranscriptHint,
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
                  )
                else
                  ...paragraphs.map((pText) {
                    final sectionMatch = RegExp(r'^(\d+\.\s+[^:\n]{2,50}:)\s*(.*)$').firstMatch(pText);
                    if (sectionMatch != null) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: RichText(
                          textAlign: TextAlign.justify,
                          text: TextSpan(
                            style: const TextStyle(
                              color: Color(0xFFCBD5E1),
                              fontSize: 14,
                              height: 1.7,
                            ),
                            children: [
                              TextSpan(
                                text: '${sectionMatch.group(1)!} ',
                                style: const TextStyle(
                                  color: Color(0xFFF1F5F9),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              TextSpan(text: sectionMatch.group(2) ?? ''),
                            ],
                          ),
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        pText,
                        textAlign: TextAlign.justify,
                        style: const TextStyle(
                          color: Color(0xFFCBD5E1),
                          fontSize: 14,
                          height: 1.7,
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetaRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: const Color(0xFF10B981)),
          const SizedBox(width: 8),
          SizedBox(
            width: 105,
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
            ),
          ),
          const Text(' : ', style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: Color(0xFFF1F5F9),
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    String title,
    IconData icon, {
    String? actionLabel,
    IconData? actionIcon,
    VoidCallback? onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0, left: 4, right: 2),
      child: Row(
        children: [
          Icon(icon, size: 16, color: const Color(0xFF10B981)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.1,
                color: Color(0xFF94A3B8),
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: onAction,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (actionIcon != null) ...[
                      Icon(actionIcon, size: 14, color: const Color(0xFF10B981)),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      actionLabel,
                      style: const TextStyle(
                        color: Color(0xFF10B981),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
