import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/category_style.dart';
import '../../core/limits.dart';
import '../../core/motion.dart';
import '../../data/ledger_controller.dart';
import '../../data/models.dart';
import '../../core/language.dart';

/// Lembar "Kategori baru". Mengembalikan id kategori yang dibuat, null bila batal.
Future<String?> showNewCategory(BuildContext context, LedgerController ledger) =>
    showModalBottomSheet<String>(
      barrierLabel: tr('Tutup', 'Close'),
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Kategori baru', 'New category'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            CategoryForm(
              ledger: ledger,
              // Lembar yang sudah mulai ditutup tidak boleh menutup layar di bawahnya.
              onSaved: (id) {
                if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop(id);
              },
            ),
          ]),
        ),
      ),
    );

/// Nama, ikon, dan warna dengan pratinjau. [category] null = buat baru.
class CategoryForm extends StatefulWidget {
  const CategoryForm({super.key, required this.ledger, this.category, required this.onSaved});

  final LedgerController ledger;
  final Category? category;
  final ValueChanged<String> onSaved;

  @override
  State<CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<CategoryForm> {
  /// Isian awal ubah: label yang terlihat, bukan selalu nama tersimpan.
  late String _prefill = widget.category?.plainLabel ?? '';
  late final _name = TextEditingController(text: _prefill);
  late String _icon = widget.category?.icon ?? 'more_horiz';
  late String _color = widget.category?.color ?? categorySwatches.first.hex;
  bool _saving = false;
  String? _error;

  bool get _locked => widget.category?.isFallback ?? false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final old = widget.category;
    String? error;
    String? id = old?.id;
    if (old == null) {
      (:error, :id) =
          await widget.ledger.createCategory(name: _name.text, icon: _icon, color: _color);
    } else {
      error = await widget.ledger
          // Isian tidak disentuh: nama tersimpan tidak diganti terjemahannya.
          .updateCategory(old,
              name: _name.text == _prefill ? old.name : _name.text,
              icon: _icon,
              color: _color);
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      // Tersimpan di server tetapi muat ulang gagal tetap punya id.
      _error = error;
      // Sesudah tersimpan, isian ini titik awal berikutnya.
      if (error == null) _prefill = _name.text;
    });
    if (error == null && id != null) widget.onSaved(id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    final typed = _name.text.trim();
    final preview = Category(
        id: '', name: typed.isEmpty ? tr('Nama kategori', 'Category name') : typed, icon: _icon, color: _color);
    // Isian yang tidak disentuh tidak diperiksa: label Inggrisnya bisa kembar
    // dengan kategori buatan lama.
    final untouched = widget.category != null && _name.text == _prefill;
    final invalid = _locked || typed.isEmpty || untouched
        ? null
        : widget.ledger.categoryNameError(typed, exceptId: widget.category?.id);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MergeSemantics(
        child: Semantics(
          label: tr('Pratinjau', 'Preview'),
          child: Row(children: [
            CategoryAvatar(preview),
            const SizedBox(width: 12),
            Expanded(child: Text(preview.name, style: theme.textTheme.titleMedium)),
          ]),
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        key: const Key('category-name'),
        controller: _name,
        enabled: !_locked,
        maxLength: maxCategoryName,
        autofocus: widget.category == null,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() => _error = null),
        decoration: InputDecoration(labelText: tr('Nama', 'Name'), errorText: invalid, errorMaxLines: 3),
      ),
      if (_locked)
        Text(
            tr('Lainnya menampung transaksi yang belum punya kategori, jadi namanya tetap dan '
            'tidak bisa dihapus.', "Other holds transactions that don't have a category, so its name is fixed and it can't be deleted."),
            style: muted),
      const SizedBox(height: 16),
      Semantics(header: true, child: Text(tr('Ikon', 'Icon'), style: theme.textTheme.titleMedium)),
      const SizedBox(height: 8),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final MapEntry(:key, value: icon) in categoryIcons.entries)
          _Choice(
            key: ValueKey('icon-$key'),
            label: tr('Ikon ${categoryIconLabels[key]}', 'Icon ${categoryIconLabels[key]}'),
            selected: key == _icon,
            onTap: () => setState(() => _icon = key),
            fill: key == _icon ? cs.primaryContainer : cs.surfaceContainer,
            child: Icon(icon,
                size: 22, color: key == _icon ? cs.onPrimaryContainer : cs.onSurface),
          ),
      ]),
      const SizedBox(height: 16),
      Semantics(header: true, child: Text(tr('Warna', 'Color'), style: theme.textTheme.titleMedium)),
      const SizedBox(height: 8),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final s in categorySwatches)
          _Choice(
            key: ValueKey('color-${s.hex}'),
            label: tr('Warna ${s.label}', 'Color ${s.label}'),
            selected: s.hex == _color,
            onTap: () => setState(() => _color = s.hex),
            fill: categoryColor(
                Category(id: '', name: '', color: s.hex), theme.brightness),
            // Terpilih ditandai centang dan bingkai, bukan warna saja.
            child: s.hex == _color
                ? Icon(Icons.check_rounded, color: cs.surface)
                : const SizedBox.shrink(),
          ),
      ]),
      if (_error case final error?) ...[
        const SizedBox(height: 12),
        Semantics(liveRegion: true, child: Text(error, style: TextStyle(color: cs.error))),
      ],
      const SizedBox(height: 16),
      PressableScale(
        child: FilledButton(
          onPressed: _saving || (!_locked && (typed.isEmpty || invalid != null)) ? null : _save,
          child: Text(_saving ? tr('Menyimpan…', 'Saving…') : tr('Simpan', 'Save')),
        ),
      ),
    ]);
  }
}

/// Kotak pilihan 48dp.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.fill,
    required this.child,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color fill;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void pick() {
      HapticFeedback.selectionClick();
      onTap();
    }

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: pick,
      child: InkWell(
        onTap: pick,
        borderRadius: BorderRadius.circular(15),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
                width: 3,
                color: selected ? Theme.of(context).colorScheme.onSurface : Colors.transparent),
          ),
          child: child,
        ),
      ),
    );
  }
}
