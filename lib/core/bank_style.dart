import 'package:flutter/material.dart';

import '../data/models.dart';
import '../parsers/bank_parser.dart';
import 'tally_logo.dart';
import 'language.dart';

/// Warna kartu per bank (null = "Semua") dan warna teks di atasnya (≥ 4.5:1).
/// Bukan logo atau warna resmi bank atau dompet digital.
({Color fill, Color ink}) bankCardColors(Bank? bank, Brightness brightness) => switch (bank) {
      null => (fill: tallyLime, ink: tallyInk),
      Bank.mandiri => (fill: const Color(0xFF2456E0), ink: Colors.white),
      Bank.bni => (fill: const Color(0xFFFF7A45), ink: const Color(0xFF1F0B02)),
      Bank.blu => brightness == Brightness.dark
          ? (fill: const Color(0xFFE6E8EC), ink: const Color(0xFF15171A))
          : (fill: const Color(0xFF23262C), ink: Colors.white),
      Bank.jago => (fill: const Color(0xFFF2B705), ink: const Color(0xFF1A1404)),
      // BRI dan BCA keluarga biru seperti banknya, tetapi nila tua dan biru baja:
      // berbeda dari Mandiri dan DANA. SeaBank merah bata.
      Bank.bri => brightness == Brightness.dark
          ? (fill: const Color(0xFF8FA8FF), ink: const Color(0xFF0A1233))
          : (fill: const Color(0xFF16296B), ink: Colors.white),
      Bank.bca => brightness == Brightness.dark
          ? (fill: const Color(0xFFA9D7FF), ink: const Color(0xFF07192B))
          : (fill: const Color(0xFF3F6E9E), ink: Colors.white),
      Bank.seabank => brightness == Brightness.dark
          ? (fill: const Color(0xFFF0685C), ink: const Color(0xFF1F0503))
          : (fill: const Color(0xFFB3261E), ink: Colors.white),
      // Bank tanpa pembaca email (hanya catatan manual): sengaja bukan warna resmi.
      Bank.cimb => brightness == Brightness.dark
          ? (fill: const Color(0xFFDDF9D2), ink: const Color(0xFF0C1E05))
          : (fill: const Color(0xFF308307), ink: Colors.white),
      Bank.ocbc => brightness == Brightness.dark
          ? (fill: const Color(0xFFBEEBEF), ink: const Color(0xFF051C1E))
          : (fill: const Color(0xFF228087), ink: Colors.white),
      Bank.permata => brightness == Brightness.dark
          ? (fill: const Color(0xFFA35AF6), ink: const Color(0xFF11051E))
          : (fill: const Color(0xFF480D5E), ink: Colors.white),
      Bank.jenius => brightness == Brightness.dark
          ? (fill: const Color(0xFFF1C49D), ink: const Color(0xFF1E1105))
          : (fill: const Color(0xFF660C05), ink: Colors.white),
      Bank.superbank => brightness == Brightness.dark
          ? (fill: const Color(0xFFD5CAF2), ink: const Color(0xFF0C051E))
          : (fill: const Color(0xFF8E42FF), ink: Colors.white),
      Bank.danamon => brightness == Brightness.dark
          ? (fill: const Color(0xFF4DE8DC), ink: const Color(0xFF051E1E))
          : (fill: const Color(0xFF155156), ink: Colors.white),
      Bank.uob => brightness == Brightness.dark
          ? (fill: const Color(0xFFFAA3F4), ink: const Color(0xFF1E051D))
          : (fill: const Color(0xFFC91DC9), ink: Colors.white),
      Bank.bsi => brightness == Brightness.dark
          ? (fill: const Color(0xFFFCC0C4), ink: const Color(0xFF1E0507))
          : (fill: const Color(0xFF5E0D33), ink: Colors.white),
      Bank.btn => brightness == Brightness.dark
          ? (fill: const Color(0xFFF55BD0), ink: const Color(0xFF1E0519))
          : (fill: const Color(0xFF931582), ink: Colors.white),
      // Dompet digital: terang di tema gelap, pekat di tema terang, sehingga
      // warnanya juga terbaca sebagai batang grafik di atas latar.
      Bank.gopay => brightness == Brightness.dark
          ? (fill: const Color(0xFF2FC7A0), ink: const Color(0xFF04201A))
          : (fill: const Color(0xFF0A6E55), ink: Colors.white),
      Bank.ovo => brightness == Brightness.dark
          ? (fill: const Color(0xFFB69CFF), ink: const Color(0xFF170B33))
          : (fill: const Color(0xFF5B34A8), ink: Colors.white),
      Bank.dana => brightness == Brightness.dark
          ? (fill: const Color(0xFF5CCBF0), ink: const Color(0xFF041C26))
          : (fill: const Color(0xFF08688F), ink: Colors.white),
      Bank.shopeepay => brightness == Brightness.dark
          ? (fill: const Color(0xFFFF7FA8), ink: const Color(0xFF2B0713))
          : (fill: const Color(0xFFB4205A), ink: Colors.white),
      Bank.unknown => brightness == Brightness.dark
          ? (fill: const Color(0xFF9BA0AA), ink: const Color(0xFF15171A))
          : (fill: const Color(0xFF545A63), ink: Colors.white),
    };

String bankCardName(Bank? bank) => switch (bank) {
      null => tr('Semua', 'All'),
      Bank.mandiri => "Livin' Mandiri",
      Bank.bni => 'wondr BNI',
      Bank.blu => 'blu BCA Digital',
      Bank.jago => 'Bank Jago',
      Bank.bri => 'BRImo',
      Bank.bca => 'myBCA',
      Bank.seabank => 'SeaBank',
      Bank.cimb || Bank.ocbc || Bank.permata || Bank.jenius || Bank.superbank => bank.label,
      Bank.danamon || Bank.uob || Bank.bsi || Bank.btn => bank.label,
      Bank.gopay || Bank.ovo || Bank.dana || Bank.shopeepay => bank.label,
      Bank.unknown => tr('Sumber lain', 'Other sources'),
    };
