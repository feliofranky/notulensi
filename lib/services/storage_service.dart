import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/app_strings.dart';
import '../models/meeting_note.dart';
import 'gemini_service.dart';

class ApiKeyEntry {
  final String id;
  final String label;
  final String key;

  ApiKeyEntry({
    required this.id,
    required this.label,
    required this.key,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'key': key,
      };

  factory ApiKeyEntry.fromJson(Map<String, dynamic> json) {
    return ApiKeyEntry(
      id: (json['id'] ?? DateTime.now().microsecondsSinceEpoch.toString()).toString(),
      label: (json['label'] ?? 'API Key').toString(),
      key: (json['key'] ?? '').toString(),
    );
  }
}

class StorageService {
  static const String _keyApiKey = 'gemini_api_key';
  static const String _keyApiKeys = 'gemini_api_keys_v2';
  static const String _keyModel = 'gemini_model';
  static const String _keySampleRate = 'audio_sample_rate';
  static const String _keyNotes = 'meeting_notes_v1';
  static const String _keyAppLanguage = 'app_language_v1';
  static const String _keyAiLanguage = 'ai_output_language_v1';
  static const String _keyOnboardingSeen = 'onboarding_seen_v1';

  static const String defaultModel = 'gemini-3.5-flash-lite';

  static String _sanitizeKey(String raw) {
    return raw.replaceAll(RegExp(r'\s+'), '').trim();
  }

  /// Ambil daftar seluruh API Key yang tersimpan (dengan migrasi otomatis dari key tunggal lama)
  static Future<List<ApiKeyEntry>> getApiKeyEntries() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_keyApiKeys);

    if (jsonStr != null && jsonStr.isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(jsonStr);
        final list = decoded
            .map((e) => ApiKeyEntry.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.key.isNotEmpty && !e.key.contains('•'))
            .toList();
        if (list.isNotEmpty) return list;
      } catch (_) {}
    }

    // Migrasi otomatis dari format key tunggal lama agar key user tidak hilang
    final legacyKey = _sanitizeKey(prefs.getString(_keyApiKey) ?? '');
    if (legacyKey.isNotEmpty && !legacyKey.contains('•')) {
      final migrated = [
        ApiKeyEntry(
          id: 'primary',
          label: AppStrings.current.primaryAccountDefaultLabel,
          key: legacyKey,
        ),
      ];
      await saveApiKeyEntries(migrated);
      return migrated;
    }

    return [];
  }

  /// Simpan daftar Multi-API Key (sekaligus sinkronisasi key utama untuk kompatibilitas)
  static Future<void> saveApiKeyEntries(List<ApiKeyEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    final validEntries = entries
        .map((e) => ApiKeyEntry(
              id: e.id,
              label: e.label.trim().isEmpty ? 'API Key' : e.label.trim(),
              key: _sanitizeKey(e.key),
            ))
        .where((e) => e.key.isNotEmpty && !e.key.contains('•'))
        .toList();

    await prefs.setString(
      _keyApiKeys,
      jsonEncode(validEntries.map((e) => e.toJson()).toList()),
    );

    if (validEntries.isNotEmpty) {
      await prefs.setString(_keyApiKey, validEntries.first.key);
    } else {
      await prefs.remove(_keyApiKey);
    }
    GeminiService.clearQuotaCooldowns();
  }

  /// Ambil seluruh raw string API Key aktif secara berurutan
  static Future<List<String>> getApiKeys() async {
    final entries = await getApiKeyEntries();
    return entries.map((e) => e.key).toList();
  }

  // API Key utama (kompatibilitas pengecekan cepat di HomeScreen)
  static Future<String> getApiKey() async {
    final keys = await getApiKeys();
    return keys.isNotEmpty ? keys.first : '';
  }

  static Future<void> setApiKey(String key) async {
    final clean = _sanitizeKey(key);
    if (clean.contains('•')) return; // Never overwrite valid key with masked bullets
    final entries = await getApiKeyEntries();
    if (clean.isEmpty) {
      if (entries.isNotEmpty) {
        entries.removeAt(0);
        await saveApiKeyEntries(entries);
      }
      return;
    }
    if (entries.isEmpty) {
      await saveApiKeyEntries([
        ApiKeyEntry(id: 'primary', label: AppStrings.current.primaryAccountDefaultLabel, key: clean),
      ]);
    } else {
      entries[0] = ApiKeyEntry(
        id: entries[0].id,
        label: entries[0].label,
        key: clean,
      );
      await saveApiKeyEntries(entries);
    }
  }

  // Model
  static Future<String> getModel() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyModel) ?? defaultModel;
  }

  static Future<void> setModel(String model) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyModel, model);
  }

  // Sample Rate
  static Future<int> getSampleRate() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_keySampleRate) ?? 16000;
  }

  static Future<void> setSampleRate(int rate) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keySampleRate, rate);
  }

  // App UI Language ('system', 'id', 'en')
  static Future<String> getAppLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyAppLanguage) ?? 'system';
  }

  static Future<void> setAppLanguage(String lang) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAppLanguage, lang);
  }

  // AI Output Language ('auto', 'id', 'en')
  static Future<String> getAiLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyAiLanguage) ?? 'auto';
  }

  static Future<void> setAiLanguage(String lang) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAiLanguage, lang);
  }

  // Onboarding flag
  static Future<bool> hasSeenOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyOnboardingSeen) ?? false;
  }

  static Future<void> setOnboardingSeen([bool seen = true]) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyOnboardingSeen, seen);
  }

  // Meeting Notes
  static Future<List<MeetingNote>> loadNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonString = prefs.getString(_keyNotes);
    if (jsonString == null || jsonString.isEmpty) {
      return [];
    }
    try {
      final List<dynamic> list = jsonDecode(jsonString);
      return list.map((item) => MeetingNote.fromJson(Map<String, dynamic>.from(item))).toList();
    } catch (e) {
      return [];
    }
  }

  static Future<void> saveNote(MeetingNote note) async {
    final notes = await loadNotes();
    final index = notes.indexWhere((n) => n.id == note.id);
    if (index >= 0) {
      notes[index] = note;
    } else {
      notes.insert(0, note);
    }
    await _saveAllNotes(notes);
  }

  static Future<void> deleteNote(String id) async {
    final notes = await loadNotes();
    final index = notes.indexWhere((n) => n.id == id);
    if (index >= 0) {
      final note = notes[index];
      // Hapus berkas fisik rekaman audio dari storage HP agar bersih tuntas
      if (note.audioPath != null && note.audioPath!.isNotEmpty) {
        try {
          final file = File(note.audioPath!);
          if (await file.exists()) {
            await file.delete();
          }
        } catch (_) {}
      }
      notes.removeAt(index);
      await _saveAllNotes(notes);
    }
  }

  static Future<void> saveAllNotes(List<MeetingNote> notes) async {
    await _saveAllNotes(notes);
  }

  static Future<void> _saveAllNotes(List<MeetingNote> notes) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = notes.map((n) => n.toJson()).toList();
    await prefs.setString(_keyNotes, jsonEncode(jsonList));
  }
}
