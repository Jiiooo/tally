import 'package:flutter/material.dart';

import '../data/models.dart';

const _icons = <String, IconData>{
  'restaurant': Icons.restaurant_outlined,
  'directions_car': Icons.directions_car_outlined,
  'shopping_bag': Icons.shopping_bag_outlined,
  'receipt_long': Icons.receipt_long_outlined,
  'swap_horiz': Icons.swap_horiz,
  'movie': Icons.movie_outlined,
  'autorenew': Icons.autorenew,
  'more_horiz': Icons.more_horiz,
};

IconData categoryIcon(Category? c) => _icons[c?.icon] ?? Icons.label_outline;

String categoryName(Category? c) => c?.name ?? 'Tanpa kategori';

/// Warna dari DB, diterangkan pada tema gelap agar tetap kontras.
Color categoryColor(Category? c, Brightness brightness) {
  final hex = int.tryParse((c?.color ?? '').replaceFirst('#', ''), radix: 16);
  final base = Color(0xFF000000 | (hex ?? 0x8A8578));
  return brightness == Brightness.dark ? Color.lerp(base, Colors.white, 0.3)! : base;
}

/// Lingkaran ikon kategori 40dp.
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar(this.category, {super.key});
  final Category? category;

  @override
  Widget build(BuildContext context) {
    final color = categoryColor(category, Theme.of(context).brightness);
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
      child: Icon(categoryIcon(category), size: 20, color: color),
    );
  }
}

/// Pilihan kategori tunggal dalam bentuk chip.
class CategoryPicker extends StatelessWidget {
  const CategoryPicker({
    super.key,
    required this.categories,
    required this.selected,
    required this.onSelected,
  });

  final List<Category> categories;
  final String? selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        children: [
          for (final c in categories)
            ChoiceChip(
              avatar: c.id == selected ? null : Icon(categoryIcon(c), size: 18),
              label: Text(c.name),
              selected: c.id == selected,
              onSelected: (_) => onSelected(c.id),
            ),
        ],
      );
}
