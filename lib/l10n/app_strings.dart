import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../services/storage_service.dart';

/// Centralized localization (English & Indonesian) with instant reactive switching.
class AppStrings {
  static const String langSystem = 'system';
  static const String langId = 'id';
  static const String langEn = 'en';

  static const String aiLangAuto = 'auto';
  static const String aiLangId = 'id';
  static const String aiLangEn = 'en';

  static final ValueNotifier<String> uiLocaleNotifier = ValueNotifier<String>(langEn);
  static String _appLanguageSetting = langSystem;

  static String get appLanguageSetting => _appLanguageSetting;
  static String get effectiveLang => uiLocaleNotifier.value;
  static bool get isEn => effectiveLang == langEn;
  static bool get isId => effectiveLang == langId;

  static AppStringsData get current => isEn ? _en : _id;

  /// Subscribe the calling widget to [uiLocaleNotifier] via [AppLocaleScope]
  /// and return the resolved strings directly without relying on MaterialApp's
  /// default [Localizations] delegate (which only includes 'en').
  static AppStringsData of(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<AppLocaleScope>();
    return current;
  }

  /// Resolve `'system'` against device locale; any non-Indonesian OS defaults to English.
  static String resolveLocale(String setting) {
    if (setting == langId) return langId;
    if (setting == langEn) return langEn;
    final systemLang = ui.PlatformDispatcher.instance.locale.languageCode.toLowerCase();
    return (systemLang == 'id' || systemLang == 'in') ? langId : langEn;
  }

  static Future<void> init() async {
    _appLanguageSetting = await StorageService.getAppLanguage();
    uiLocaleNotifier.value = resolveLocale(_appLanguageSetting);
  }

  static Future<void> setAppLanguage(String setting) async {
    _appLanguageSetting = setting;
    await StorageService.setAppLanguage(setting);
    uiLocaleNotifier.value = resolveLocale(setting);
  }

  static final AppStringsData _en = AppStringsData(isEn: true);
  static final AppStringsData _id = AppStringsData(isEn: false);
}

class AppLocaleScope extends InheritedNotifier<ValueNotifier<String>> {
  const AppLocaleScope({
    super.key,
    required ValueNotifier<String> notifier,
    required super.child,
  }) : super(notifier: notifier);
}

class AppStringsData {
  final bool isEn;

  const AppStringsData({required this.isEn});

  String get localeCode => isEn ? 'en' : 'id';

  // Common actions
  String get cancel => isEn ? 'Cancel' : 'Batal';
  String get save => isEn ? 'Save' : 'Simpan';
  String get delete => isEn ? 'Delete' : 'Hapus';
  String get edit => isEn ? 'Edit' : 'Ubah';
  String get add => isEn ? 'Add' : 'Tambah';
  String get close => isEn ? 'Close' : 'Tutup';
  String get open => isEn ? 'Open' : 'Buka';
  String get retry => isEn ? 'Retry' : 'Coba Lagi';
  String get retryNow => isEn ? 'Try Again' : 'Coba Lagi Sekarang';
  String get openSettings => isEn ? 'Open Settings' : 'Buka Pengaturan';
  String get clear => isEn ? 'Clear' : 'Bersihkan';
  String get share => isEn ? 'Share' : 'Bagikan';

  // Formats & defaults
  String get untitledMeeting => isEn ? 'Untitled Meeting' : 'Rapat Tanpa Judul';
  String get defaultNoteTitle => isEn ? 'Meeting Minutes' : 'Notulensi Rapat';
  String get defaultDraftTitle => isEn ? 'Draft Meeting Recording' : 'Draft Rekaman Rapat';
  String get defaultPicTeam => isEn ? 'Team' : 'Tim';
  String get importedAudioDefaultTitle => isEn ? 'Imported Audio' : 'Audio Impor';
  String get exportFilePrefix => isEn ? 'Minutes' : 'Notulensi';
  String get exportFileFallbackName => isEn ? 'Meeting' : 'Rapat';
  String get primaryAccountDefaultLabel => isEn ? 'Primary Account' : 'Akun Utama';
  String backupAccountLabel(int index) => isEn ? 'Backup $index' : 'Cadangan $index';
  String get primaryBadge => isEn ? 'Primary' : 'Utama';
  String backupBadge(int num) => isEn ? 'Backup #$num' : 'Cadangan #$num';
  String get statusDone => isEn ? 'Done' : 'Selesai';

  String formatDuration(int durationSeconds) {
    final hours = durationSeconds ~/ 3600;
    final minutes = (durationSeconds % 3600) ~/ 60;
    final seconds = durationSeconds % 60;
    if (isEn) {
      if (hours > 0) return '${hours}h ${minutes}m ${seconds}s';
      if (minutes > 0) return '${minutes}m ${seconds}s';
      return '${seconds}s';
    } else {
      if (hours > 0) return '${hours}j ${minutes}m ${seconds}d';
      if (minutes > 0) return '${minutes}m ${seconds}d';
      return '${seconds} detik';
    }
  }

  // Android foreground recording notification
  String get notifChannelName => isEn ? 'Meeting Audio Recording' : 'Perekaman Audio Rapat';
  String get notifTitle => isEn ? 'HERZnote is recording meeting' : 'HerzNote sedang merekam rapat';
  String get notifText => isEn
      ? 'Voice recording stays active in the background even when the screen is off.'
      : 'Rekaman suara tetap aktif di latar belakang walau layar mati.';

  // Home screen
  String get appSubtitle => isEn ? 'AI Meeting Minutes' : 'Notulensi Rapat AI';
  String get searchHint => isEn ? 'Search titles, decisions, or owners...' : 'Cari judul, keputusan, atau PIC...';
  String get closeSearchTooltip => isEn ? 'Close Search' : 'Tutup Pencarian';
  String get searchHistoryTooltip => isEn ? 'Search History' : 'Cari Riwayat';
  String get importAudioTooltip => isEn ? 'Import Audio' : 'Import Audio';
  String get settingsTooltip => isEn ? 'Settings' : 'Pengaturan';
  String get statusReady => 'Ready';
  String get statusApiKeyMissing => isEn ? 'API Key Not Set' : 'API Key Belum Diisi';
  String get startRecording => isEn ? 'Start Recording' : 'Mulai Rekam';
  String noSearchResults(String query) =>
      isEn ? 'No results found for "$query"' : 'Tidak ditemukan hasil untuk "$query"';
  String get emptyStateTitle => isEn ? 'No Meeting Minutes Yet' : 'Belum Ada Notulensi';
  String get emptyStateDesc => isEn
      ? 'Place your device near the speakers and tap "Start Recording" when the meeting begins, or import an audio file from the top menu.'
      : 'Posisikan perangkat di tengah meja dan tekan tombol "Mulai Rekam" saat rapat dimulai, atau impor file audio dari menu di atas.';

