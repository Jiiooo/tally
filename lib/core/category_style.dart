import 'package:flutter/material.dart';

import '../data/models.dart';
import 'language.dart';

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
Map<String, String> get categoryIconLabels => {
  'restaurant': tr('makan', 'food'),
  'local_cafe': tr('kopi', 'coffee'),
  'directions_car': tr('kendaraan', 'vehicle'),
  'local_gas_station': tr('bahan bakar', 'fuel'),
  'flight': tr('perjalanan', 'travel'),
  'hotel': tr('penginapan', 'lodging'),
  'shopping_bag': tr('belanja', 'shopping'),
  'checkroom': tr('pakaian', 'clothes'),
  'devices': tr('elektronik', 'electronics'),
  'spa': tr('kecantikan', 'beauty'),
  'smoking_rooms': tr('rokok dan vape', 'smoking and vaping'),
  'receipt_long': tr('tagihan', 'bills'),
  'home': tr('rumah', 'home'),
  'medical_services': tr('kesehatan', 'health'),
  'fitness_center': tr('olahraga', 'sports'),
  'sports_esports': tr('gim', 'games'),
  'movie': tr('hiburan', 'entertainment'),
  'school': tr('pendidikan', 'education'),
  'card_giftcard': tr('hadiah', 'gift'),
  'volunteer_activism': tr('donasi', 'donation'),
  'child_care': tr('bayi dan anak', 'baby and kids'),
  'pets': tr('hewan', 'pets'),
  'savings': tr('tabungan', 'savings'),
  'swap_horiz': tr('transfer', 'transfer'),
  'autorenew': tr('langganan', 'subscriptions'),
  'more_horiz': tr('lainnya', 'other'),
};

List<({String hex, String label})> get categorySwatches => [
  (hex: '#D9822B', label: tr('jingga', 'orange')),
  (hex: '#C4473A', label: tr('merah', 'red')),
  (hex: '#C74375', label: tr('merah muda', 'pink')),
  (hex: '#8E5BA8', label: tr('ungu', 'purple')),
  (hex: '#5866C4', label: tr('nila', 'indigo')),
  (hex: '#3B7EA1', label: tr('biru', 'blue')),
  (hex: '#2F9E9E', label: tr('toska', 'teal')),
  (hex: '#5B8C3A', label: tr('hijau', 'green')),
  (hex: '#8C8422', label: tr('zaitun', 'olive')),
  (hex: '#9C6B45', label: tr('cokelat', 'brown')),
  (hex: '#6B7B8C', label: tr('abu kebiruan', 'blue gray')),
  (hex: '#8A8578', label: tr('abu', 'gray')),
];

IconData categoryIcon(Category? c) => categoryIcons[c?.icon] ?? Icons.label_outline;

String categoryName(Category? c) => c?.label ?? tr('Tanpa kategori', 'No category');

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
              label: Text(c.label),
              selected: c.id == selected,
              onSelected: (_) => onSelected(c.id),
            ),
          if (onCreate != null)
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: Text(tr('Kategori baru', 'New category')),
              onPressed: onCreate,
            ),
        ],
      );
}
