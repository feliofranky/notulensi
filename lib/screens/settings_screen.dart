import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/app_strings.dart';
import '../services/backup_service.dart';
import '../services/gemini_service.dart';
import '../services/storage_service.dart';
import '../widgets/api_key_guide_sheet.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _labelController = TextEditingController();
  final TextEditingController _apiKeyController = TextEditingController();

  List<ApiKeyEntry> _apiKeyEntries = [];
  bool _showAddForm = false;
  int _selectedSampleRate = 16000;
  String _selectedAppLanguage = AppStrings.langSystem;
  String _selectedAiLanguage = AppStrings.aiLangAuto;
  bool _isLoading = true;

  // Status uji koneksi per entry ID
  final Map<String, bool> _testingIds = {};
  final Map<String, bool?> _testSuccessById = {};
  final Map<String, String?> _testStatusById = {};
  bool _isTestingAll = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _labelController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  /// Ekstrak API Key bersih secara cerdas (menangani spasi/enter atau copy 2 baris sekaligus)
  String _extractCleanKey(String input) {
    final lines = input
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    for (final line in lines) {
      if (line.startsWith('AQ.') || line.startsWith('AIza')) {
        return line.replaceAll(RegExp(r'\s+'), '');
      }
    }
    return input.replaceAll(RegExp(r'\s+'), '').trim();
  }

  /// Sensor API Key hanya untuk tampilan: 10 karakter awal + titik tebal
  String _maskApiKey(String key) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.length <= 10) {
      return '•' * trimmed.length;
    }
    final prefix = trimmed.substring(0, 10);
    return '$prefix••••••••••••••••••••••••';
  }

  Future<void> _loadSettings() async {
    final entries = await StorageService.getApiKeyEntries();
    final rate = await StorageService.getSampleRate();
    final appLang = await StorageService.getAppLanguage();
    final aiLang = await StorageService.getAiLanguage();

    if (mounted) {
      setState(() {
        _apiKeyEntries = entries;
        _showAddForm = entries.isEmpty;
        _selectedSampleRate = rate;
        _selectedAppLanguage = appLang;
        _selectedAiLanguage = aiLang;
        _isLoading = false;
      });
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final pasted = _extractCleanKey(data?.text ?? '');
    if (pasted.isNotEmpty) {
      _apiKeyController.text = pasted;
      setState(() {});
    }
  }

  void _addPendingKeyToList({bool showFeedback = true}) {
    final tr = AppStrings.current;
    final cleanKey = _extractCleanKey(_apiKeyController.text);
    if (cleanKey.isEmpty) {
      if (showFeedback && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF26191B),
            content: Text(tr.errEnterApiKey),
          ),
        );
      }
      return;
    }

    if (cleanKey.contains('•')) {
      if (showFeedback && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF26191B),
            content: Text(tr.errMaskedApiKey),
          ),
        );
      }
      return;
    }

    final duplicate = _apiKeyEntries.any((e) => e.key == cleanKey);
    if (duplicate) {
      if (showFeedback && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF26191B),
            content: Text(tr.errDuplicateApiKey),
          ),
        );
      }
      return;
    }

    final nextIndex = _apiKeyEntries.length + 1;
    final labelInput = _labelController.text.trim();
    final label = labelInput.isNotEmpty
        ? labelInput
        : (nextIndex == 1 ? tr.primaryAccountDefaultLabel : tr.backupAccountLabel(nextIndex));

    final entry = ApiKeyEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      label: label,
      key: cleanKey,
    );

    FocusScope.of(context).unfocus();
    setState(() {
      _apiKeyEntries.add(entry);
      _labelController.clear();
      _apiKeyController.clear();
      _showAddForm = false;
    });
  }

  Future<void> _testSingleEntry(ApiKeyEntry entry) async {
    setState(() {
      _testingIds[entry.id] = true;
      _testSuccessById[entry.id] = null;
      _testStatusById[entry.id] = null;
    });

    try {
      await GeminiService.testApiKey(entry.key);
      if (mounted) {
        setState(() {
          _testSuccessById[entry.id] = true;
          _testStatusById[entry.id] = AppStrings.current.testKeyConnected;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _testSuccessById[entry.id] = false;
          _testStatusById[entry.id] = e.toString().replaceAll('Exception: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _testingIds[entry.id] = false;
        });
      }
    }
  }

  Future<void> _testAllEntries() async {
    if (_apiKeyEntries.isEmpty || _isTestingAll) return;
    setState(() => _isTestingAll = true);
    for (final entry in List<ApiKeyEntry>.from(_apiKeyEntries)) {
      await _testSingleEntry(entry);
    }
    if (mounted) {
      setState(() => _isTestingAll = false);
    }
  }

  void _promoteEntry(int index) {
    if (index <= 0 || index >= _apiKeyEntries.length) return;
    setState(() {
      final item = _apiKeyEntries.removeAt(index);
      _apiKeyEntries.insert(0, item);
    });
  }

  void _removeEntry(int index) {
    final removed = _apiKeyEntries[index];
    setState(() {
      _apiKeyEntries.removeAt(index);
      _testingIds.remove(removed.id);
      _testSuccessById.remove(removed.id);
      _testStatusById.remove(removed.id);
      if (_apiKeyEntries.isEmpty) {
        _showAddForm = true;
      }
    });
  }

  Future<void> _saveSettings() async {
    final tr = AppStrings.current;
    // Jika user langsung menekan Simpan saat masih ada key di kolom input, tambahkan otomatis
    if (_apiKeyController.text.trim().isNotEmpty) {
      _addPendingKeyToList(showFeedback: false);
    }

    await StorageService.saveApiKeyEntries(_apiKeyEntries);
    await StorageService.setSampleRate(_selectedSampleRate);
    await StorageService.setAiLanguage(_selectedAiLanguage);
    await AppStrings.setAppLanguage(_selectedAppLanguage);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF10B981),
          content: Text(tr.settingsSavedMsg),
          duration: const Duration(seconds: 2),
        ),
      );
      Navigator.pop(context, true);
    }
  }

  Widget _buildLanguageChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF10B981) : const Color(0xFF0F1115),
            borderRadius: BorderRadius.circular(8),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                color: selected ? Colors.white : const Color(0xFF94A3B8),
                fontSize: 12,
                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = AppStrings.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFF0F1115),
      appBar: AppBar(
        title: Text(
          tr.settingsTitle,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFF181B21),
        foregroundColor: const Color(0xFFF1F5F9),
        elevation: 0,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF10B981)))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // LANGUAGE & AI OUTPUT SECTION
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      tr.sectionLanguage,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF181B21),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.appLanguageLabel,
                          style: const TextStyle(
                            color: Color(0xFFF1F5F9),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr.appLanguageDesc,
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _buildLanguageChip(
                              label: tr.langOptionSystem,
                              selected: _selectedAppLanguage == AppStrings.langSystem,
                              onTap: () async {
                                setState(() => _selectedAppLanguage = AppStrings.langSystem);
                                await AppStrings.setAppLanguage(AppStrings.langSystem);
                              },
                            ),
                            const SizedBox(width: 8),
                            _buildLanguageChip(
                              label: tr.langOptionEn,
                              selected: _selectedAppLanguage == AppStrings.langEn,
                              onTap: () async {
                                setState(() => _selectedAppLanguage = AppStrings.langEn);
                                await AppStrings.setAppLanguage(AppStrings.langEn);
                              },
                            ),
                            const SizedBox(width: 8),
                            _buildLanguageChip(
                              label: tr.langOptionId,
                              selected: _selectedAppLanguage == AppStrings.langId,
                              onTap: () async {
                                setState(() => _selectedAppLanguage = AppStrings.langId);
                                await AppStrings.setAppLanguage(AppStrings.langId);
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Divider(height: 1, color: Color(0xFF262A34)),
                        const SizedBox(height: 14),
                        Text(
                          tr.aiLanguageLabel,
                          style: const TextStyle(
                            color: Color(0xFFF1F5F9),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr.aiLanguageDesc,
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _buildLanguageChip(
                              label: tr.aiLangOptionAuto,
                              selected: _selectedAiLanguage == AppStrings.aiLangAuto,
                              onTap: () async {
                                setState(() => _selectedAiLanguage = AppStrings.aiLangAuto);
                                await StorageService.setAiLanguage(AppStrings.aiLangAuto);
                              },
                            ),
                            const SizedBox(width: 8),
                            _buildLanguageChip(
                              label: tr.aiLangOptionEn,
                              selected: _selectedAiLanguage == AppStrings.aiLangEn,
                              onTap: () async {
                                setState(() => _selectedAiLanguage = AppStrings.aiLangEn);
                                await StorageService.setAiLanguage(AppStrings.aiLangEn);
                              },
                            ),
                            const SizedBox(width: 8),
                            _buildLanguageChip(
                              label: tr.aiLangOptionId,
                              selected: _selectedAiLanguage == AppStrings.aiLangId,
                              onTap: () async {
                                setState(() => _selectedAiLanguage = AppStrings.aiLangId);
                                await StorageService.setAiLanguage(AppStrings.aiLangId);
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // MULTI-API KEY SECTION
                  Padding(
                    padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            tr.sectionApiKey,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.2,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_apiKeyEntries.length > 1) ...[
                              InkWell(
                                onTap: _isTestingAll ? null : _testAllEntries,
                                borderRadius: BorderRadius.circular(6),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                                  child: Text(
                                    _isTestingAll ? tr.testingBtn : tr.testAllBtn,
                                    style: const TextStyle(
                                      color: Color(0xFF10B981),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            InkWell(
                              onTap: () => ApiKeyGuideSheet.show(context),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F291E),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.help_outline_rounded, size: 13, color: Color(0xFF10B981)),
                                    const SizedBox(width: 4),
                                    Text(
                                      tr.guideButtonShort,
                                      style: const TextStyle(
                                        color: Color(0xFF6EE7B7),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF181B21),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.apiKeyIntro,
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12, height: 1.4),
                        ),
                        const SizedBox(height: 14),

                        // DAFTAR API KEY TERSIMPAN
                        if (_apiKeyEntries.isNotEmpty) ...[
                          ...List.generate(_apiKeyEntries.length, (index) {
                            final entry = _apiKeyEntries[index];
                            final isTesting = _testingIds[entry.id] == true;
                            final testSuccess = _testSuccessById[entry.id];
                            final testStatus = _testStatusById[entry.id];
                            final isPrimary = index == 0;

                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F1115),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isPrimary
                                              ? const Color(0xFF10B981).withOpacity(0.16)
                                              : const Color(0xFF262A34),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isPrimary ? tr.primaryBadge : tr.backupBadge(index + 1),
                                          style: TextStyle(
                                            color: isPrimary ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          entry.label,
                                          style: const TextStyle(
                                            color: Color(0xFFF1F5F9),
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (!isPrimary)
                                        IconButton(
                                          tooltip: tr.makePrimaryTooltip,
                                          icon: const Icon(Icons.arrow_upward, size: 17, color: Color(0xFF94A3B8)),
                                          padding: const EdgeInsets.all(4),
                                          constraints: const BoxConstraints(),
                                          onPressed: () => _promoteEntry(index),
                                        ),
                                      const SizedBox(width: 4),
                                      IconButton(
                                        tooltip: tr.deleteKeyTooltip,
                                        icon: const Icon(Icons.delete_outline, size: 17, color: Color(0xFFF87171)),
                                        padding: const EdgeInsets.all(4),
                                        constraints: const BoxConstraints(),
                                        onPressed: () => _removeEntry(index),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      const Icon(Icons.key_outlined, size: 16, color: Color(0xFF10B981)),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _maskApiKey(entry.key),
                                          style: const TextStyle(
                                            color: Color(0xFFCBD5E1),
                                            fontSize: 12.5,
                                            fontFamily: 'monospace',
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      TextButton.icon(
                                        onPressed: isTesting ? null : () => _testSingleEntry(entry),
                                        icon: isTesting
                                            ? const SizedBox(
                                                width: 12,
                                                height: 12,
                                                child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF10B981)),
                                              )
                                            : const Icon(Icons.bolt, size: 14, color: Color(0xFF10B981)),
                                        label: Text(
                                          isTesting ? tr.testKeyBusy : tr.testKeyBtn,
                                          style: const TextStyle(
                                            color: Color(0xFF10B981),
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        style: TextButton.styleFrom(
                                          backgroundColor: const Color(0xFF181B21),
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (testSuccess != null && testStatus != null) ...[
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Icon(
                                          testSuccess ? Icons.check_circle : Icons.cancel,
                                          color: testSuccess ? const Color(0xFF10B981) : const Color(0xFFF87171),
                                          size: 14,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            testStatus,
                                            style: TextStyle(
                                              color: testSuccess ? const Color(0xFF10B981) : const Color(0xFFF87171),
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            );
                          }),
                        ],

                        // FORM TAMBAH API KEY BARU
                        if (_showAddForm) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F1115),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TextField(
                                  controller: _labelController,
                                  style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 13),
                                  decoration: InputDecoration(
                                    hintText: tr.accountLabelHint,
                                    hintStyle: const TextStyle(color: Color(0xFF475569), fontSize: 12.5),
                                    filled: true,
                                    fillColor: const Color(0xFF181B21),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _apiKeyController,
                                  obscureText: true,
                                  obscuringCharacter: '•',
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  onChanged: (_) => setState(() {}),
                                  style: const TextStyle(
                                    color: Color(0xFFF1F5F9),
                                    fontSize: 13.5,
                                    fontFamily: 'monospace',
                                  ),
                                  decoration: InputDecoration(
                                    hintText: tr.apiKeyInputHint,
                                    hintStyle: const TextStyle(
                                      color: Color(0xFF475569),
                                      fontFamily: 'sans-serif',
                                      fontSize: 12.5,
                                    ),
                                    filled: true,
                                    fillColor: const Color(0xFF181B21),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide.none,
                                    ),
                                    suffixIcon: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: tr.pasteTooltip,
                                          icon: const Icon(Icons.paste_rounded, color: Color(0xFF10B981), size: 18),
                                          onPressed: _pasteFromClipboard,
                                        ),
                                        if (_apiKeyController.text.isNotEmpty)
                                          IconButton(
                                            tooltip: tr.clear,
                                            icon: const Icon(Icons.close, color: Color(0xFF94A3B8), size: 18),
                                            onPressed: () {
                                              _apiKeyController.clear();
                                              setState(() {});
                                            },
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    if (_apiKeyEntries.isNotEmpty)
                                      TextButton(
                                        onPressed: () {
                                          _labelController.clear();
                                          _apiKeyController.clear();
                                          setState(() => _showAddForm = false);
                                        },
                                        child: Text(
                                          tr.cancel,
                                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
                                        ),
                                      ),
                                    const SizedBox(width: 8),
                                    ElevatedButton.icon(
                                      onPressed: () => _addPendingKeyToList(showFeedback: true),
                                      icon: const Icon(Icons.add, size: 16),
                                      label: Text(
                                        tr.addBtn,
                                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFF10B981),
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ] else ...[
                          SizedBox(
                            width: double.infinity,
                            child: TextButton.icon(
                              onPressed: () => setState(() => _showAddForm = true),
                              icon: const Icon(Icons.add_circle_outline, size: 17, color: Color(0xFF10B981)),
                              label: Text(
                                tr.addBackupKeyBtn,
                                style: const TextStyle(
                                  color: Color(0xFF10B981),
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: TextButton.styleFrom(
                                backgroundColor: const Color(0xFF0F1115),
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // AUTO-FALLBACK ENGINE INFO SECTION
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      tr.sectionAutoEngine,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF181B21),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.auto_awesome, color: Color(0xFF10B981), size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr.autoEngineTitle,
                                style: const TextStyle(
                                  color: Color(0xFFF1F5F9),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                tr.autoEngineDesc,
                                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12, height: 1.45),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // AUDIO QUALITY SECTION
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      tr.sectionAudioQuality,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF181B21),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        RadioListTile<int>(
                          value: 16000,
                          groupValue: _selectedSampleRate,
                          title: Text(
                            tr.quality16kTitle,
                            style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            tr.quality16kDesc,
                            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                          ),
                          activeColor: const Color(0xFF10B981),
                          contentPadding: EdgeInsets.zero,
                          onChanged: (val) {
                            if (val != null) setState(() => _selectedSampleRate = val);
                          },
                        ),
                        const SizedBox(height: 6),
                        RadioListTile<int>(
                          value: 44100,
                          groupValue: _selectedSampleRate,
                          title: Text(
                            tr.quality44kTitle,
                            style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            tr.quality44kDesc,
                            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                          ),
                          activeColor: const Color(0xFF10B981),
                          contentPadding: EdgeInsets.zero,
                          onChanged: (val) {
                            if (val != null) setState(() => _selectedSampleRate = val);
                          },
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // PENCADANGAN & PEMULIHAN
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      tr.sectionBackup,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF181B21),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        InkWell(
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                          onTap: () => BackupService.exportBackup(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            child: Row(
                              children: [
                                const Icon(Icons.cloud_upload_outlined, color: Color(0xFF10B981), size: 22),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tr.backupTitle,
                                        style: const TextStyle(
                                          color: Color(0xFFF1F5F9),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        tr.backupSubtitle,
                                        style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right, color: Color(0xFF64748B), size: 20),
                              ],
                            ),
                          ),
                        ),
                        const Divider(height: 1, color: Color(0xFF262A34)),
                        InkWell(
                          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14)),
                          onTap: () => BackupService.restoreBackup(context, onRestored: () {
                            if (mounted) setState(() {});
                          }),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            child: Row(
                              children: [
                                const Icon(Icons.cloud_download_outlined, color: Color(0xFF38BDF8), size: 22),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tr.restoreTitle,
                                        style: const TextStyle(
                                          color: Color(0xFFF1F5F9),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        tr.restoreSubtitle,
                                        style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right, color: Color(0xFF64748B), size: 20),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 28),

                  // SAVE BUTTON
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _saveSettings,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      child: Text(
                        tr.saveSettingsBtn,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }
}