  String get draftBadgeText => isEn ? 'Draft - Ready to Process' : 'Draft - Menunggu Diproses';
  String get processBtn => isEn ? 'Process' : 'Proses';
  String get processNow => isEn ? 'Process Now' : 'Proses Sekarang';
  String get copyWaFormat => isEn ? 'Copy WhatsApp Format' : 'Salin Format WA';
  String get exportWordMenu => isEn ? 'Export Word (.docx)' : 'Ekspor Word (.docx)';
  String get exportPdfMenu => isEn ? 'Export PDF' : 'Ekspor PDF';
  String get exportAudioMenu => isEn ? 'Export / Share Audio' : 'Ekspor / Bagikan Audio';
  String decisionsCountBadge(int count) => isEn
      ? '$count ${count == 1 ? 'Decision' : 'Decisions'}'
      : '$count Keputusan';
  String actionItemsCountBadge(int count) => isEn
      ? '$count ${count == 1 ? 'Action Item' : 'Action Items'}'
      : '$count Action Items';

  String deleteConfirmTitle(bool isDraft) => isDraft
      ? (isEn ? 'Delete Draft?' : 'Hapus Draft?')
      : (isEn ? 'Delete Meeting Minutes?' : 'Hapus Notulensi?');
  String deleteConfirmBody(String title) => isEn
      ? '"$title" and its associated audio recording will be permanently deleted from this device.'
      : '"$title" beserta seluruh berkas audio fisiknya akan dihapus permanen dari HP.';
  String get deletePermanently => isEn ? 'Delete Permanently' : 'Hapus Bersih';
  String get deleteSuccess => isEn
      ? 'Meeting note and audio file permanently deleted.'
      : 'Data dan berkas audio berhasil dihapus bersih.';
  String get waCopied => isEn ? 'WhatsApp summary copied!' : 'Format WhatsApp berhasil disalin!';
  String get importFailedFile => isEn ? 'Failed to import audio file.' : 'File audio gagal diimpor.';
  String importFailedMsg(String err) => isEn ? 'Failed to import audio: $err' : 'Gagal mengimpor audio: $err';

  // Recording screen
  String get recordingScreenTitle => isEn ? 'Meeting Recording' : 'Perekaman Rapat';
  String get micPermissionDenied => isEn
      ? 'Microphone permission denied. Please enable microphone access in device settings.'
      : 'Izin mikrofon tidak diberikan. Silakan izinkan perekaman audio di pengaturan HP.';
  String get recordingTooShort => isEn
      ? 'Recording is too short (minimum 5 seconds) to generate meeting minutes.'
      : 'Durasi rekaman terlalu singkat (minimal 5 detik) untuk menyusun notulensi.';
  String get audioSaveFailed =>
      isEn ? 'Unable to save the audio recording file.' : 'File rekaman audio tidak dapat disimpan.';
  String get stepSavingAudio => isEn ? 'Saving audio recording...' : 'Menyimpan berkas audio...';
  String get stepPreparingAudio => isEn ? 'Preparing audio file...' : 'Menyiapkan berkas audio...';
  String get stepSendingAudio => isEn ? 'Sending audio for analysis...' : 'Mengirim audio untuk dianalisis...';
  String get statusRecordingSaved => isEn ? 'RECORDING SAVED' : 'REKAMAN TERSIMPAN';
  String get statusRecordingPaused => isEn ? 'PAUSED' : 'REKAMAN DIJEDA';
  String get statusRecordingActive => isEn ? 'RECORDING' : 'SEDANG MEREKAM';
  String get tipLowVolume => isEn
      ? 'Low audio level detected — move the device closer to speakers if possible.'
      : 'Suara terdeteksi pelan — dekatkan perangkat ke pembicara bila memungkinkan.';
  String get tipNormalVolume => isEn
      ? 'Place your device at the center of the table or near speakers for clearest capture.'
      : 'Posisikan perangkat di tengah meja atau dekat sumber suara untuk tangkapan audio optimal.';
  String get failedCreateMinutes => isEn ? 'Unable to Generate Minutes' : 'Gagal Membuat Notulensi';
  String get saveToDraft => isEn ? 'Save as Draft' : 'Simpan ke Draft';
  String get savedAsDraftMsg => isEn
      ? 'Recording saved as Draft. You can process it anytime.'
      : 'Rekaman disimpan ke Draft. Anda dapat memprosesnya kapan saja.';
  String get tryCreateMinutesAgain => isEn ? 'Retry Generating Minutes' : 'Coba Buat Notulensi Lagi';
  String get finishAndCreateMinutes => isEn ? 'Stop & Generate Minutes' : 'Selesai & Buat Notulensi';
  String get creatingMinutesTitle => isEn ? 'Generating Minutes...' : 'Menyusun Notulensi...';
  String get creatingMinutesDesc => isEn
      ? 'Analyzing the recording, filtering noise, and structuring key decisions and action items automatically.'
      : 'Sistem sedang menganalisis rekaman, menyaring percakapan, dan merangkum poin keputusan beserta tindak lanjutnya secara otomatis.';
  String get cancelAndBack => isEn ? 'Cancel & Go Back' : 'Batalkan & Kembali';
  String get apiKeyRequiredTitle => isEn ? 'API Key Required' : 'API Key Diperlukan';
  String get apiKeyRequiredDesc => isEn
      ? 'No Gemini API Key has been added yet. Add a free API Key so HERZnote can process your meeting audio.'
      : 'Anda belum mengisi API Key Gemini. Masukkan API Key agar HerzNote dapat memproses audio rapat Anda.';
  String get viewGuide => isEn ? 'View Guide' : 'Lihat Panduan';
  String exitRecordingTitle(bool canDraft) => canDraft
      ? (isEn ? 'Leave Recording?' : 'Keluar dari Rekaman?')
      : (isEn ? 'Discard Recording?' : 'Batalkan Rekaman?');
  String exitRecordingDesc(bool canDraft) => canDraft
      ? (isEn
          ? 'You can save this recording as a Draft to process later when connection is stable, or discard it permanently.'
          : 'Anda bisa menyimpan rekaman ini ke Draft untuk diproses nanti saat sinyal stabil, atau membuangnya permanen.')
      : (isEn
          ? 'The recorded meeting audio will be permanently discarded.'
          : 'Audio rapat yang telah direkam akan dibuang dan tidak diproses.');
  String get saveDraftBtn => isEn ? 'Save Draft' : 'Simpan Draft';
  String get discardBtn => isEn ? 'Discard' : 'Buang';

