import 'dart:convert';
import 'package:intl/intl.dart';
import '../l10n/app_strings.dart';

class ActionItem {
  String task;
  String pic;
  String deadline;
  bool isCompleted;

  ActionItem({
    required this.task,
    required this.pic,
    required this.deadline,
    this.isCompleted = false,
  });

  Map<String, dynamic> toJson() => {
        'task': task,
        'pic': pic,
        'deadline': deadline,
        'isCompleted': isCompleted,
      };

  factory ActionItem.fromJson(Map<String, dynamic> json) => ActionItem(
        task: json['task'] ?? '',
        pic: json['pic'] ?? 'Tim',
        deadline: json['deadline'] ?? '-',
        isCompleted: json['isCompleted'] ?? false,
      );
}

class MeetingNote {
  final String id;
  String title;
  final DateTime date;
  final int durationSeconds;
  final String? audioPath;
  List<String> agenda;
  String location;
  String leader;
  String notetaker;
  String participants;
  String summary;
  List<String> decisions;
  List<ActionItem> actionItems;
  String transcript;
  final String rawResponse;
  bool isDraft;

  MeetingNote({
    required this.id,
    required this.title,
    required this.date,
    required this.durationSeconds,
    this.audioPath,
    this.agenda = const [],
    this.location = '',
    this.leader = '',
    this.notetaker = '',
    this.participants = '',
    required this.summary,
    required this.decisions,
    required this.actionItems,
    required this.transcript,
    this.rawResponse = '',
    this.isDraft = false,
  });

  String get formattedDuration => AppStrings.current.formatDuration(durationSeconds);

  String get formattedDate {
    final tr = AppStrings.current;
    final pattern = tr.isEn ? 'MMM dd, yyyy, HH:mm' : 'dd MMMM yyyy, HH:mm';
    return DateFormat(pattern, tr.localeCode).format(date);
  }

  /// Nama file ekspor resmi (utuh di batas kata maks ~75 karakter + timestamp rapat agar rapi & Auto-Replace tetap aktif)
  String buildExportFileName(String ext) {
    final tr = AppStrings.current;
    final rawClean = title
        .replaceAll(RegExp(r'[^a-zA-Z0-9\s_-]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    String shortName;
    if (rawClean.isEmpty) {
      shortName = tr.exportFileFallbackName;
    } else if (rawClean.length <= 75) {
      shortName = rawClean;
    } else {
      final cut = rawClean.substring(0, 75);
      final lastUnderscore = cut.lastIndexOf('_');
      shortName = (lastUnderscore > 20) ? cut.substring(0, lastUnderscore) : cut;
    }
    final dateTag = DateFormat('yyyyMMdd_HHmm').format(date);
    return '${tr.exportFilePrefix}_${shortName}_$dateTag.$ext';
  }

  /// Format rapi, visual, dan keren siap dibagikan ke WhatsApp dengan ikon elegan
  String toWhatsAppFormat() {
    final tr = AppStrings.current;
    final buffer = StringBuffer();
    final datePattern = tr.isEn ? 'EEEE, MMM dd, yyyy - HH:mm' : 'EEEE, dd MMM yyyy - HH:mm';
    final dateStr = DateFormat(datePattern, tr.localeCode).format(date);

    buffer.writeln('📋 ${tr.waHeader(title)}');
    buffer.writeln('🗓️ $dateStr');
    buffer.writeln('⏱️ ${tr.waDurationLabel}: $formattedDuration');
    if (location.trim().isNotEmpty) {
      buffer.writeln('📍 ${tr.metaLocationLabel}: ${location.trim()}');
    }
    if (leader.trim().isNotEmpty) {
      buffer.writeln('👤 ${tr.metaLeaderLabel}: ${leader.trim()}');
    }
    if (notetaker.trim().isNotEmpty) {
      buffer.writeln('✍️ ${tr.metaNotetakerLabel}: ${notetaker.trim()}');
    }
    if (participants.trim().isNotEmpty) {
      buffer.writeln('👥 ${tr.metaParticipantsLabel}: ${participants.trim()}');
    }
    buffer.writeln('━━━━━━━━━━━━━━━━━━━━');
    buffer.writeln('━━━━━━━━━━━━━━━━━━━━');
    buffer.writeln('');

    if (agenda.isNotEmpty) {
      buffer.writeln('📌 ${tr.waAgendaHeader}');
      for (int i = 0; i < agenda.length; i++) {
        buffer.writeln('${i + 1}. ${agenda[i]}');
      }
      buffer.writeln('');
    }

    if (summary.trim().isNotEmpty) {
      buffer.writeln('📝 ${tr.waSummaryHeader}');
      buffer.writeln(summary.trim());
      buffer.writeln('');
    }

    if (decisions.isNotEmpty) {
      buffer.writeln('⚖️ ${tr.waDecisionsHeader}');
      for (int i = 0; i < decisions.length; i++) {
        buffer.writeln('${i + 1}. ${decisions[i]}');
      }
      buffer.writeln('');
    }

    if (actionItems.isNotEmpty) {
      buffer.writeln('✅ ${tr.waActionItemsHeader}');
      for (int i = 0; i < actionItems.length; i++) {
        final item = actionItems[i];
        final dl = item.deadline != '-' ? ' (${tr.waDeadlinePrefix}: ${item.deadline})' : '';
        final status = item.isCompleted ? ' ✅ [${tr.statusDone}]' : '';
        buffer.writeln('${i + 1}. [${item.pic}] ${item.task}$dl$status');
      }
      buffer.writeln('');
    }

    buffer.writeln('════════════════════');
    buffer.writeln('════════════════════');
    buffer.writeln(tr.waFooter);

    return buffer.toString();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'date': date.toIso8601String(),
        'durationSeconds': durationSeconds,
        'audioPath': audioPath,
        'agenda': agenda,
        'location': location,
        'leader': leader,
        'notetaker': notetaker,
        'participants': participants,
        'summary': summary,
        'decisions': decisions,
        'actionItems': actionItems.map((e) => e.toJson()).toList(),
        'transcript': transcript,
        'rawResponse': rawResponse,
        'isDraft': isDraft,
      };

  factory MeetingNote.fromJson(Map<String, dynamic> json) => MeetingNote(
        id: json['id'] ?? DateTime.now().millisecondsSinceEpoch.toString(),
        title: json['title'] ?? AppStrings.current.untitledMeeting,
        date: json['date'] != null
            ? DateTime.parse(json['date'])
            : DateTime.now(),
        durationSeconds: json['durationSeconds'] ?? 0,
        audioPath: json['audioPath'],
        agenda: (json['agenda'] as List<dynamic>?)
                ?.map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList() ??
            [],
        location: (json['location'] ?? '').toString(),
        leader: (json['leader'] ?? '').toString(),
        notetaker: (json['notetaker'] ?? '').toString(),
        participants: (json['participants'] ?? '').toString(),
        summary: json['summary'] ?? '',
        decisions: (json['decisions'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            [],
        actionItems: (json['actionItems'] as List<dynamic>?)
                ?.map((e) => ActionItem.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            [],
        transcript: json['transcript'] ?? '',
        rawResponse: json['rawResponse'] ?? '',
        isDraft: json['isDraft'] ?? false,
      );
}
