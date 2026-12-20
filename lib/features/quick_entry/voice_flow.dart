import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/ledger_controller.dart';
import '../../quick_entry/quick_text_parser.dart';
import '../manual/manual_form_sheet.dart';
import 'quick_services.dart';

/// Catat Suara: dengarkan di perangkat, parser yang sama dengan catat cepat teks,
/// lalu lembar konfirmasi.
Future<void> startVoiceFlow(BuildContext context, LedgerController ledger) async {
  final draft = await Navigator.of(context).push(
    MaterialPageRoute<QuickDraft>(fullscreenDialog: true, builder: (_) => const VoiceScreen()),
  );
  if (draft == null || !context.mounted) return;
  await showManualForm(context, ledger, draft: draft);
}

enum _VoicePhase { preparing, listening, failed }

String _issueMessage(SpeechIssue issue) => switch (issue) {
  SpeechIssue.noPermission =>
    'Izin mikrofon ditolak. Aktifkan di Pengaturan Android, atau ketik catatanmu.',
  SpeechIssue.noIndonesian =>
    'Bahasa Indonesia belum tersedia untuk pengenalan suara di perangkat ini. Ketik catatanmu.',
  SpeechIssue.noOffline =>
    'Pengenalan suara offline belum terpasang. Unduh paket bahasa Indonesia di Pengaturan Android '
        '(Google › Suara), atau ketik catatanmu.',
  SpeechIssue.unavailable => 'Pengenalan suara tidak tersedia di perangkat ini. Ketik catatanmu.',
};

String _errorMessage(String code) => switch (code) {
  'error_permission' => _issueMessage(SpeechIssue.noPermission),
  'error_language_not_supported' ||
  'error_language_unavailable' => _issueMessage(SpeechIssue.noOffline),
  'error_no_match' || 'error_speech_timeout' =>
    'Tidak ada suara yang terdengar. Coba lagi dan bicara lebih dekat ke mikrofon.',
  _ => 'Pengenalan suara gagal ($code). Coba lagi, atau ketik catatanmu.',
};

/// Pop dengan draf (boleh tanpa nominal, untuk "Isi manual") atau null bila batal.
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key});

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    animationBehavior: AnimationBehavior.preserve,
  );
  late final SpeechPort _speech = QuickServices.current.speech;
  _VoicePhase _phase = _VoicePhase.preparing;
  String _transcript = '';
  String? _error;
  QuickDraft? _partial;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _pulse.dispose();
    _speech.cancel();
    super.dispose();
  }

  void _fail(String message) {
    if (!mounted) return;
    _pulse.stop();
    setState(() {
      _phase = _VoicePhase.failed;
      _error = message;
    });
  }

  Future<void> _start() async {
    setState(() {
      _phase = _VoicePhase.preparing;
      _transcript = '';
      _error = null;
      _partial = null;
      _finishing = false;
    });
    final issue = await _speech.prepare(
      onError: (code, permanent) {
        if (_finishing || !mounted) return;
        _fail(_errorMessage(code));
      },
    );
    if (!mounted) return;
    if (issue != null) {
      _fail(_issueMessage(issue));
      return;
    }
    setState(() => _phase = _VoicePhase.listening);
    _pulse.repeat(reverse: true);
    HapticFeedback.selectionClick();
    try {
      await _speech.listen(
        onResult: (words, isFinal) {
          if (!mounted) return;
          setState(() => _transcript = words);
          if (isFinal) _finish();
        },
      );
    } catch (_) {
      _fail(_issueMessage(SpeechIssue.unavailable));
    }
  }

  Future<void> _finish() async {
    if (_finishing || !mounted) return;
    _finishing = true;
    await _speech.stop();
    if (!mounted) return;
    _pulse.stop();
    final text = _transcript.trim();
    if (text.isEmpty) {
      _fail('Tidak ada suara yang terdengar. Coba lagi dan bicara lebih dekat ke mikrofon.');
      return;
    }
    final draft = parseQuickText(text);
    if (draft.amount == null) {
      _partial = draft;
      _fail(
        'Nominal tidak terdengar dari “$text”. Coba lagi, sebut jumlahnya, mis. '
        '“kopi dua puluh ribu pakai gopay”.',
      );
      return;
    }
    Navigator.of(context).pop(draft);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final listening = _phase == _VoicePhase.listening;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Tutup',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Catat Suara'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              Semantics(
                button: true,
                label: listening ? 'Selesai bicara' : 'Mulai bicara',
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: listening ? _finish : (_phase == _VoicePhase.failed ? _start : null),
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
                                color: cs.primaryContainer.withValues(alpha: listening ? 0.22 : 0),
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
                          _phase == _VoicePhase.failed ? Icons.mic_off_rounded : Icons.mic_rounded,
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
                  _VoicePhase.preparing => Text('Menyiapkan mikrofon…', style: tt.titleMedium),
                  _VoicePhase.listening => Column(
                    children: [
                      Text(
                        _transcript.isEmpty ? 'Mendengarkan…' : _transcript,
                        textAlign: TextAlign.center,
                        style: tt.headlineSmall,
                      ),
                      if (_transcript.isEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Contoh: “kopi dua puluh ribu pakai gopay”',
                          textAlign: TextAlign.center,
                          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                  _VoicePhase.failed => Text(
                    _error ?? '',
                    textAlign: TextAlign.center,
                    style: tt.bodyLarge?.copyWith(color: cs.error),
                  ),
                },
              ),
              const Spacer(),
              if (listening)
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _finish,
                  child: const Text('Selesai'),
                ),
              if (_phase == _VoicePhase.failed) ...[
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _start,
                  child: const Text('Coba lagi'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => Navigator.of(context).pop(_partial ?? const QuickDraft()),
                  child: const Text('Isi manual'),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Suara diproses di perangkat dan tidak diunggah.',
                style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
