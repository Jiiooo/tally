import 'package:flutter/material.dart';

import '../../core/empty_state.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ringkasan')),
      body: const EmptyState(
        icon: Icons.space_dashboard_outlined,
        title: 'Belum ada data',
        message: 'Hubungkan Gmail agar pengeluaran dari m-banking tercatat otomatis.',
      ),
    );
  }
}