  // Processing screen
  String get processDraftTitle => isEn ? 'Process Draft' : 'Proses Draft';
  String get errNoApiKeyDraft => isEn
      ? 'No API Key configured. Please add an API Key in Settings and try again.'
      : 'API Key belum diatur. Silakan isi API Key di menu Pengaturan lalu coba lagi.';
  String get errDraftAudioMissing => isEn
      ? 'The audio file for this draft was not found on your device.'
      : 'Berkas audio untuk draft ini tidak ditemukan di penyimpanan perangkat.';
  String get keepInDraftAndBack => isEn ? 'Save to Draft & Go Back' : 'Simpan di Draft & Kembali';
  String get leaveInDraftAndBack => isEn ? 'Keep in Draft & Go Back' : 'Biarkan di Draft & Kembali';
  String get cannotProcessYet => isEn ? 'Processing Incomplete' : 'Belum Dapat Memproses';
  String get genericProcessError =>
      isEn ? 'An error occurred while processing the audio.' : 'Terjadi kendala saat memproses audio.';

  // Result screen
  String get resultTitle => isEn ? 'Meeting Minutes' : 'Hasil Notulensi';
  String get editTitleTooltip => isEn ? 'Edit Title' : 'Ubah Judul';
  String get tabMinutes => isEn ? 'Minutes' : 'Notulensi';
  String get tabDiscussionFlow => isEn ? 'Discussion Flow' : 'Alur Pembahasan';
  String get addMeetingInfoBtn => isEn
      ? '+ Add Meeting Info (Chair, Notetaker, Location)'
      : '+ Tambah Info Rapat (Pimpinan, Notulis, Lokasi)';
  String get sectionMeetingInfo => isEn ? 'MEETING INFO' : 'INFORMASI RAPAT';
  String get sectionDecisions => isEn ? 'MEETING DECISIONS' : 'KEPUTUSAN RAPAT';
  String get sectionActionItems => isEn ? 'ACTION ITEMS & OWNERS' : 'ACTION ITEMS & PENANGGUNG JAWAB';
  String get sectionAgenda => isEn ? 'MEETING AGENDA' : 'AGENDA RAPAT';
  String get sectionSummary => isEn ? 'EXECUTIVE SUMMARY' : 'RINGKASAN PEMBAHASAN';
  String get sectionTimeline => isEn ? 'DISCUSSION TIMELINE' : 'KRONOLOGI & ALUR RAPAT';
  String get emptyDecisionsHint =>
      isEn ? 'No decisions recorded yet. Tap Add to create one.' : 'Belum ada poin keputusan. Ketuk Tambah untuk menambahkan.';
  String get emptyActionItemsHint =>
      isEn ? 'No action items yet. Tap Add to assign a task.' : 'Belum ada action items. Ketuk Tambah untuk menambahkan tugas.';
  String get emptyAgendaHint =>
      isEn ? 'No agenda items yet. Tap Add to create one.' : 'Belum ada poin agenda. Ketuk Tambah untuk menambahkan.';
  String get emptySummaryHint => isEn ? 'No summary available.' : 'Tidak ada ringkasan pembahasan.';
  String get emptyTranscriptHint => isEn ? 'Discussion flow is unavailable.' : 'Alur pembahasan tidak tersedia.';
  String get originalAudioLabel => isEn ? 'Original Recording' : 'Rekaman Audio Asli';
  String get exportAudioPill => isEn ? 'Export' : 'Ekspor';
  String get boostPill => 'Boost';
  String get audioPlaybackError => isEn ? 'Unable to play this audio file.' : 'Tidak dapat memutar berkas audio.';

  String get metaLocationLabel => isEn ? 'Location / Platform' : 'Tempat / Media';
  String get metaLeaderLabel => isEn ? 'Meeting Chair' : 'Pimpinan Rapat';
  String get metaNotetakerLabel => isEn ? 'Notetaker' : 'Notulis';
  String get metaParticipantsLabel => isEn ? 'Attendees' : 'Peserta Hadir';
  String get meetingInfoSheetTitle => isEn ? 'Additional Meeting Info (Optional)' : 'Informasi Tambahan Rapat (Opsional)';
  String get meetingInfoSheetSubtitle => isEn
      ? 'Included in the header and signature block of exported Word & PDF files.'
      : 'Akan dicantumkan pada kop dan kolom tanda tangan Word & PDF.';
  String get metaLocationHint => isEn ? 'e.g. Conference Room B / Zoom' : 'Contoh: Ruang Rapat Lt. 2 / Zoom';
  String get metaLeaderHint => isEn ? 'e.g. Alex Morgan' : 'Bpk. Budi Santoso';
  String get metaNotetakerHint => isEn ? 'e.g. Sarah Lee' : 'Rina Lestari';
  String get attendeesFieldLabel => isEn ? 'Attendee List' : 'Daftar Peserta Hadir';
  String get attendeesHint => isEn ? 'Alex, Sarah, David, Maya' : 'Budi, Siti, Andi, Deni, Rina';

