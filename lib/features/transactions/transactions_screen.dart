import 'package:flutter/material.dart';

import '../../core/empty_state.dart';

class TransactionsScreen extends StatelessWidget {
  const TransactionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Transaksi')),
      body: const EmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'Belum ada transaksi',
        message: 'Transaksi dari email m-banking akan muncul di sini.',
      ),
    );
  }
}
