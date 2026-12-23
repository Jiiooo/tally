import 'package:flutter/material.dart';

import '../data/models.dart';

/// Ikon yang ditawarkan; kuncinya disimpan di `categories.icon`.
const categoryIcons = <String, IconData>{
  'restaurant': Icons.restaurant_outlined,
  'local_cafe': Icons.local_cafe_outlined,
  'directions_car': Icons.directions_car_outlined,
  'local_gas_station': Icons.local_gas_station_outlined,
  'flight': Icons.flight_outlined,
  'hotel': Icons.hotel_outlined,
  'shopping_bag': Icons.shopping_bag_outlined,
  'checkroom': Icons.checkroom_outlined,
  'devices': Icons.devices_outlined,
  'spa': Icons.spa_outlined,
  'smoking_rooms': Icons.smoking_rooms_outlined,
  'receipt_long': Icons.receipt_long_outlined,
  'home': Icons.home_outlined,
  'medical_services': Icons.medical_services_outlined,
  'fitness_center': Icons.fitness_center_outlined,
  'sports_esports': Icons.sports_esports_outlined,
  'movie': Icons.movie_outlined,
  'school': Icons.school_outlined,
  'card_giftcard': Icons.card_giftcard_outlined,
  'volunteer_activism': Icons.volunteer_activism_outlined,
  'child_care': Icons.child_care_outlined,
  'pets': Icons.pets_outlined,
  'savings': Icons.savings_outlined,
  'swap_horiz': Icons.swap_horiz,
  'autorenew': Icons.autorenew,
  'more_horiz': Icons.more_horiz,
};

/// Label ikon untuk pembaca layar.
const categoryIconLabels = <String, String>{
  'restaurant': 'makan',
  'local_cafe': 'kopi',
  'directions_car': 'kendaraan',
  'local_gas_station': 'bahan bakar',
  'flight': 'perjalanan',
  'hotel': 'penginapan',
  'shopping_bag': 'belanja',
  'checkroom': 'pakaian',
  'devices': 'elektronik',
  'spa': 'kecantikan',
  'smoking_rooms': 'rokok dan vape',
  'receipt_long': 'tagihan',
  'home': 'rumah',
  'medical_services': 'kesehatan',
  'fitness_center': 'olahraga',
  'sports_esports': 'gim',
  'movie': 'hiburan',
  'school': 'pendidikan',
  'card_giftcard': 'hadiah',
  'volunteer_activism': 'donasi',
  'child_care': 'bayi dan anak',
  'pets': 'hewan',
  'savings': 'tabungan',
  'swap_horiz': 'transfer',
  'autorenew': 'langganan',
  'more_horiz': 'lainnya',
};

const categorySwatches = <({String hex, String label})>[
  (hex: '#D9822B', label: 'jingga'),
  (hex: '#C4473A', label: 'merah'),
  (hex: '#C74375', label: 'merah muda'),
  (hex: '#8E5BA8', label: 'ungu'),
  (hex: '#5866C4', label: 'nila'),
  (hex: '#3B7EA1', label: 'biru'),
  (hex: '#2F9E9E', label: 'toska'),
  (hex: '#5B8C3A', label: 'hijau'),
  (hex: '#8C8422', label: 'zaitun'),
  (hex: '#9C6B45', label: 'cokelat'),
  (hex: '#6B7B8C', label: 'abu kebiruan'),
  (hex: '#8A8578', label: 'abu'),
];

IconData categoryIcon(Category? c) => categoryIcons[c?.icon] ?? Icons.label_outline;

String categoryName(Category? c) => c?.name ?? 'Tanpa kategori';

/// Warna dari DB, diterangkan pada tema gelap agar tetap kontras.
Color categoryColor(Category? c, Brightness brightness) {
  final hex = int.tryParse((c?.color ?? '').replaceFirst('#', ''), radix: 16);
  final base = Color(0xFF000000 | (hex ?? 0x8A8578));
  return brightness == Brightness.dark ? Color.lerp(base, Colors.white, 0.3)! : base;
}

/// Kotak ikon kategori 44dp.
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar(this.category, {super.key});
  final Category? category;

  @override
  Widget build(BuildContext context) {
    final color = categoryColor(category, Theme.of(context).brightness);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(15)),
      child: Icon(categoryIcon(category), size: 22, color: color),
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
    this.onCreate,
  });

  final List<Category> categories;
  final String? selected;
  final ValueChanged<String> onSelected;

  /// Bila diisi, ada chip "Kategori baru".
  final VoidCallback? onCreate;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 0,
        children: [
          for (final c in categories)
            ChoiceChip(
              showCheckmark: true,
              avatar: c.id == selected ? null : Icon(categoryIcon(c), size: 18),
              label: Text(c.name),
              selected: c.id == selected,
              onSelected: (_) => onSelected(c.id),
            ),
          if (onCreate != null)
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Kategori baru'),
              onPressed: onCreate,
            ),
        ],
      );
}