  String editAddAgendaTitle(bool isEdit) =>
      isEdit ? (isEn ? 'Edit Agenda Item' : 'Ubah Agenda Rapat') : (isEn ? 'Add Agenda Item' : 'Tambah Agenda Rapat');
  String get agendaFieldHint => isEn ? 'Enter discussion topic or agenda item...' : 'Tuliskan pokok bahasan atau agenda...';
  String get editTitleDialog => isEn ? 'Edit Meeting Title' : 'Ubah Judul Rapat';
  String editAddDecisionTitle(bool isEdit) =>
      isEdit ? (isEn ? 'Edit Decision' : 'Ubah Keputusan Rapat') : (isEn ? 'Add Decision' : 'Tambah Keputusan Rapat');
  String get decisionFieldHint => isEn ? 'Enter agreed decision...' : 'Tulis poin keputusan rapat...';
  String editAddActionTitle(bool isEdit) =>
      isEdit ? (isEn ? 'Edit Action Item' : 'Ubah Action Item') : (isEn ? 'Add Action Item' : 'Tambah Action Item');
  String get taskFieldLabel => isEn ? 'Task / Deliverable' : 'Tugas / Pekerjaan';
  String get picFieldLabel => isEn ? 'Owner (PIC)' : 'Penanggung Jawab (PIC)';
  String get picFieldHint => isEn ? 'e.g. Alex / Design Team' : 'Contoh: Budi / Tim Desain';
  String get deadlineFieldLabel => isEn ? 'Due Date (Optional)' : 'Batas Waktu (Opsional)';
  String get deadlineFieldHint => isEn ? 'e.g. This Friday / Nov 25' : 'Contoh: Jumat ini / 25 Nov';
  String get editSummaryDialog => isEn ? 'Edit Executive Summary' : 'Ubah Ringkasan';

  // Settings screen
  String get settingsTitle => isEn ? 'Settings' : 'Pengaturan';
  String get sectionLanguage => isEn ? 'LANGUAGE & AI OUTPUT' : 'BAHASA & OUTPUT AI';
  String get appLanguageLabel => isEn ? 'App Language' : 'Bahasa Aplikasi';
  String get appLanguageDesc => isEn
      ? 'Controls all menus, buttons, and exported documents'
      : 'Mengatur bahasa menu, tombol, dan dokumen ekspor';
  String get langOptionSystem => isEn ? 'System' : 'Sistem';
  String get langOptionEn => 'English';
  String get langOptionId => 'Indonesia';
  String get aiLanguageLabel => isEn ? 'AI Minutes Language' : 'Bahasa Hasil Notulensi AI';
  String get aiLanguageDesc => isEn
      ? 'Follows the spoken audio automatically, or locks output language'
      : 'Otomatis ikuti bahasa audio, atau pilih bahasa hasil tetap';
  String get aiLangOptionAuto => isEn ? 'Auto (Audio)' : 'Sesuai Audio';
  String get aiLangOptionEn => 'English';
  String get aiLangOptionId => 'Indonesia';

  String get sectionApiKey => 'GOOGLE GEMINI API KEY';
  String get guideButtonShort => isEn ? 'Guide' : 'Panduan';
  String get testAllBtn => isEn ? 'Test All' : 'Uji Semua';
  String get testingBtn => isEn ? 'Testing...' : 'Menguji...';
  String get apiKeyIntro => isEn
      ? 'Manage one or more API Keys from separate Google accounts. HERZnote automatically fails over to backup keys when quota limits are reached.'
      : 'Kelola satu atau beberapa API Key dari akun Google berbeda. Sistem akan beralih otomatis ke key cadangan apabila batas kuota tercapai.';
  String get makePrimaryTooltip => isEn ? 'Set as Primary' : 'Jadikan Utama';
  String get deleteKeyTooltip => isEn ? 'Delete API Key' : 'Hapus API Key';
  String get testKeyBtn => isEn ? 'Test' : 'Uji';
  String get testKeyBusy => isEn ? 'Testing...' : 'Uji...';
  String get testKeyConnected => isEn ? 'Connected' : 'Terhubung';
  String get accountLabelHint => isEn ? 'Account label (optional, e.g. Work Gmail)' : 'Label akun (opsional, mis. Gmail Kantor)';
  String get apiKeyInputHint => isEn ? 'Paste your Gemini API Key here...' : 'Tempel API Key Gemini di sini...';
  String get pasteTooltip => isEn ? 'Paste from Clipboard' : 'Tempel dari Clipboard';
  String get addBtn => isEn ? 'Add Key' : 'Tambahkan';
  String get addBackupKeyBtn => isEn ? 'Add Backup API Key' : 'Tambah API Key Cadangan';
  String get errEnterApiKey => isEn ? 'Please enter an API Key first.' : 'Masukkan API Key terlebih dahulu.';
  String get errMaskedApiKey =>
      isEn ? 'Invalid API Key. Paste the original key from Google AI Studio.' : 'API Key tidak valid. Tempel kunci asli dari Google AI Studio.';
  String get errDuplicateApiKey =>
      isEn ? 'This API Key is already in your list.' : 'API Key ini sudah terdaftar di daftar.';

  String get sectionAutoEngine => isEn ? 'AUTOMATIC AI ENGINE' : 'ENGINE AI OTOMATIS';
  String get autoEngineTitle => 'Routing & Auto-Fallback';
  String get autoEngineDesc => isEn
      ? 'HERZnote automatically selects the fastest engine and switches to backup routes seamlessly.'
      : 'HERZnote otomatis memilih engine tercepat dan berpindah jalur cadang secara otomatis.';

  String get sectionAudioQuality => isEn ? 'AUDIO RECORDING QUALITY' : 'KUALITAS REKAMAN AUDIO';
  String get quality16kTitle => isEn ? '16 kHz Mono (Recommended)' : '16 kHz Mono (Direkomendasikan)';
  String get quality16kDesc => isEn
      ? 'Optimized for human speech (.m4a ~14 MB/hr). Saves storage and uploads very fast.'
      : 'Optimal untuk suara percakapan manusia (.m4a ~14MB/jam). Hemat memori & sangat cepat diunggah.';
  String get quality44kTitle => '44.1 kHz Studio';
  String get quality44kDesc => isEn
      ? 'High fidelity for large conference rooms or many speakers (.m4a ~28 MB/hr).'
      : 'Kualitas tinggi untuk ruangan besar atau banyak peserta (.m4a ~28MB/jam).';

  String get sectionBackup => isEn ? 'BACKUP & RESTORE' : 'PENCADANGAN & PEMULIHAN';
  String get backupTitle => isEn ? 'Back Up History' : 'Cadangkan Riwayat (Backup)';
  String get backupSubtitle =>
      isEn ? 'Package all meeting minutes into a portable .json file' : 'Kemas semua notulensi ke berkas .json untuk disimpan/dipindah';
  String get restoreTitle => isEn ? 'Restore Data' : 'Pulihkan Data (Restore)';
  String get restoreSubtitle =>
      isEn ? 'Import a .json backup file with merge or replace options' : 'Pilih berkas .json cadangan dengan opsi gabungkan data';
  String get saveSettingsBtn => isEn ? 'Save Settings' : 'Simpan Pengaturan';
  String get settingsSavedMsg => isEn ? 'Settings saved.' : 'Pengaturan berhasil disimpan.';

