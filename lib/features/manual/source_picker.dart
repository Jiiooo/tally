import 'package:flutter/material.dart';

import '../../core/language.dart';
import '../../data/models.dart';
import '../../parsers/bank_parser.dart';

/// Kelompok pemilih sumber dana: yang sudah dipakai, bank lain, lalu dompet
/// digital. Menurut abjad di tiap kelompok, tiap sumber sekali saja.
List<(String, List<Bank>)> sourceGroups(Set<Bank> used) {
  final sorted = [...Bank.selectable]
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  final mine = [for (final b in sorted) if (used.contains(b)) b];
  List<Bank> rest(bool banks) =>
      [for (final b in sorted) if (!used.contains(b) && b.isBank == banks) b];
  return [
    (tr('Sudah dipakai', 'Used before'), mine),
    (mine.any((b) => b.isBank) ? tr('Bank lain', 'Other banks') : tr('Bank', 'Banks'), rest(true)),
    (tr('Dompet digital', 'E-wallets'), rest(false)),
  ].where((group) => group.$2.isNotEmpty).toList();
}

/// Isian "Sumber dana": tampak seperti dropdown, membuka lembar berkelompok.
class SourceField extends StatelessWidget {
  const SourceField({
    super.key,
    required this.selected,
    required this.used,
    required this.onSelected,
  });

  final Bank? selected;
  final Set<Bank> used;
  final ValueChanged<Bank> onSelected;

  Future<void> _open(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showModalBottomSheet<Bank>(
      barrierLabel: tr('Tutup', 'Close'),
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _SourceSheet(selected: selected, used: used),
    );
    if (picked != null && context.mounted) onSelected(picked);
  }

  @override
  Widget build(BuildContext context) {
    final label = tr('Sumber dana', 'Paid with');
    final value = selected?.label ?? tr('Pilih', 'Choose');
    return Semantics(
      button: true,
      label: label,
      value: value,
      onTap: () => _open(context),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(context),
        child: InputDecorator(
          decoration: InputDecoration(labelText: label),
          child: Row(
            children: [
              Expanded(child: Text(value, style: Theme.of(context).textTheme.titleMedium)),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceSheet extends StatefulWidget {
  const _SourceSheet({required this.selected, required this.used});

  final Bank? selected;
  final Set<Bank> used;

  @override
  State<_SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends State<_SourceSheet> {
  final _selectedKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Pilihan sekarang langsung terlihat walau berada jauh di bawah.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _selectedKey.currentContext;
      if (target != null) Scrollable.ensureVisible(target, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: 16 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Semantics(
              header: true,
              child: Text(tr('Sumber dana', 'Paid with'), style: theme.textTheme.titleLarge),
            ),
          ),
          for (final (heading, banks) in sourceGroups(widget.used)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Semantics(
                header: true,
                child: Text(
                  heading,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            for (final b in banks)
              KeyedSubtree(
                key: b == widget.selected ? _selectedKey : null,
                child: ListTile(
                  key: ValueKey('source-${b.name}'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  title: Text(b.label),
                  selected: b == widget.selected,
                  selectedColor: theme.colorScheme.primary,
                  trailing: b == widget.selected ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(context).pop(b),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
