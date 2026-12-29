// Real-world metro line colours for the course's metro map: the Japanese course (Persian side) draws Tokyo-style
// lines, the Persian course (Japanese side) Tehran-style lines. They are signage colours, not theme colours, so the
// map keeps them in every theme; station signs are white with dark ink, like the real signs.
import 'package:flutter/painting.dart';

abstract final class MetroColors {
  /// Tokyo Metro / Toei line colours (Ginza, Marunouchi, Tozai, Chiyoda, Hanzomon, Yurakucho, Namboku, Fukutoshin order).
  static const tokyo = [Color(0xFFF39700), Color(0xFFE60012), Color(0xFF00A7DB), Color(0xFF009944), Color(0xFF8F76D6), Color(0xFFC1A470), Color(0xFF00ADA9), Color(0xFF9C5E31)];

  /// Tehran Metro line colours (lines 1–7).
  static const tehran = [Color(0xFFE0001B), Color(0xFF2B3990), Color(0xFF3FA9E0), Color(0xFFE8B800), Color(0xFF00A650), Color(0xFFEF5BA1), Color(0xFF8E2C8E)];

  /// Sign face, sign ink, and the softer ink of an unfilled station marker.
  static const sign = Color(0xFFFFFFFF);
  static const ink = Color(0xFF222222);
  static const inkSoft = Color(0xFF333333);
}