  // API Key Guide Sheet
  String get guideTitle => isEn ? 'How to Create a Gemini API Key' : 'Panduan Buat API Key';
  String get guideSubtitle => isEn
      ? 'Follow these 6 simple steps to get a free key (no credit card required).'
      : 'Ikuti 6 langkah mudah berikut untuk membuat kunci gratis (tanpa kartu kredit).';
  String get openAiStudio => isEn ? 'Open Google AI Studio' : 'Buka Google AI Studio';
  String get copyLink => isEn ? 'Copy Link' : 'Salin Link';
  String get linkCopiedFallback => isEn
      ? 'Link copied. Please open it in your phone browser.'
      : 'Tautan disalin. Silakan buka di browser HP Anda.';
  String get aiStudioLinkCopied => isEn
      ? 'Link aistudio.google.com/apikey copied.'
      : 'Tautan aistudio.google.com/apikey disalin.';

  List<Map<String, String>> get guideSteps => isEn
      ? const [
          {
            'step': '1',
            'title': 'Open Google AI Studio',
            'desc': 'Tap the green "Open Google AI Studio" button above to launch Google\'s official page in your browser.',
          },
          {
            'step': '2',
            'title': 'Sign In with Google Account',
            'desc': 'Log in with your Google or Gmail account. If a terms prompt appears, accept it and tap Continue.',
          },
          {
            'step': '3',
            'title': 'Tap "Create API key"',
            'desc': 'On the dashboard, locate and tap the "Create API key" button.',
          },
          {
            'step': '4',
            'title': 'Create in a New Project',
            'desc': 'Select "Create API key in new project" for an isolated, clean quota allocation, then wait a moment for your key to appear.',
          },
          {
            'step': '5',
            'title': 'Copy Your Key',
            'desc': 'Tap "Copy" next to the generated key (usually starts with AIza... or AQ...).',
          },
          {
            'step': '6',
            'title': 'Paste into HERZnote',
            'desc': 'Return to HERZnote, tap the Paste icon in the API Key field, tap "Add Key", then tap "Save Settings".',
          },
        ]
      : const [
          {
            'step': '1',
            'title': 'Buka Halaman Google AI Studio',
            'desc': 'Tekan tombol hijau "Buka Google AI Studio" di atas untuk membuka halaman resmi Google di browser HP Anda.',
          },
          {
            'step': '2',
            'title': 'Masuk dengan Akun Gmail',
            'desc': 'Login memakai akun Google atau Gmail Anda seperti biasa. Jika muncul layar persetujuan syarat layanan, centang lalu tekan Lanjutkan.',
          },
          {
            'step': '3',
            'title': 'Tekan Tombol "Create API key"',
            'desc': 'Di halaman tersebut, cari lalu tekan tombol bertuliskan "Create API key".',
          },
          {
            'step': '4',
            'title': 'Pilih Buat di Project Baru',
            'desc': 'Pilih opsi "Create API key in new project" agar kuota penggunaan berdiri sendiri dan optimal, lalu tunggu beberapa saat hingga kode kunci muncul.',
          },
          {
            'step': '5',
            'title': 'Salin (Copy) Kode Kunci',
            'desc': 'Tekan tombol "Copy" di samping kode kunci yang muncul (biasanya diawali huruf AIza... atau AQ...).',
          },
          {
            'step': '6',
            'title': 'Tempel ke Aplikasi HERZnote',
            'desc': 'Kembali ke HERZnote, tekan ikon Tempel di kotak API Key, tekan "Tambahkan", lalu tekan tombol hijau "Simpan Pengaturan".',
          },
        ];

  String get importantNotesTitle => isEn ? 'Important Notes' : 'Catatan Penting';
  String get noteFreeLabel => isEn ? 'Free Tier' : 'Gratis';
  String get noteFreeText => isEn
      ? 'Creating a Google Gemini API Key is free and does not require a credit card.'
      : 'Pembuatan API Key Google tidak memungut biaya dan tidak meminta kartu kredit.';
  String get notePrivateLabel => isEn ? 'Private' : 'Rahasia';
  String get notePrivateText => isEn
      ? 'Keep your API Key confidential and never share it publicly.'
      : 'Jangan bagikan kode API Key Anda kepada pihak lain.';
  String get noteBackupLabel => isEn ? 'Backup Keys' : 'Cadangan';
  String get noteBackupText => isEn
      ? 'If daily quota runs out, repeat these steps using another Gmail account as a Backup Key.'
      : 'Jika kuota harian habis, ulangi langkah ini memakai akun Gmail lain sebagai API Key Cadangan.';
  String get gotItClose => isEn ? 'Got It, Close' : 'Mengerti, Tutup';

  // Welcome onboarding sheet
  String get welcomeTitle => isEn ? 'Welcome to HERZnote' : 'Selamat Datang di HERZnote';
  String get welcomeSubtitle => isEn
      ? 'Turn long meetings into structured minutes, decisions, and Word/PDF documents directly from your phone.'
      : 'Ubah rekaman rapat panjang menjadi notulensi terstruktur, daftar keputusan, serta dokumen Word & PDF langsung dari HP Anda.';
  String get welcomeFeature1Title => isEn ? 'Private & Stored On-Device' : 'Privat & Tersimpan di HP Anda';
  String get welcomeFeature1Desc => isEn
      ? 'Audio recordings and notes stay on your phone. Nothing is stored on third-party servers.'
      : 'Rekaman suara dan hasil notulensi disimpan lokal di perangkat tanpa server pihak ketiga.';
  String get welcomeFeature2Title => isEn ? 'Free via Your Own Gemini Key' : 'Gratis Pakai API Key Sendiri';
  String get welcomeFeature2Desc => isEn
      ? 'Connect a free Google AI Studio key in under a minute (no credit card needed).'
      : 'Hubungkan API Key gratis dari Google AI Studio dalam hitungan menit tanpa kartu kredit.';
  String get welcomeFeature3Title => isEn ? 'Global Multi-Language AI' : 'Dukungan Multi-Bahasa Global';
  String get welcomeFeature3Desc => isEn
      ? 'Supports English, Indonesian, or auto-matching spoken languages with instant DOCX, PDF, and WhatsApp exports.'
      : 'Mendukung rapat Bahasa Inggris, Indonesia, atau otomatis sesuai suara dengan ekspor cepat Word, PDF, & WA.';
  String get welcomeCtaGuide => isEn ? 'Get Free API Key (Step-by-Step Guide)' : 'Panduan Buat API Key Gratis';
  String get welcomeCtaSettings => isEn ? 'I Already Have an API Key' : 'Sudah Punya API Key? Masukkan';
  String get welcomeCtaSkip => isEn ? 'Explore App First' : 'Jelajahi Aplikasi Dulu';

