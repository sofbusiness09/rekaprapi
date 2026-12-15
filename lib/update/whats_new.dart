import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:rekap_rapi/l10n/l10n.dart';

/// Satu halaman tur: ikon, judul, dan penjelasan singkat.
class WhatsNewPage {
  const WhatsNewPage(this.icon, this.title, this.body);

  final IconData icon;
  final String title;
  final String body;
}

/// Isi tur fitur baru. Ganti isinya tiap versi yang punya fitur baru.
List<WhatsNewPage> whatsNewPages() => [
      WhatsNewPage(
        Icons.dialpad_rounded,
        tr('Kalkulator lebih ringkas'),
        tr('Kolom yang sedang diisi punya kursor berkedip dan bingkai berwarna. '
            'Tekan Lanjut untuk pindah ke kolom angka berikutnya.'),
      ),
      WhatsNewPage(
        Icons.bar_chart_rounded,
        tr('Rekapan lebih berwarna'),
        tr('Grafik per kategori, perubahan dari periode lalu, kalender '
            'pengeluaran, dan jatuh tempo utang piutang. Pilih yang tampil di '
            'Pengaturan > Tampilan Rekapan.'),
      ),
      WhatsNewPage(
        Icons.person_rounded,
        tr('Akun dan pindah pembukuan cepat'),
        tr('Tab Profil kini bernama Akun. Tekan lama tab Akun untuk memilih '
            'pembukuan dengan cepat.'),
      ),
      WhatsNewPage(
        Icons.storefront_rounded,
        tr('Penjualan di Pembukuan Usaha'),
        tr('Di Pembukuan Usaha, uang masuk kini disebut Penjualan. Pembukuan '
            'Pribadi tetap memakai Pemasukan.'),
      ),
    ];

const _seenKey = 'whats_new_seen_version';

/// Menampilkan tur sekali setelah versi aplikasi berubah. Dipanggil saat
/// pembukuan dibuka; pemasangan yang sama tidak menampilkannya lagi.
Future<void> maybeShowWhatsNew(BuildContext context) async {
  try {
    final version = (await PackageInfo.fromPlatform()).version;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_seenKey) == version) return;
    // Dianggap sudah dilihat, supaya tidak muncul lagi walau ditutup paksa.
    await prefs.setString(_seenKey, version);
    if (!context.mounted) return;
    await showWhatsNew(context);
  } catch (_) {
    // Tur bukan hal penting; abaikan galat.
  }
}

/// Tur fitur baru; juga dibuka dari Pengaturan.
Future<void> showWhatsNew(BuildContext context) => showDialog<void>(
      context: context,
      builder: (_) => _WhatsNewDialog(pages: whatsNewPages()),
    );

class _WhatsNewDialog extends StatefulWidget {
  const _WhatsNewDialog({required this.pages});

  final List<WhatsNewPage> pages;

  @override
  State<_WhatsNewDialog> createState() => _WhatsNewDialogState();
}

class _WhatsNewDialogState extends State<_WhatsNewDialog> {
  final _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _last => _index == widget.pages.length - 1;

  void _next() {
    if (_last) {
      Navigator.pop(context);
    } else {
      _controller.nextPage(
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 300,
              child: PageView(
                controller: _controller,
                onPageChanged: (i) => setState(() => _index = i),
                children: [
                  for (final p in widget.pages)
                    SingleChildScrollView(
                        child: Column(children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(p.icon, size: 36, color: scheme.primary),
                      ),
                      const SizedBox(height: 18),
                      Text(p.title,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      Text(p.body,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                    ])),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < widget.pages.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _index ? 18 : 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: i == _index
                        ? scheme.primary
                        : scheme.onSurface.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('Lewati')),
              ),
              const Spacer(),
              FilledButton(
                onPressed: _next,
                child: Text(_last ? tr('Mulai') : tr('Berikutnya')),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
