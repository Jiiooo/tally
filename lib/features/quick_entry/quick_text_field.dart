import 'package:flutter/material.dart';

import '../../data/ledger_controller.dart';
import '../../quick_entry/quick_text_parser.dart';
import '../manual/manual_form_sheet.dart';
import '../../core/language.dart';

/// Kolom "Catat cepat" di Ringkasan: "Kopi 20rb gopay" -> lembar konfirmasi.
class QuickTextField extends StatefulWidget {
  const QuickTextField({super.key, required this.ledger});

  final LedgerController ledger;

  @override
  State<QuickTextField> createState() => _QuickTextFieldState();
}

class _QuickTextFieldState extends State<QuickTextField> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final draft = parseQuickText(text, english: isEnglish);
    if (draft.amount == null) {
      setState(() => _error = tr('Nominal tidak terbaca. Contoh: Kopi 20rb gopay', "Couldn't read the amount. Example: Coffee 20k gopay"));
      return;
    }
    setState(() => _error = null);
    FocusScope.of(context).unfocus();
    final saved = await showManualForm(context, widget.ledger, draft: draft);
    if (saved == true && mounted) _controller.clear();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: TextField(
      key: const Key('quick-text'),
      controller: _controller,
      textInputAction: TextInputAction.send,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: (_) => _submit(),
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      decoration: InputDecoration(
        hintText: tr('Catat: Kopi 20rb gopay', 'Add: Coffee 20k gopay'),
        prefixIcon: const Icon(Icons.bolt_rounded),
        errorText: _error,
        suffixIcon: IconButton(
          tooltip: tr('Catat', 'Add'),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.arrow_upward_rounded),
          onPressed: _submit,
        ),
      ),
    ),
  );
}