  // WhatsApp & Document Export labels
  String waHeader(String title) => isEn
      ? '*MEETING MINUTES: ${title.toUpperCase()}*'
      : '*NOTULENSI RAPAT: ${title.toUpperCase()}*';
  String get waDurationLabel => isEn ? 'Duration' : 'Durasi Rekaman';
  String get waAgendaHeader => isEn ? '*AGENDA:*' : '*AGENDA RAPAT:*';
  String get waSummaryHeader => isEn ? '*EXECUTIVE SUMMARY:*' : '*RINGKASAN EKSEKUTIF:*';
  String get waDecisionsHeader => isEn ? '*DECISIONS:*' : '*KEPUTUSAN RAPAT:*';
  String get waActionItemsHeader => isEn ? '*ACTION ITEMS & OWNERS:*' : '*ACTION ITEMS & PIC:*';
  String get waDeadlinePrefix => isEn ? 'Due' : 'Deadline';
  String get waFooter => isEn ? '_Generated by HerzNote AI_' : '_Disusun otomatis oleh HerzNote AI_';

  String get docTopBrand => isEn ? 'HERZNOTE | OFFICIAL MEETING MINUTES' : 'HERZNOTE | NOTULENSI RAPAT RESMI';
  String get pdfTopBrand => isEn ? 'HERZNOTE | MEETING MINUTES' : 'HERZNOTE | NOTULENSI RAPAT';
  String get docFooterCredit => isEn
      ? 'Official meeting minutes generated by HerzNote AI'
      : 'Dokumen notulensi resmi disusun oleh HerzNote AI';
  String pdfPageOf(int page, int total) => isEn ? 'Page $page of $total' : 'Halaman $page dari $total';
  String get docDateLabel => isEn ? 'Date & Time' : 'Hari, Tanggal';
  String get docDurationLabel => isEn ? 'Duration' : 'Waktu / Durasi';
  String get docSectionAgenda => isEn ? 'MEETING AGENDA' : 'AGENDA RAPAT';
  String get docSectionSummary => isEn ? 'EXECUTIVE SUMMARY' : 'RINGKASAN PEMBAHASAN';
  String get docSectionDecisions => isEn ? 'MEETING DECISIONS' : 'KEPUTUSAN RAPAT';
  String get docSectionActions => isEn ? 'ACTION ITEMS & OWNERS' : 'ACTION ITEMS & PENANGGUNG JAWAB';
  String get docSectionTranscript => isEn ? 'DISCUSSION FLOW' : 'ALUR PEMBAHASAN';
  String get docColNo => 'No';
  String get docColTask => isEn ? 'Task / Deliverable' : 'Tugas / Pekerjaan';
  String get docColPic => 'PIC';
  String get docColDeadline => isEn ? 'Due Date' : 'Deadline';
  String get docColStatus => 'Status';
  String get signApprovedBy => isEn ? 'Approved by,' : 'Disetujui oleh,';
  String get signPreparedBy => isEn ? 'Prepared by,' : 'Dibuat oleh,';

  // PDF / Word / Audio Export Sheets
  String get pdfSheetTitle => isEn ? 'PDF Document' : 'Dokumen PDF';
  String get saveToDownloadsTitle => isEn ? 'Save to Downloads' : 'Simpan ke Folder Download';
  String get pdfSaveDesc => isEn
      ? 'Saved directly to device storage and ready to open'
      : 'Tersimpan langsung di HP dan bisa langsung dibuka';
  String get sharePdfTitle => isEn ? 'Share PDF' : 'Bagikan PDF';
  String get shareSheetDesc => isEn
      ? 'Send directly via WhatsApp, Email, or Google Drive'
      : 'Kirim langsung ke WhatsApp, Email, atau Drive';
  String savedToDownloadsMsg(String fileName) =>
      isEn ? 'Saved to Downloads: $fileName' : 'Tersimpan di Download: $fileName';
  String pdfProcessFailed(String err) => isEn ? 'Failed to process PDF: $err' : 'Gagal memproses PDF: $err';
  String pdfShareSubject(String title) => isEn ? 'Minutes: $title' : 'Notulensi: $title';
  String pdfShareText(String title) =>
      isEn ? 'PDF Meeting Minutes attachment: $title' : 'Lampiran dokumen PDF Notulensi Rapat: $title';
  String get openPdfWithChooser => isEn ? 'Open PDF with' : 'Buka PDF dengan';

  String get docxSheetTitle => isEn ? 'Export Word Document (.docx)' : 'Ekspor Dokumen Word (.docx)';
  String get docxSheetSubtitle => isEn
      ? 'Clean, print-ready format compatible with Microsoft Word & WPS.'
      : 'Format standar rapi siap cetak dan mudah diedit di Microsoft Word & WPS.';
  String get docxSaveDesc => isEn
      ? 'Saved in device storage for quick access'
      : 'Tersimpan di memori HP agar mudah dibuka';
  String get shareDocxTitle => isEn ? 'Share Document (.docx)' : 'Bagikan Dokumen (.docx)';
  String get shareDocxDesc => isEn
      ? 'Send via WhatsApp, Email, Telegram, etc.'
      : 'Kirim via WhatsApp, Email, Telegram, dll.';
  String docxSaveFailed(String err) => isEn ? 'Failed to save Word doc: $err' : 'Gagal menyimpan Word: $err';
  String docxShareFailed(String err) => isEn ? 'Failed to share Word doc: $err' : 'Gagal membagikan Word: $err';
  String docxShareText(String title) => isEn ? 'Meeting Minutes document: $title' : 'Dokumen Notulensi Rapat: $title';
  String get docxCompressFailed =>
      isEn ? 'Failed to package Word document structure' : 'Gagal mengompresi struktur dokumen Word';
  String get openDocxWithChooser => isEn ? 'Open Word document with' : 'Buka Dokumen Word dengan';

