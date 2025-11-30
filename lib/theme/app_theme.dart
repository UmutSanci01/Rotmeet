import 'package:flutter/material.dart';

/// Rotmeet Design System - Merkezi tema yönetimi
/// 
/// Renk paletinden typography'ye, spacing'den component'lere tüm stil burada tanımlanmıştır.
/// Tüm sayfalar bu theme'i kullanmalıdır.

class AppTheme {
  // ============= RENKLER =============
  
  static const Color primaryBlue = Color(0xFF2563EB);      // Ana marka rengi - Profesyonel mavi
  static const Color primaryBlueDark = Color(0xFF1E40AF);  // Hover/Press durumu
  static const Color primaryBlueLite = Color(0xFFDBEAFE);  // Background/Light variant
  
  static const Color accentGreen = Color(0xFF10B981);      // Success/Positive action - Yeşil
  static const Color accentGreenDark = Color(0xFF059669);  // Hover
  static const Color accentGreenLite = Color(0xFFD1FAE5);  // Background
  
  static const Color warningOrange = Color(0xFFF59E0B);    // Warning - Turuncu
  static const Color warningOrangeDark = Color(0xFFD97706); // Hover
  static const Color warningOrangeLite = Color(0xFFFEF3C7); // Background
  
  static const Color errorRed = Color(0xFFEF4444);         // Error/Danger - Kırmızı
  static const Color errorRedDark = Color(0xFFDC2626);     // Hover
  static const Color errorRedLite = Color(0xFFFEE2E2);     // Background
  
  static const Color neutralGray900 = Color(0xFF111827);   // Çok koyu (text, headings)
  static const Color neutralGray700 = Color(0xFF374151);   // Koyu (body text)
  static const Color neutralGray500 = Color(0xFF6B7280);   // Orta (secondary text)
  static const Color neutralGray300 = Color(0xFFD1D5DB);   // Açık (borders, dividers)
  static const Color neutralGray100 = Color(0xFFF3F4F6);   // Çok açık (backgrounds)
  static const Color neutralWhite = Color(0xFFFFFFFF);     // Beyaz
  
  // ============= TYPOGRAPHY =============
  
  static const TextStyle headingXL = TextStyle(
    fontSize: 32,
    fontWeight: FontWeight.bold,
    letterSpacing: -0.5,
    color: neutralGray900,
  );
  
  static const TextStyle headingLarge = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.bold,
    letterSpacing: -0.3,
    color: neutralGray900,
  );
  
  static const TextStyle headingMedium = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.bold,
    letterSpacing: 0,
    color: neutralGray900,
  );
  
  static const TextStyle headingSmall = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    color: neutralGray900,
  );
  
  static const TextStyle bodyLarge = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.15,
    color: neutralGray700,
  );
  
  static const TextStyle bodyMedium = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.normal,
    letterSpacing: 0.25,
    color: neutralGray700,
  );
  
  static const TextStyle bodySmall = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.normal,
    letterSpacing: 0.4,
    color: neutralGray500,
  );
  
  static const TextStyle labelLarge = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
    color: neutralGray900,
  );
  
  static const TextStyle labelSmall = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.5,
    color: neutralGray700,
  );
  
  // ============= SPACING (Standart 8px grid) =============
  
  static const double spacingXS = 4;   // Çok küçük aralık
  static const double spacingS = 8;   // Küçük aralık
  static const double spacingM = 16;  // Orta aralık (en sık kullanılan)
  static const double spacingL = 24;  // Büyük aralık
  static const double spacingXL = 32; // Çok büyük aralık
  static const double spacing2XL = 48; // İki kat büyük aralık
  
  // ============= BORDER RADIUS =============
  
  static const double radiusSmall = 4;
  static const double radiusMedium = 8;
  static const double radiusLarge = 12;
  static const double radiusXL = 16;
  static const double radiusFull = 9999;
  
  // ============= SHADOWS =============
  
  static const List<BoxShadow> shadowSmall = [
    BoxShadow(
      color: Color(0x0A000000),
      blurRadius: 2,
      offset: Offset(0, 1),
    ),
  ];
  
  static const List<BoxShadow> shadowMedium = [
    BoxShadow(
      color: Color(0x1A000000),
      blurRadius: 8,
      offset: Offset(0, 4),
    ),
  ];
  
  static const List<BoxShadow> shadowLarge = [
    BoxShadow(
      color: Color(0x2A000000),
      blurRadius: 16,
      offset: Offset(0, 8),
    ),
  ];
  
  // ============= FLUTTER THEMEDATA =============
  
  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      
      // Renkler
      primaryColor: primaryBlue,
      scaffoldBackgroundColor: neutralWhite,
      
      // AppBar
      appBarTheme: const AppBarTheme(
        backgroundColor: primaryBlue,
        foregroundColor: neutralWhite,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: neutralWhite,
          letterSpacing: 0.15,
        ),
      ),
      
      // Butonlar
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryBlue,
          foregroundColor: neutralWhite,
          padding: const EdgeInsets.symmetric(
            horizontal: spacingL,
            vertical: spacingM,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusLarge),
          ),
          textStyle: labelLarge,
          elevation: 2,
        ),
      ),
      
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primaryBlue,
          side: const BorderSide(color: primaryBlue, width: 2),
          padding: const EdgeInsets.symmetric(
            horizontal: spacingL,
            vertical: spacingM,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusLarge),
          ),
          textStyle: labelLarge,
        ),
      ),
      
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryBlue,
          padding: const EdgeInsets.symmetric(
            horizontal: spacingM,
            vertical: spacingS,
          ),
          textStyle: labelLarge,
        ),
      ),
      
      // TextFields
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: neutralGray100,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: spacingM,
          vertical: spacingM,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: neutralGray300),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: neutralGray300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: primaryBlue, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: errorRed),
        ),
        labelStyle: bodyMedium.copyWith(color: neutralGray700),
        hintStyle: bodyMedium.copyWith(color: neutralGray500),
        prefixIconColor: neutralGray500,
        suffixIconColor: neutralGray500,
      ),
      
      // Text theme
      textTheme: const TextTheme(
        displayLarge: headingXL,
        displayMedium: headingLarge,
        displaySmall: headingMedium,
        headlineMedium: headingSmall,
        titleLarge: bodyLarge,
        titleMedium: bodyMedium,
        titleSmall: bodySmall,
        bodyLarge: bodyLarge,
        bodyMedium: bodyMedium,
        bodySmall: bodySmall,
        labelLarge: labelLarge,
        labelSmall: labelSmall,
      ),
      
      // Diğer renkler
      colorScheme: ColorScheme.light(
        primary: primaryBlue,
        onPrimary: neutralWhite,
        secondary: accentGreen,
        onSecondary: neutralWhite,
        error: errorRed,
        onError: neutralWhite,
        background: neutralWhite,
        onBackground: neutralGray900,
        surface: neutralGray100,
        onSurface: neutralGray900,
      ),
    );
  }
  
  // ============= HELPER METHODS =============
  
  /// Status badge'i için renk seç
  static Color getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'active':
      case 'enroute':
      case 'success':
        return accentGreen;
      case 'warning':
      case 'pending':
      case 'delayed':
        return warningOrange;
      case 'error':
      case 'failed':
      case 'idle':
        return errorRed;
      default:
        return neutralGray500;
    }
  }
  
  /// Durum metni için uygun metin rengi
  static Color getStatusTextColor(String status) {
    return neutralWhite; // Badge'ler beyaz metin ile
  }
}
