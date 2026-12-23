import 'package:material_ui/material_ui.dart';

import '../widgets/erp_button.dart';

/// Star Global Ceramic — Centralized Brand Color System
/// Derived directly from the Star Global Ceramic logo:
/// Architectural Jet Black, Ceramic Crimson Red, and Crisp Porcelain White.
abstract final class BrandColors {
  // Primary Brand Crimson (Logo lower-right diamond & "CERAMIC" logotype)
  static const Color primary = Color(0xFFC4161C);
  static const Color primaryDark = Color(0xFF991B1B);
  static const Color primaryDeep = Color(0xFF7F1D1D);
  static const Color primarySoft = Color(0xFFFEF2F2);
  static const Color primaryTint = Color(0xFFFEE2E2);
  static const Color primaryBorder = Color(0xFFFECACA);

  // Architectural Jet Black / Obsidian (Logo upper-left diamond & "STAR GLOBAL")
  static const Color obsidian = Color(0xFF0E0E11);
  static const Color charcoal = Color(0xFF16161A);
  static const Color charcoalElevated = Color(0xFF1F1F25);
  static const Color charcoalBorder = Color(0xFF2B2B33);
  static const Color ink = Color(0xFF111114);
  static const Color inkSecondary = Color(0xFF3F3F46);

  // Porcelain Neutrals (Clean Ceramic Surfaces)
  static const Color canvas = Color(0xFFF7F7F8);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFF4F4F5);
  static const Color border = Color(0xFFE4E4E7);
  static const Color borderStrong = Color(0xFFD4D4D8);
  static const Color textMuted = Color(0xFF71717A);
  static const Color textLightOnDark = Color(0xFFA1A1AA);
  static const Color textPrimaryOnDark = Color(0xFFFAFAFA);

  // Semantic Status Colors
  static const Color success = Color(0xFF059669);
  static const Color successSoft = Color(0xFFECFDF5);
  static const Color warning = Color(0xFFD97706);
  static const Color warningSoft = Color(0xFFFFFBEB);
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerSoft = Color(0xFFFEF2F2);

  static const String logoAssetPath = 'assets/star_global_logo.jpg';
  static const String brandName = 'Star Global Ceramic';
  static const String brandTagline = 'ERP & POS Management Suite';
}

/// Complete Material 3 ThemeData for Star Global Ceramic ERP.
abstract final class BrandTheme {
  static ThemeData get lightTheme {
    final colorScheme = const ColorScheme.light(
      primary: BrandColors.primary,
      onPrimary: Colors.white,
      primaryContainer: BrandColors.primaryTint,
      onPrimaryContainer: BrandColors.primaryDeep,
      secondary: BrandColors.charcoal,
      onSecondary: Colors.white,
      secondaryContainer: BrandColors.surfaceSubtle,
      onSecondaryContainer: BrandColors.ink,
      tertiary: BrandColors.primaryDark,
      onTertiary: Colors.white,
      error: BrandColors.danger,
      onError: Colors.white,
      surface: BrandColors.surface,
      onSurface: BrandColors.ink,
      surfaceContainerLowest: BrandColors.surface,
      surfaceContainerLow: BrandColors.canvas,
      surfaceContainer: BrandColors.surfaceSubtle,
      surfaceContainerHigh: Color(0xFFEAEAEF),
      surfaceContainerHighest: BrandColors.border,
      onSurfaceVariant: BrandColors.textMuted,
      outline: BrandColors.borderStrong,
      outlineVariant: BrandColors.border,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: BrandColors.canvas,
      canvasColor: BrandColors.canvas,
      dividerColor: BrandColors.border,
      appBarTheme: const AppBarTheme(
        backgroundColor: BrandColors.obsidian,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: BrandColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: BrandColors.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: BrandColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        titleTextStyle: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: BrandColors.ink,
          letterSpacing: -0.2,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: BrandColors.canvas,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: BrandColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: BrandColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: BrandColors.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: BrandColors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: BrandColors.danger, width: 1.6),
        ),
        labelStyle: const TextStyle(
          color: BrandColors.textMuted,
          fontSize: 13.5,
        ),
        hintStyle: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 13.5),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: BrandColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: BrandColors.primarySoft,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: BrandColors.primary, size: 22);
          }
          return const IconThemeData(color: BrandColors.textMuted, size: 22);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: BrandColors.primary,
            );
          }
          return const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: BrandColors.textMuted,
          );
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: BrandColors.obsidian,
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        behavior: SnackBarBehavior.floating,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: BrandColors.primary,
        foregroundColor: Colors.white,
        elevation: 2,
      ),
      dividerTheme: const DividerThemeData(
        color: BrandColors.border,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: ErpButton.filledButtonTheme,
      outlinedButtonTheme: ErpButton.outlinedButtonTheme,
      textButtonTheme: ErpButton.textButtonTheme,
      elevatedButtonTheme: ErpButton.elevatedButtonTheme,
      segmentedButtonTheme: ErpButton.segmentedButtonTheme,
      chipTheme: ErpButton.chipTheme,
    );
  }
}

/// Reusable Star Global Ceramic logo plaque rendered cleanly on white ceramic framing.
class StarGlobalLogo extends StatelessWidget {
  final double size;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final bool showBorder;
  final bool elevated;

  const StarGlobalLogo({
    super.key,
    this.size = 42,
    this.borderRadius = 10,
    this.padding = const EdgeInsets.all(3),
    this.showBorder = true,
    this.elevated = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(borderRadius),
        border: showBorder
            ? Border.all(color: BrandColors.border, width: 1)
            : null,
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(
          (borderRadius - 2).clamp(2, borderRadius),
        ),
        child: SizedBox.expand(
          child: Image.asset(
            BrandColors.logoAssetPath,
            // This logo has a single bundled resolution. An explicit scale
            // uses ExactAssetImage without reading AssetManifest.bin.
            scale: 1,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Center(
              child: Icon(Icons.diamond_rounded, color: BrandColors.primary),
            ),
          ),
        ),
      ),
    );
  }
}