  String get audioNotFound =>
      isEn ? 'Audio recording file not found on this device.' : 'Berkas rekaman audio tidak ditemukan di perangkat.';
  String get audioSheetTitle => isEn ? 'Export Original Audio' : 'Ekspor Berkas Audio Asli';
  String get audioCopyingMsg =>
      isEn ? 'Copying audio file to Downloads...' : 'Menyalin berkas audio ke folder Download...';
  String audioSavedMsg(String fileName) =>
      isEn ? 'Audio saved to Downloads: $fileName' : 'Audio disimpan ke Download: $fileName';
  String audioExportSaveFailed(String err) => isEn ? 'Failed to save audio: $err' : 'Gagal menyimpan audio: $err';
  String get audioSaveDesc => isEn
      ? 'Recommended for large recordings so you can transfer easily'
      : 'Direkomendasikan untuk file rekaman besar agar mudah dipindahkan';
  String get audioShareTitle => isEn ? 'Share to Another App' : 'Bagikan ke Aplikasi Lain';
  String get audioShareDesc => isEn
      ? 'Send via Quick Share, Google Drive, Telegram, etc.'
      : 'Kirim via Quick Share, Google Drive, Telegram, atau lainnya';
  String audioShareText(String title) => isEn ? 'Meeting Audio Recording: $title' : 'Rekaman Audio Rapat: $title';
  String audioShareFailed(String err) => isEn ? 'Failed to share audio: $err' : 'Gagal membagikan audio: $err';

  // Backup & Restore
  String get backupEmptyMsg =>
      isEn ? 'No meeting minutes available to back up yet.' : 'Belum ada riwayat notulensi untuk dicadangkan.';
  String get backupSheetTitle => isEn ? 'Back Up Meeting History' : 'Cadangkan Riwayat Notulensi';
  String backupSheetDesc(int count) => isEn
      ? 'Packaging $count meeting ${count == 1 ? 'note' : 'notes'} into a portable backup file (.json).'
      : 'Mengemas $count notulensi ke dalam berkas cadangan resmi (.json).';
  String get backupSavedDesc =>
      isEn ? 'Safely stored in internal Downloads folder' : 'Aman disimpan di memori internal HP';
  String backupSavedToast(String name) =>
      isEn ? 'Backup saved to Downloads: $name' : 'Cadangan disimpan ke Download: $name';
  String backupSaveFailed(String err) => isEn ? 'Failed to save backup: $err' : 'Gagal menyimpan cadangan: $err';
  String get backupShareSubject => isEn ? 'HERZnote Meeting Backup' : 'Cadangan Notulensi HERZnote';
  String backupShareText(int count) => isEn
      ? 'HERZnote meeting minutes backup file ($count ${count == 1 ? 'note' : 'notes'}).'
      : 'Berkas cadangan riwayat notulensi HERZnote ($count rapat).';
  String get backupShareBtn => isEn ? 'Share Backup File (.json)' : 'Bagikan Berkas Cadangan (.json)';
  String get backupShareDesc => isEn
      ? 'Send to another phone via WhatsApp, Google Drive, Email, etc.'
      : 'Kirim ke HP lain via WA, Google Drive, Email, dll.';
  String backupShareFailed(String err) => isEn ? 'Failed to share backup: $err' : 'Gagal membagikan cadangan: $err';
  String get restoreInvalidFormat => isEn
      ? 'Invalid format. Please choose an official HERZnote backup file (.json).'
      : 'Format tidak valid. Pilih berkas cadangan resmi HERZnote (.json).';
  String get restoreEmptyData => isEn
      ? 'The selected backup file contains no restorable meeting notes.'
      : 'Berkas cadangan tidak memuat data notulensi yang dapat dipulihkan.';
  String get restoreDialogTitle => isEn ? 'Restore Meeting Minutes' : 'Pulihkan Notulensi';
  String restoreFoundCount(int count) => isEn
      ? 'Found $count meeting ${count == 1 ? 'note' : 'notes'} in this backup file.'
      : 'Ditemukan $count notulensi dalam berkas cadangan.';
  String get restoreChooseMethod => isEn ? 'Choose a restore method:' : 'Pilih metode pemulihan data:';
  String get restoreMergeTitle => isEn ? 'Merge (Recommended)' : 'Gabungkan (Disarankan)';
  String get restoreMergeDesc => isEn
      ? 'Imports backup notes without deleting existing history on this phone.'
      : 'Menambahkan data cadangan tanpa menghapus riwayat notulensi yang ada di HP sekarang.';
  String get restoreReplaceTitle => isEn ? 'Replace All Data' : 'Ganti Semua Data';
  String get restoreReplaceDesc => isEn
      ? 'Deletes current history on this phone and replaces it with the backup.'
      : 'Menghapus riwayat yang ada di HP saat ini dan menggantinya dengan data cadangan.';
  String restoreSuccessReplace(int count) => isEn
      ? 'Successfully restored $count meeting ${count == 1 ? 'note' : 'notes'}.'
      : 'Berhasil memulihkan $count notulensi.';
  String restoreSuccessMerge(int added, int updated) => isEn
      ? 'Restore complete: $added new added, $updated updated.'
      : 'Pemulihan selesai: $added notulensi baru ditambahkan, $updated diperbarui.';
  String restoreFailedMsg(String err) => isEn ? 'Failed to restore backup: $err' : 'Gagal memulihkan cadangan: $err';

  // Gemini service progress & error messages
  String get aiErrEmptyKey => isEn ? 'API Key is empty.' : 'API Key kosong.';
  String get aiErrCorruptKey =>
      isEn ? 'Corrupted API Key. Tap Replace Key & paste again.' : 'API Key rusak. Klik Ganti Key & tempel ulang.';
  String get aiErrTimeout => isEn ? 'Connection timed out. Check your internet.' : 'Koneksi timeout. Cek internet.';
  String get aiErrNoInternet => isEn ? 'No internet connection.' : 'Tidak ada koneksi internet.';
  String get aiErrInvalidKey => isEn ? 'Invalid API Key.' : 'API Key tidak valid.';
  String get aiErrForbidden => isEn ? 'API Key access denied (403).' : 'Akses API Key ditolak (403).';
  String aiErrServerBusy(int code) =>
      isEn ? 'Gemini server is busy ($code).' : 'Server Gemini sedang sibuk ($code).';

