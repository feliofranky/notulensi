import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ApiKeyGuideSheet {
  static const MethodChannel _filesChannel = MethodChannel('com.herz.notulensi/files');
  static const String _aiStudioUrl = 'https://aistudio.google.com/apikey';

  static Future<void> _openAiStudio(BuildContext context) async {
    try {
      await _filesChannel.invokeMethod('openExternalUrl', {'url': _aiStudioUrl});
    } catch (_) {
      await Clipboard.setData(const ClipboardData(text: _aiStudioUrl));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF181B21),
            content: Text('Tautan disalin. Silakan buka di browser HP Anda.'),
          ),
        );
      }
    }
  }

  static Future<void> show(BuildContext context) async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.86,
          minChildSize: 0.55,
          maxChildSize: 0.94,
          expand: false,
          builder: (_, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: Color(0xFF181B21),
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFF334155),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Panduan Buat API Key',
                                style: TextStyle(
                                  color: Color(0xFFF1F5F9),
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Ikuti 6 langkah mudah berikut untuk membuat kunci gratis (tanpa kartu kredit).',
                                style: TextStyle(
                                  color: const Color(0xFF94A3B8).withOpacity(0.95),
                                  fontSize: 12.5,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Tutup',
                          icon: const Icon(Icons.close, color: Color(0xFF94A3B8)),
                          onPressed: () => Navigator.pop(sheetCtx),
                        ),
                      ],
                    ),
                  ),

                  // TOMBOL PINTASAN CEPAT KE GOOGLE AI STUDIO
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: ElevatedButton.icon(
                              onPressed: () => _openAiStudio(sheetCtx),
                              icon: const Icon(Icons.open_in_new, size: 17),
                              label: const Text(
                                'Buka Google AI Studio',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF10B981),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 44,
                          child: TextButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(const ClipboardData(text: _aiStudioUrl));
                              if (sheetCtx.mounted) {
                                ScaffoldMessenger.of(sheetCtx).showSnackBar(
                                  const SnackBar(
                                    backgroundColor: Color(0xFF10B981),
                                    content: Text('Tautan aistudio.google.com/apikey disalin.'),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.copy, size: 16, color: Color(0xFFCBD5E1)),
                            label: const Text(
                              'Salin Link',
                              style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                            style: TextButton.styleFrom(
                              backgroundColor: const Color(0xFF0F1115),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // LANGKAH BERNOMOR 1-6
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                      children: [
                        _buildStepCard(
                          step: '1',
                          title: 'Buka Halaman Google AI Studio',
                          desc: 'Tekan tombol hijau "Buka Google AI Studio" di atas untuk membuka halaman resmi Google di browser HP Anda.',
                        ),
                        _buildStepCard(
                          step: '2',
                          title: 'Masuk dengan Akun Gmail',
                          desc: 'Login memakai akun Google atau Gmail Anda seperti biasa. Jika muncul layar persetujuan syarat layanan, centang lalu tekan Lanjutkan.',
                        ),
                        _buildStepCard(
                          step: '3',
                          title: 'Tekan Tombol "Create API key"',
                          desc: 'Di halaman tersebut, cari lalu tekan tombol bertuliskan "Create API key".',
                        ),
                        _buildStepCard(
                          step: '4',
                          title: 'Pilih Buat di Project Baru',
                          desc: 'Pilih opsi "Create API key in new project" agar kuota penggunaan berdiri sendiri dan optimal, lalu tunggu beberapa saat hingga kode kunci muncul.',
                        ),
                        _buildStepCard(
                          step: '5',
                          title: 'Salin (Copy) Kode Kunci',
                          desc: 'Tekan tombol "Copy" di samping kode kunci yang muncul (biasanya diawali huruf AIza... atau AQ...).',
                        ),
                        _buildStepCard(
                          step: '6',
                          title: 'Tempel ke Aplikasi HERZnote',
                          desc: 'Kembali ke HERZnote, tekan ikon Tempel di kotak API Key, tekan "Tambahkan", lalu tekan tombol hijau "Simpan Pengaturan".',
                        ),

                        const SizedBox(height: 6),

                        // CATATAN PENTING
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F291E),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.info_outline, size: 16, color: Color(0xFF10B981)),
                                  SizedBox(width: 8),
                                  Text(
                                    'Catatan Penting',
                                    style: TextStyle(
                                      color: Color(0xFFA7F3D0),
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              _buildNoteRow(
                                'Gratis',
                                'Pembuatan API Key Google tidak memungut biaya dan tidak meminta kartu kredit.',
                              ),
                              const SizedBox(height: 8),
                              _buildNoteRow(
                                'Rahasia',
                                'Jangan bagikan kode API Key Anda kepada pihak lain.',
                              ),
                              const SizedBox(height: 8),
                              _buildNoteRow(
                                'Cadangan',
                                'Jika kuota harian habis, ulangi langkah ini memakai akun Gmail lain sebagai API Key Cadangan.',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          height: 46,
                          child: ElevatedButton(
                            onPressed: () => Navigator.pop(sheetCtx),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF262A34),
                              foregroundColor: const Color(0xFFF1F5F9),
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: const Text(
                              'Mengerti, Tutup',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  static Widget _buildNoteRow(String label, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Icon(Icons.circle, size: 5, color: Color(0xFF34D399)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: const TextStyle(
                color: Color(0xFFD1FAE5),
                fontSize: 12.5,
                height: 1.45,
              ),
              children: [
                TextSpan(
                  text: '$label: ',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFA7F3D0),
                  ),
                ),
                TextSpan(text: text),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static Widget _buildStepCard({
    required String step,
    required String title,
    required String desc,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1115),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFF10B981),
              shape: BoxShape.circle,
            ),
            child: Text(
              step,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFFF1F5F9),
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  desc,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
