import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/ledger_controller.dart';
import '../../quick_entry/quick_text_parser.dart';
import '../../quick_entry/receipt_parser.dart';
import '../manual/manual_form_sheet.dart';
import 'quick_services.dart';
import '../../core/language.dart';

/// Foto Struk: pilih kamera/galeri, baca di perangkat, lalu lembar konfirmasi.
Future<void> startReceiptFlow(BuildContext context, LedgerController ledger) async {
  final source = await showModalBottomSheet<PhotoSource>(
    context: context,
    barrierLabel: tr('Tutup', 'Close'),
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(tr('Ambil foto struk', 'Take a receipt photo')),
              onTap: () => Navigator.pop(context, PhotoSource.camera),
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(tr('Pilih dari galeri', 'Choose from gallery')),
              onTap: () => Navigator.pop(context, PhotoSource.gallery),
            ),
            const SizedBox(height: 4),
            _PrivacyNote(
              tr('Foto dibaca di perangkatmu, tidak diunggah, dan dihapus setelah dibaca.', 'The photo is read on your phone, never uploaded, and deleted after reading.'),
            ),
          ],
        ),
      ),
    ),
  );
  if (source == null || !context.mounted) return;
  final draft = await Navigator.of(context).push(
    MaterialPageRoute<QuickDraft>(
      fullscreenDialog: true,
      builder: (_) => ReceiptScanScreen(source: source),
    ),
  );
  if (draft == null || !context.mounted) return;
  await showManualForm(context, ledger, draft: draft);
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(Icons.lock_outline, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ],
  );
}

enum _Phase { picking, scanning, done, failed }

/// Layar baca struk: animasi pindai, lalu keadaan sukses atau galat dengan jalan keluar.
/// Pop dengan draf (boleh tanpa nominal) atau null bila dibatalkan.
class ReceiptScanScreen extends StatefulWidget {
  const ReceiptScanScreen({super.key, required this.source});

  final PhotoSource source;

  @override
  State<ReceiptScanScreen> createState() => _ReceiptScanScreenState();
}

