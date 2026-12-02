import 'package:flutter/material.dart';

/// Palette and type from gawago_color_practice.html, shared with the web app.
class GawaGoColors {
  const GawaGoColors._();

  static const fontBody = 'PlusJakartaSans';
  static const fontHeading = 'SpaceGrotesk';

  // Dark surfaces: sidebar, top bar and the landing page.
  static const sidebar = Color(0xFF1A2415);
  static const deepGreen = Color(0xFF1F2A19);
  static const cardGreen = Color(0xFF29341F);
  static const panelGreen = Color(0xFF29341F);
  static const borderGreen = Color(0x1FF5F1E6);
  static const mutedText = Color(0xFFC2CBAF);
  static const sidebarSection = Color(0xFF7C8870);
  static const cream = Color(0xFFF5F1E6);

  // Leaf green. `primary` fills buttons and chips (with [onPrimary] text on
  // top); `leafDeep` is the readable shade for text and icons on cream.
  static const primary = Color(0xFF9EBF5E);
  static const primaryStrong = Color(0xFF8AAF4C);
  static const primaryLight = Color(0xFFB9D383);
  static const leafDeep = Color(0xFF5C7A34);
  static const onPrimary = Color(0xFF1B2412);
  static const leafTint = Color(0x249EBF5E);
  static const leafLine = Color(0x739EBF5E);

  // Light workspace.
  static const workspace = Color(0xFFE4D8B8);
  static const surface = Color(0xFFFBF7EB);
  static const surfaceMuted = Color(0xFFF1E7CC);
  static const input = Color(0xFFF0E7CC);
  static const inputBorder = Color(0xFFDED7C4);
  static const border = Color(0xFFE4DBC5);
  static const line = Color(0x141F2A19);
  static const lineStrong = Color(0x291F2A19);

  static const ink = Color(0xFF1F2A19);
  static const text = Color(0xFF1F2A19);
  static const textMuted = Color(0xFF6B7460);
  static const textFaint = Color(0xFF8B9480);

  // The web's --gg-ink-muted and --gg-leaf-text: grey and green text that
  // sits straight on the beige [workspace], where [textMuted] is too light
  // to read (about 3.4:1; these are 4.8:1).
  static const inkMuted = Color(0xFF565E4E);
  static const leafText = Color(0xFF4A632A);

  static const danger = Color(0xFFB5573E);
  static const logout = Color(0xFFD08A76);
}
