import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/ledger_controller.dart';
import '../../quick_entry/quick_text_parser.dart';
import '../manual/manual_form_sheet.dart';
import 'quick_services.dart';
import 'voice_guide.dart';
import '../../core/language.dart';

/// Catat Suara: dengarkan di perangkat, parser yang sama dengan catat cepat teks,
/// lalu lembar konfirmasi.
Future<void> startVoiceFlow(BuildContext context, LedgerController ledger) async {
  final draft = await Navigator.of(context).push(
    MaterialPageRoute<QuickDraft>(fullscreenDialog: true, builder: (_) => const VoiceScreen()),
  );
  if (draft == null || !context.mounted) return;
  await showManualForm(context, ledger, draft: draft);
}

enum _VoicePhase { preparing, listening, failed, guide }

/// Pesan gagal: apa yang terjadi, lalu apa yang bisa dilakukan.
typedef _Failure = ({String what, String fix});

String get _retryThenGuide => tr('Coba lagi. Bila terulang, ikuti panduan paket suara.',
    'Try again. If it keeps happening, follow the voice pack guide.');

String get _privacy => tr(
    'Tally meminta HP mengenali suara secara offline dan tidak menyimpan rekamannya.',
    'Tally asks your phone to recognise speech offline and keeps no recording.');

/// null berarti paket suara offline belum ada: tampilkan panduan memasangnya.
_Failure? _issueFailure(SpeechIssue issue) => switch (issue) {
  SpeechIssue.noPermission => (
    what: tr('Izin mikrofon ditolak.', 'Microphone access denied.'),
    fix: tr('Aktifkan di Pengaturan Android, atau ketik catatanmu.', 'Turn it on in Android Settings, or type your note.'),
  ),
  SpeechIssue.noOffline => null,
  SpeechIssue.unavailable => (
    what: tr('Pengenalan suara tidak tersedia di perangkat ini.', "Speech recognition isn't available on this device."),
    fix: tr('Ketik catatanmu.', 'Type your note.'),
  ),
};

_Failure get _silent => (
  what: tr('Tidak ada suara yang terdengar.', "Didn't hear anything."),
  fix: tr('Coba lagi dan bicara lebih dekat ke mikrofon.', 'Try again and speak closer to the microphone.'),
);

/// Pengenal berhenti tanpa hasil dan tanpa kesalahan.
_Failure get _noResult => (what: tr('Pengenal suara berhenti tanpa hasil.', 'The speech recogniser stopped with no result.'), fix: _retryThenGuide);

/// Kode dari plugin speech_to_text (`SpeechRecognizer.ERROR_*` di Android).
/// null berarti panduan paket suara, seperti [_issueFailure].
_Failure? _errorFailure(String code) => switch (code) {
  'error_permission' => _issueFailure(SpeechIssue.noPermission),
  // Pengenalan hanya offline: kesalahan jaringan/server juga berarti paketnya tidak ada.
  'error_language_not_supported' ||
  'error_language_unavailable' ||
  'error_server' ||
  'error_network' ||
  'error_network_timeout' => _issueFailure(SpeechIssue.noOffline),
  'error_busy' || 'error_too_many_requests' => (
    what: tr('Pengenal suara masih sibuk.', 'The speech recogniser is still busy.'),
    fix: tr('Tunggu sebentar, lalu coba lagi.', 'Wait a moment, then try again.'),
  ),
  'error_audio_error' => (
    what: tr('Mikrofon tidak bisa dipakai.', "Couldn't use the microphone."),
    fix: tr('Tutup aplikasi lain yang sedang merekam, lalu coba lagi.', 'Close other apps that are recording, then try again.'),
  ),
  'error_no_match' || 'error_speech_timeout' => _silent,
  // error_client, error_server_disconnected, "error_unknown (N)", dan kode baru.
  _ => (what: tr('Pengenalan suara gagal.', 'Speech recognition failed.'), fix: _retryThenGuide),
};

