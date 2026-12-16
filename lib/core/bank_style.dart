import 'package:flutter/material.dart';

import '../parsers/bank_parser.dart';
import 'tally_logo.dart';

/// Warna kartu per bank (null = "Semua") dan warna teks di atasnya (≥ 4.5:1).
/// Bukan logo atau warna resmi bank.
({Color fill, Color ink}) bankCardColors(Bank? bank, Brightness brightness) => switch (bank) {
      null => (fill: tallyLime, ink: tallyInk),
      Bank.mandiri => (fill: const Color(0xFF2456E0), ink: Colors.white),
      Bank.bni => (fill: const Color(0xFFFF7A45), ink: const Color(0xFF1F0B02)),
      Bank.blu => brightness == Brightness.dark
          ? (fill: const Color(0xFFE6E8EC), ink: const Color(0xFF15171A))
          : (fill: const Color(0xFF23262C), ink: Colors.white),
      Bank.jago => (fill: const Color(0xFFF2B705), ink: const Color(0xFF1A1404)),
    };

String bankCardName(Bank? bank) => switch (bank) {
      null => 'Semua',
      Bank.mandiri => "Livin' Mandiri",
      Bank.bni => 'wondr BNI',
      Bank.blu => 'blu BCA Digital',
      Bank.jago => 'Bank Jago',
    };