class _ReceiptScanScreenState extends State<ReceiptScanScreen> with SingleTickerProviderStateMixin {
  late final _scan = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
    animationBehavior: AnimationBehavior.preserve,
  );
  late PhotoSource _source = widget.source;
  _Phase _phase = _Phase.picking;
  String? _path;
  String? _error;

  /// Gagal karena izin kamera: tombolnya pindah ke galeri.
  bool _cameraDenied = false;
  QuickDraft? _partial;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    _scan.dispose();
    final path = _path;
    if (path != null) deleteQuietly(path);
    super.dispose();
  }

  void _fail(String message, {QuickDraft? partial}) {
    if (!mounted) return;
    _scan.stop();
    setState(() {
      _phase = _Phase.failed;
      _error = message;
      _partial = partial;
    });
  }

  Future<void> _run() async {
    final services = QuickServices.current;
    setState(() {
      _phase = _Phase.picking;
      _error = null;
      _cameraDenied = false;
    });
    final old = _path;
    if (old != null) unawaited(deleteQuietly(old));
    String? path;
    try {
      path = await services.pickPhoto(_source);
    } on PlatformException catch (e) {
      final denied = e.code.contains('access_denied');
      _cameraDenied = denied && _source == PhotoSource.camera;
      _fail(
        denied
            ? (_source == PhotoSource.camera
                  ? tr('Izin kamera ditolak. Aktifkan di Pengaturan Android, atau pilih foto dari galeri.', 'Camera access denied. Turn it on in Android Settings, or choose a photo from your gallery.')
                  : tr('Izin foto ditolak. Aktifkan di Pengaturan Android.', 'Photo access denied. Turn it on in Android Settings.'))
            : tr('Kamera atau galeri tidak bisa dibuka.', "Couldn't open the camera or gallery."),
      );
      return;
    }
    if (!mounted) return;
    if (path == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _path = path;
      _phase = _Phase.scanning;
    });
    _scan.repeat(reverse: true);
    final String text;
    try {
      text = await services.recognize(path);
    } catch (_) {
      _fail(tr('Foto tidak bisa dibaca. Coba foto yang lebih terang dan jelas.', "Couldn't read the photo. Try a brighter, clearer one."));
      return;
    }
    if (!mounted) return;
    if (text.trim().isEmpty) {
      _fail(tr('Tidak ada tulisan di foto. Dekatkan kamera ke struk dan pastikan cukup terang.', 'No text in the photo. Move the camera closer and make sure it is bright enough.'));
      return;
    }
    final draft = parseReceipt(text).toDraft();
    if (draft.amount == null) {
      _fail(
        tr('Total belanja tidak ditemukan di struk ini. Kamu bisa mengisinya sendiri.', "Couldn't find the total on this receipt. You can fill it in yourself."),
        partial: draft,
      );
      return;
    }
    _scan.stop();
    setState(() => _phase = _Phase.done);
    HapticFeedback.lightImpact();
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted) Navigator.of(context).pop(draft);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: tr('Tutup', 'Close'),
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(tr('Foto Struk', 'Scan receipt')),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: ColoredBox(
                    color: cs.surfaceContainerLow,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_path case final path?)
                          Image.file(
                            File(path),
                            fit: BoxFit.contain,
                            semanticLabel: tr('Foto struk', 'Receipt photo'),
                            errorBuilder: (_, _, _) => Icon(
                              Icons.receipt_long_outlined,
                              size: 72,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        if (_phase == _Phase.scanning) _ScanLine(animation: _scan),
                        if (_phase == _Phase.done)
                          ColoredBox(
                            color: cs.surface.withValues(alpha: 0.72),
                            child: Center(
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0, end: 1),
                                duration: const Duration(milliseconds: 520),
                                curve: Curves.easeOutBack,
                                builder: (_, t, child) => Transform.scale(scale: t, child: child),
                                child: Container(
                                  width: 88,
                                  height: 88,
                                  decoration: BoxDecoration(
                                    color: cs.primaryContainer,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.check_rounded,
                                    size: 52,
                                    color: cs.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                child: switch (_phase) {
                  _Phase.picking || _Phase.scanning => Semantics(
                    key: const ValueKey('scanning'),
                    liveRegion: true,
                    child: Text(tr('Membaca struk di perangkat…', 'Reading the receipt on your phone…'), style: tt.titleMedium),
                  ),
                  _Phase.done => Semantics(
                    key: const ValueKey('done'),
                    liveRegion: true,
                    child: Text(tr('Struk terbaca', 'Receipt read'), style: tt.titleMedium),
                  ),
                  _Phase.failed => Column(
                    key: const ValueKey('failed'),
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _error ?? '',
                          textAlign: TextAlign.center,
                          style: tt.bodyLarge?.copyWith(color: cs.error),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton(
                            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                            onPressed: () {
                              if (_cameraDenied) {
                                _source = PhotoSource.gallery;
                              }
                              _run();
                            },
                            child: Text(
                              _cameraDenied
? tr('Pilih dari galeri', 'Choose from gallery')
: tr('Coba lagi', 'Try again'),
                            ),
                          ),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                            onPressed: () =>
                                Navigator.of(context).pop(_partial ?? const QuickDraft()),
                            child: Text(tr('Isi manual', 'Fill in manually')),
                          ),
                        ],
                      ),
                    ],
                  ),
                },
              ),
              const SizedBox(height: 8),
              Text(
                tr('Foto tidak diunggah ke mana pun.', 'The photo is never uploaded.'),
                style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanLine extends StatelessWidget {
  const _ScanLine({required this.animation});
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final y = Curves.easeInOut.transform(animation.value) * box.maxHeight;
          return Stack(
            children: [
              // Area yang sudah dipindai diberi warna lime tipis, garis tegas di tepinya.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: y,
                child: ColoredBox(color: cs.primaryContainer.withValues(alpha: 0.14)),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: y - 1.5,
                height: 3,
                child: ColoredBox(color: cs.primaryContainer),
              ),
            ],
          );
        },
      ),
    );
  }
}