/// Pop dengan draf (boleh tanpa nominal, untuk "Isi manual") atau null bila batal.
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key});

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    animationBehavior: AnimationBehavior.preserve,
  );
  late final SpeechPort _speech = QuickServices.current.speech;
  _VoicePhase _phase = _VoicePhase.preparing;
  String _transcript = '';
  _Failure? _failure;
  String? _code;
  QuickDraft? _partial;
  bool _finishing = false;

  /// Halaman pengaturan yang terakhir dibuka dari panduan.
  VoiceSettingsPage _settingsPage = VoiceSettingsPage.voiceInput;

  /// Tombol panduan ditekan, dan Tally sempat tertutup sesudahnya. Hanya kembali dari
  /// sana yang menyalakan mikrofon lagi, sekali.
  bool _awaitingReturn = false;
  bool _leftApp = false;
  bool _stillMissing = false;

  /// Lebih lama dari batas 2 detik plugin untuk menjadikan hasil sebagian sebagai final.
  static const _settle = Duration(seconds: 3);

  /// `listenFor` 30 detik ditambah jeda; dipakai bila pengenal tidak memberi kabar apa pun.
  static const _maxSession = Duration(seconds: 35);
  Timer? _settleTimer;
  Timer? _sessionTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  void _stopTimers() {
    _settleTimer?.cancel();
    _settleTimer = null;
    _sessionTimer?.cancel();
    _sessionTimer = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTimers();
    _pulse.dispose();
    _speech.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_awaitingReturn) return;
    // `inactive` saja (mis. menarik notifikasi) belum berarti pergi ke pengaturan.
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _leftApp = true;
    } else if (state == AppLifecycleState.resumed) {
      // Aktif lagi tanpa sempat tertutup (layar terbagi): tombolnya tidak berlaku lagi,
      // supaya kembali yang lain di kemudian hari tidak menyalakan mikrofon.
      _awaitingReturn = false;
      if (!_leftApp) return;
      // Layar yang sedang ditutup masih mounted; mikrofonnya tidak boleh menyala lagi.
      if (_phase != _VoicePhase.guide || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      _stillMissing = true;
      _start();
    }
  }

  Future<void> _openSettings() async {
    // Dipasang sebelum memanggil: Tally bisa sudah tertutup saat balasannya datang.
    _awaitingReturn = true;
    _leftApp = false;
    final page = await openVoiceSettings();
    if (!mounted) return;
    if (page == VoiceSettingsPage.none) _awaitingReturn = false;
    setState(() => _settingsPage = page);
  }

  /// [failure] null menampilkan panduan paket suara. [code] tampil kecil di bawah pesan
  /// untuk dukungan; tidak pernah berisi ucapan.
  void _fail(_Failure? failure, {String? code}) {
    if (!mounted) return;
    _stopTimers();
    _speech.cancel();
    _pulse.stop();
    if (failure != null) _stillMissing = false;
    setState(() {
      _phase = failure == null ? _VoicePhase.guide : _VoicePhase.failed;
      _failure = failure;
      _code = code;
    });
  }

  /// Pengenal berhenti (atau diam terlalu lama): pakai ucapan yang sudah ada, atau gagal.
  void _giveUp() {
    if (_transcript.trim().isEmpty) {
      _fail(_noResult, code: 'no_result');
    } else {
      _finish();
    }
  }

  /// Hasil akhir atau kesalahan bisa menyusul setelah pengenal berhenti merekam.
  void _waitForOutcome() {
    _settleTimer?.cancel();
    _settleTimer = Timer(_settle, _giveUp);
  }

  /// Ketukan "Selesai". Kata terakhir sering baru datang setelah stop, jadi ditunggu
  /// dulu; tanpa ini "kopi 20 ribu" bisa terbaca "kopi 20".
  Future<void> _stopAndWait() async {
    if (_settleTimer != null) return;
    _waitForOutcome();
    await _stopQuietly();
  }

  /// Gagal menghentikan pengenal tidak boleh membuat layar menggantung.
  Future<void> _stopQuietly() async {
    try {
      await _speech.stop();
    } catch (e) {
      debugPrint('speech stop: ${e.runtimeType}');
    }
  }

  Future<void> _start() async {
    _awaitingReturn = false;
    setState(() {
      _phase = _VoicePhase.preparing;
      _transcript = '';
      _failure = null;
      _code = null;
      _partial = null;
      _finishing = false;
    });
    final issue = await _speech.prepare(
      onError: (code, permanent) {
        if (_finishing || !mounted) return;
        // "Tidak cocok" setelah sebagian ucapan terbaca: pakai yang sudah ada.
        final nothingMore = code == 'error_no_match' || code == 'error_speech_timeout';
        if (nothingMore && _transcript.trim().isNotEmpty) {
          _finish();
          return;
        }
        _fail(_errorFailure(code), code: code);
      },
      onStopped: () {
        if (_finishing || !mounted || _phase != _VoicePhase.listening) return;
        _waitForOutcome();
      },
    );
    if (!mounted) return;
    if (issue != null) {
      _fail(_issueFailure(issue));
      return;
    }
    setState(() => _phase = _VoicePhase.listening);
    _pulse.repeat(reverse: true);
    HapticFeedback.selectionClick();
    _sessionTimer = Timer(_maxSession, _giveUp);
    try {
      await _speech.listen(
        onResult: (words, isFinal) {
          if (!mounted || _phase != _VoicePhase.listening) return;
          setState(() => _transcript = words);
          if (isFinal) {
            _finish();
          } else if (_settleTimer != null) {
            _waitForOutcome();
          }
        },
      );
    } catch (_) {
      _fail(_issueFailure(SpeechIssue.unavailable));
    }
  }

  Future<void> _finish() async {
    if (_finishing || !mounted) return;
    _finishing = true;
    _stopTimers();
    await _stopQuietly();
    // Layar yang sedang ditutup masih mounted; pop di sini akan menutup layar di bawahnya.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    _pulse.stop();
    final text = _transcript.trim();
    if (text.isEmpty) {
      _fail(_silent);
      return;
    }
    final draft = parseQuickText(text, english: isEnglish);
    if (draft.amount == null) {
      _partial = draft;
      _fail((
        what: tr('Nominal tidak terdengar dari “$text”.', 'No amount heard in “$text”.'),
        fix: tr('Coba lagi, sebut jumlahnya, mis. “kopi dua puluh ribu pakai gopay”.',
            'Try again and say the amount, e.g. “coffee twenty thousand with gopay”.'),
      ));
      return;
    }
    Navigator.of(context).pop(draft);
  }

  Widget _guide() => VoiceGuide(
    page: _settingsPage,
    stillMissing: _stillMissing,
    code: _code,
    privacy: _privacy,
    onOpenSettings: _openSettings,
    onRetry: _start,
    onManual: _manual,
  );

  void _manual() => Navigator.of(context).pop(_partial ?? const QuickDraft());

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final listening = _phase == _VoicePhase.listening;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: tr('Tutup', 'Close'),
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(tr('Catat Suara', 'Voice entry')),
      ),
      // Bisa digulir: pesan kesalahan panjang tidak boleh meluap di layar pendek.
      body: SafeArea(
        child: _phase == _VoicePhase.guide
            ? _guide()
            : LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: IntrinsicHeight(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            const Spacer(),
                            Semantics(
                              button: true,
                              label: listening
                                  ? tr('Selesai bicara', 'Done talking')
                                  : tr('Mulai bicara', 'Start talking'),
                              excludeSemantics: true,
                              child: GestureDetector(
                                onTap: listening
                                    ? _stopAndWait
                                    : (_phase == _VoicePhase.failed ? _start : null),
                                child: SizedBox(
                                  width: 160,
                                  height: 160,
                                  child: AnimatedBuilder(
                                    animation: _pulse,
                                    builder: (context, child) => Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        Transform.scale(
                                          scale: listening
                                              ? 1 + 0.25 * Curves.easeInOut.transform(_pulse.value)
                                              : 1,
                                          child: Container(
                                            width: 128,
                                            height: 128,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: cs.primaryContainer.withValues(
                                                alpha: listening ? 0.22 : 0,
                                              ),
                                            ),
                                          ),
                                        ),
                                        child!,
                                      ],
                                    ),
                                    child: Container(
                                      width: 96,
                                      height: 96,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: _phase == _VoicePhase.failed
                                            ? cs.surfaceContainer
                                            : cs.primaryContainer,
                                      ),
                                      child: Icon(
                                        _phase == _VoicePhase.failed
                                            ? Icons.mic_off_rounded
                                            : Icons.mic_rounded,
                                        size: 44,
                                        color: _phase == _VoicePhase.failed
                                            ? cs.onSurfaceVariant
                                            : cs.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            Semantics(
                              liveRegion: true,
                              child: switch (_phase) {
                                // Panduan punya tata letaknya sendiri.
                                _VoicePhase.guide => const SizedBox.shrink(),
                                _VoicePhase.preparing => Text(
                                  tr('Menyiapkan mikrofon…', 'Getting the microphone ready…'),
                                  style: tt.titleMedium,
                                ),
                                _VoicePhase.listening => Column(
                                  children: [
                                    Text(
                                      _transcript.isEmpty ? tr('Mendengarkan…', 'Listening…') : _transcript,
                                      textAlign: TextAlign.center,
                                      style: tt.headlineSmall,
                                    ),
                                    if (_transcript.isEmpty) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        tr('Contoh: “kopi dua puluh ribu pakai gopay”', 'Example: “coffee twenty thousand with gopay”'),
                                        textAlign: TextAlign.center,
                                        style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                                      ),
                                    ],
                                  ],
                                ),
                                _VoicePhase.failed => MergeSemantics(
                                  child: Column(
                                    children: [
                                      Text(
                                        _failure?.what ?? '',
                                        textAlign: TextAlign.center,
                                        style: tt.titleMedium?.copyWith(color: cs.error),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _failure?.fix ?? '',
                                        textAlign: TextAlign.center,
                                        style: tt.bodyMedium?.copyWith(color: cs.onSurface),
                                      ),
                                      if (_code != null) ...[
                                        const SizedBox(height: 12),
                                        Text(
                                          tr('Kode: $_code', 'Code: $_code'),
                                          textAlign: TextAlign.center,
                                          style: tt.labelMedium?.copyWith(
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              },
                            ),
                            // Ucapan yang terbaca berarti paketnya ada: tautan tidak perlu.
                            if (_phase == _VoicePhase.failed && _partial == null) ...[
                              const SizedBox(height: 8),
                              TextButton(
                                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                                onPressed: () => setState(() => _phase = _VoicePhase.guide),
                                child: Text(
                                  tr('Suara tidak dikenali? Lihat panduan', 'Speech not recognised? See the guide'),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                            const Spacer(),
                            if (listening)
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                ),
                                onPressed: _stopAndWait,
                                child: Text(tr('Selesai', 'Done')),
                              ),
                            if (_phase == _VoicePhase.failed) ...[
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                ),
                                onPressed: _start,
                                child: Text(tr('Coba lagi', 'Try again')),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                ),
                                onPressed: _manual,
                                child: Text(tr('Isi manual', 'Fill in manually')),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Text(
                              _privacy,
                              textAlign: TextAlign.center,
                              style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
