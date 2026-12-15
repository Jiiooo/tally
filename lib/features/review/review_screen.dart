import 'package:flutter/material.dart';

import '../../core/empty_state.dart';

class ReviewScreen extends StatelessWidget {
  const ReviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Perlu dicek')),
      body: const EmptyState(
        icon: Icons.fact_check_outlined,
        title: 'Semuanya beres',
        message: 'Tidak ada email yang perlu dicek.',
      ),
    );
  }
}