  String get aiNoKeyConfigured =>
      isEn ? 'API Key not set. Please configure it in Settings.' : 'API Key belum diisi. Silakan atur di menu Pengaturan.';
  String get aiAudioMissing => isEn ? 'Audio recording file not found.' : 'File rekaman audio tidak ditemukan.';
  String get aiProgChecking => isEn ? 'Checking audio file...' : 'Memeriksa berkas audio...';
  String get aiProgCompressing =>
      isEn ? 'Compressing WAV to M4A for faster upload...' : 'Mengompresi audio WAV ke M4A agar unggah lebih cepat...';
  String get aiProgSplitting =>
      isEn ? 'Preparing audio segments for long meeting...' : 'Menyiapkan segmen audio untuk rapat berdurasi panjang...';
  String get aiProgContainer => isEn ? 'Optimizing audio container...' : 'Menyiapkan kontainer audio...';
  String get aiProgFormatting =>
      isEn ? 'Structuring minutes, decisions, & action items...' : 'Menyusun notulensi, keputusan, & action items...';
  String aiPartPrefix(int part, int total) => isEn ? 'Part $part/$total: ' : 'Bagian $part/$total: ';
  String aiPreparingNextPart(int nextPart, int total) =>
      isEn ? 'Preparing part $nextPart/$total...' : 'Menyiapkan bagian $nextPart/$total...';
  String get aiNoSpeechDetected => isEn
      ? 'No clear spoken conversation was detected in this recording.'
      : 'Tidak ada percakapan yang terdeteksi dalam rekaman audio ini.';
  String aiMergingParts(int total) => isEn
      ? 'Combining $total parts into cohesive minutes...'
      : 'Menggabungkan $total bagian menjadi notulensi utuh...';
  String aiProgPreparingUpload(String prefix) =>
      isEn ? '${prefix}Preparing audio file...' : '${prefix}Menyiapkan berkas audio...';
  String aiProgAnalyzing(String prefix) =>
      isEn ? '${prefix}Analyzing conversation...' : '${prefix}Menganalisis percakapan...';
  String aiProgFallback(String prefix, int keyNum, int modelNum) => isEn
      ? '${prefix}Switching to backup route ($keyNum.$modelNum)...'
      : '${prefix}Mengalihkan ke jalur cadangan ($keyNum.$modelNum)...';
  String aiProgNextKey(String prefix, int prevKey, int nextKey) => isEn
      ? '${prefix}Account #$prevKey quota reached, switching to Account #$nextKey...'
      : '${prefix}Kuota akun #$prevKey penuh, beralih ke akun #$nextKey...';
  String get aiGenericProcessFail =>
      isEn ? 'Failed to process audio. Please try again.' : 'Gagal memproses audio. Silakan coba lagi.';
  String get aiAllKeysInvalid => isEn
      ? 'All saved API Keys are invalid or rejected by the server. Please verify them in Settings.'
      : 'Semua API Key yang tersimpan tidak valid atau ditolak server. Periksa kembali di menu Pengaturan.';
  String aiUploadingPct(String prefix, int pct) =>
      isEn ? '${prefix}Uploading audio ($pct%)...' : '${prefix}Mengunggah audio ($pct%)...';
  String get aiStartUploadFailed =>
      isEn ? 'Failed to initialize AI audio upload session.' : 'Gagal memulai sesi unggah audio ke server AI.';
  String get aiUploadFailed => isEn ? 'Failed to upload audio file.' : 'Gagal mengunggah berkas audio.';
  String get aiUploadInvalidResp => isEn ? 'Invalid upload response from server.' : 'Respons unggah audio tidak valid.';
  String aiServerIndexing(String prefix) =>
      isEn ? '${prefix}Preparing audio on AI server...' : '${prefix}Menyiapkan audio di server AI...';
  String get aiServerFailedAudio =>
      isEn ? 'AI server failed to process this audio file.' : 'Server AI gagal memproses berkas audio ini.';
  String get aiRequestTimeout =>
      isEn ? 'Request timed out (300 seconds).' : 'Permintaan melebihi batas waktu (300 detik).';
  String get aiNoResult =>
      isEn ? 'No analysis output was returned for this audio.' : 'Sistem tidak menerima hasil analisis untuk audio ini.';
  String aiHttpError(int code) => isEn ? 'HTTP Error $code' : 'Kode HTTP $code';

  String aiRetryInHm(String hh, String mm, int hours, int mins) => isEn
      ? 'around $hh:$mm (in ${hours}h ${mins}m)'
      : 'sekitar pukul $hh.$mm ($hours jam $mins menit lagi)';
  String aiRetryInMin(String hh, String mm, int mins) =>
      isEn ? 'in about $mins min ($hh:$mm)' : 'sekitar $mins menit lagi (pukul $hh.$mm)';
  String aiRetryInSec(int secs) => isEn ? 'in about $secs seconds' : 'sekitar $secs detik lagi';

  String aiQuotaExhausted(String resetInfo, int keyCount) {
    if (isEn) {
      final advice = keyCount <= 1
          ? ' You can save this recording as a Draft or add a backup API Key from another Google account in Settings.'
          : ' You can save this recording as a Draft and process it again later.';
      return 'All AI processing quota for today has been reached across your API Keys and backup models. Daily quota resets automatically $resetInfo.$advice';
    }
    final advice = keyCount <= 1
        ? ' Anda dapat menyimpan rekaman ke Draft atau menambahkan API Key cadangan dari akun Gmail lain di Pengaturan.'
        : ' Anda dapat menyimpan rekaman ke Draft untuk diproses kembali nanti.';
    return 'Mohon maaf, seluruh kuota pemrosesan AI untuk hari ini telah tercapai pada semua API Key dan model cadangan. Kuota harian akan direset otomatis $resetInfo.$advice';
  }

  String get aiErrConnectionLost => isEn
      ? 'Internet connection was lost while processing audio. Please check your signal and tap Try Again.'
      : 'Koneksi internet terputus saat memproses audio. Pastikan sinyal stabil lalu tekan Coba Lagi.';
  String get aiErrOverloaded => isEn
      ? 'AI servers are experiencing high demand right now. Please try again in a moment.'
      : 'Server AI sedang mengalami lonjakan trafik sementara. Silakan coba lagi sebentar lagi.';
  String get aiErrKeyCheckSettings => isEn
      ? 'Invalid API Key. Please check your key in Settings.'
      : 'API Key tidak valid. Silakan periksa kembali di menu Pengaturan.';
  String get aiFallbackDecisionText => isEn
      ? 'Analysis output is available in the summary below.'
      : 'Hasil analisis dapat dilihat pada ringkasan di bawah.';
}
