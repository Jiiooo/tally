import 'package:flutter/material.dart';

import 'quick_services.dart';

/// Nama menu pengaturan suara persis seperti di HP, menurut bahasa sistem.
typedef VoiceMenuNames = ({
  String assistantPage,
  String voiceInput,
  String recognizer,
  String addLanguage,
  String download,
});

VoiceMenuNames voiceMenuNames(String languageCode) => isIndonesian(languageCode)
    ? (
        assistantPage: 'Aplikasi asisten digital',
        voiceInput: 'Masukan suara',
        recognizer: 'Pengenalan dan Sintesis Ucapan',
        addLanguage: 'Tambahkan bahasa',
        download: 'Download',
      )
    : (
        assistantPage: 'Digital assistant app',
        voiceInput: 'Voice input',
        recognizer: 'Speech Recognition and Synthesis',
        addLanguage: 'Add a language',
        download: 'Download',
      );

const _language = 'Bahasa Indonesia (Indonesia)';

/// Panduan memasang paket suara Indonesia offline: empat langkah bergambar, tombol
/// ke pengaturan Android, lalu coba lagi atau isi manual.
class VoiceGuide extends StatelessWidget {
  const VoiceGuide({
    super.key,
    required this.page,
    required this.stillMissing,
    required this.code,
    required this.privacy,
    required this.onOpenSettings,
    required this.onRetry,
    required this.onManual,
  });

  /// Halaman yang terakhir dibuka; sebelum tombol ditekan dianggap halaman suara.
  final VoiceSettingsPage page;

  /// Sudah kembali dari pengaturan, tetapi paketnya masih belum ada.
  final bool stillMissing;
  final String? code;
  final String privacy;
  final VoidCallback onOpenSettings;
  final VoidCallback onRetry;
  final VoidCallback onManual;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tt = theme.textTheme;
    final muted = tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    // Bahasa HP, bukan bahasa aplikasi: nama menu ada di pengaturan Android.
    final names = voiceMenuNames(View.of(context).platformDispatcher.locale.languageCode);
    final search = 'cari “${names.voiceInput}”, lalu ketuk roda gigi di kanannya.';

    final steps = <(String, Widget)>[
      (
        switch (page) {
          VoiceSettingsPage.voiceInput =>
            'Di halaman “${names.assistantPage}”, ketuk roda gigi di kanan '
                '“${names.voiceInput}”.',
          VoiceSettingsPage.settings => 'Di Pengaturan, $search',
          VoiceSettingsPage.none => 'Buka Pengaturan HP, $search',
        },
        _Row(
          title: names.voiceInput,
          subtitle: names.recognizer,
          trailing: const TapTarget(order: 0, child: Icon(Icons.settings_rounded)),
        ),
      ),
      (
        'Ketuk “${names.addLanguage}”.',
        _Row(
          leading: const TapTarget(order: 1, child: Icon(Icons.add_rounded)),
          title: names.addLanguage,
        ),
      ),
      (
        'Pilih “$_language”. Gulir bila belum terlihat.',
        const _Row(
          title: _language,
          subtitle: '37 MB',
          trailing: TapTarget(order: 2, child: Icon(Icons.touch_app_rounded)),
        ),
      ),
      (
        'Ketuk “${names.download}”, tunggu selesai, lalu kembali ke Tally.',
        Align(
          alignment: Alignment.centerRight,
          child: TapTarget(order: 3, child: Text(names.download.toUpperCase())),
        ),
      ),
    ];

    final secondary = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Ruang kanan agar "dulu" tidak sendirian di baris kedua pada 360 dp.
                Padding(
                  padding: const EdgeInsets.only(right: 32),
                  child: Semantics(
                    header: true,
                    liveRegion: true,
                    child: Text('Unduh paket suara Indonesia dulu', style: tt.titleLarge),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  // U+2060 di sekitar tanda hubung: "Wi-Fi" tidak dipotong dua baris.
                  'Supaya suaramu dikenali di HP. Sekitar 37 MB, cukup sekali. '
                  'Pakai Wi\u2060-\u2060Fi.',
                  style: muted,
                ),
                if (stillMissing)
                  const _Note('Paketnya belum terpasang. Unduhan mungkin masih berjalan.'),
                if (page == VoiceSettingsPage.none)
                  const _Note('Pengaturan tidak bisa dibuka dari Tally.'),
                const SizedBox(height: 24),
                for (final (i, (text, picture)) in steps.indexed)
                  _Step(number: i + 1, text: text, picture: picture),
                if (code != null)
                  Text('Kode: $code', style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 8),
                Text(privacy, style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: cs.outlineVariant)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: onOpenSettings,
                  child: const Text('Buka pengaturan suara', textAlign: TextAlign.center),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: secondary,
                        onPressed: onRetry,
                        child: const Text('Coba lagi', textAlign: TextAlign.center),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        style: secondary,
                        onPressed: onManual,
                        child: const Text('Isi manual', textAlign: TextAlign.center),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cs.secondaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSecondaryContainer),
        ),
      ),
    );
  }
}

/// Satu langkah: nomor, kalimatnya, dan gambar kecil yang harus dicari di layar.
class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text, required this.picture});
  final int number;
  final String text;
  final Widget picture;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tt = theme.textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: cs.surfaceContainer, shape: BoxShape.circle),
              child: Text('$number', style: tt.labelLarge),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(text, semanticsLabel: 'Langkah $number. $text', style: tt.bodyMedium),
                ),
                const SizedBox(height: 8),
                // Kalimat di atas sudah menyebut semuanya; gambar dilewati TalkBack.
                ExcludeSemantics(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow,
                      border: Border.all(color: cs.outlineVariant),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: picture,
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

/// Potongan baris pengaturan Android, digambar dengan warna Tally.
class _Row extends StatelessWidget {
  const _Row({required this.title, this.subtitle, this.leading, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tt = theme.textTheme;
    return Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 12)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: tt.titleSmall),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: tt.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ],
    );
  }
}

/// Yang harus diketuk: ditandai lime, dan "berdetak" sekali berurutan agar mata
/// mengikuti langkah 1 sampai 4.
class TapTarget extends StatefulWidget {
  const TapTarget({super.key, required this.order, required this.child});
  final int order;
  final Widget child;

  @override
  State<TapTarget> createState() => _TapTargetState();
}

class _TapTargetState extends State<TapTarget> with SingleTickerProviderStateMixin {
  static const _beat = 420;
  static const _gap = 240;

  late final _delay = 300 + widget.order * _gap;
  late final _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _delay + _beat),
    animationBehavior: AnimationBehavior.preserve,
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final beat = Interval(_delay / (_delay + _beat), 1, curve: Curves.easeOut);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = beat.transform(_c.value);
        // Naik lalu kembali ke ukuran semula.
        return Transform.scale(scale: 1 + 0.18 * 4 * t * (1 - t), child: child);
      },
      child: Container(
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: cs.primaryContainer,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: IconTheme.merge(
            data: IconThemeData(color: cs.onPrimaryContainer, size: 20),
            child: DefaultTextStyle.merge(
              style: theme.textTheme.labelLarge!.copyWith(color: cs.onPrimaryContainer),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
