# Rotmeet Design System

Rotmeet projesi için merkezi stil ve component rehberi. Tüm sayfalar bu design system'i kullanmalıdır.

---

## 📐 Renk Paleti

### Temel Renkler

| İsim | Hex | RGB | Kullanım |
|------|-----|-----|----------|
| **Primary Blue** | `#2563EB` | `37, 99, 235` | Ana aksiyon butonları, AppBar, links |
| **Primary Blue Dark** | `#1E40AF` | `30, 64, 175` | Hover / Pressed durumu |
| **Primary Blue Lite** | `#DBEAFE` | `219, 234, 254` | Arka planlar, light backgrounds |
| **Accent Green** | `#10B981` | `16, 185, 129` | Success, pozitif aksiyonlar |
| **Accent Green Dark** | `#059669` | `5, 150, 105` | Green hover |
| **Accent Green Lite** | `#D1FAE5` | `209, 250, 229` | Green background |
| **Warning Orange** | `#F59E0B` | `245, 158, 11` | Uyarılar, dikkat gerektiren durumlar |
| **Warning Orange Dark** | `#D97706` | `217, 119, 6` | Orange hover |
| **Warning Orange Lite** | `#FEF3C7` | `254, 243, 199` | Orange background |
| **Error Red** | `#EF4444` | `239, 68, 68` | Hata, tehlikeli aksiyonlar |
| **Error Red Dark** | `#DC2626` | `220, 38, 38` | Red hover |
| **Error Red Lite** | `#FEE2E2` | `254, 226, 226` | Red background |

### Nötr Renkler

| İsim | Hex | RGB | Kullanım |
|------|-----|-----|----------|
| **Gray 900** | `#111827` | `17, 24, 39` | Başlıklar, ana metinler |
| **Gray 700** | `#374151` | `55, 65, 81` | Body text, ikincil başlıklar |
| **Gray 500** | `#6B7280` | `107, 114, 128` | Yardımcı metinler, disabled durumu |
| **Gray 300** | `#D1D5DB` | `209, 213, 219` | Borders, dividers, strokes |
| **Gray 100** | `#F3F4F6` | `243, 244, 246` | Light backgrounds, inputs |
| **White** | `#FFFFFF` | `255, 255, 255` | Sayfalar, cards, surfaces |

### Kod Örneği

```dart
import 'package:rotmeet/lib/theme/app_theme.dart';

// Renk kullanımı
Container(
  color: AppTheme.primaryBlue,
  child: Text(
    'Merhaba',
    style: AppTheme.bodyLarge.copyWith(color: AppTheme.neutralWhite),
  ),
)
```

---

## 🔤 Typography

### Heading Stilleri

| Stil | Boyut | Weight | Kullanım |
|------|-------|--------|----------|
| **Heading XL** | 32px | Bold (700) | Sayfa başlıkları |
| **Heading Large** | 28px | Bold (700) | Ana bölüm başlıkları |
| **Heading Medium** | 24px | Bold (700) | Alt bölüm başlıkları |
| **Heading Small** | 20px | Semibold (600) | Kartlar, mini başlıklar |

### Body Stilleri

| Stil | Boyut | Weight | Kullanım |
|------|-------|--------|----------|
| **Body Large** | 16px | Medium (500) | Ana metinler, form etiketleri |
| **Body Medium** | 14px | Regular (400) | Standart metinler |
| **Body Small** | 12px | Regular (400) | Yardımcı metinler, timestamps |

### Label Stilleri

| Stil | Boyut | Weight | Kullanım |
|------|-------|--------|----------|
| **Label Large** | 14px | Semibold (600) | Buton metinleri |
| **Label Small** | 12px | Semibold (600) | Badge'ler, taglar |

### Kod Örneği

```dart
// Başlık
Text('Rotaları Görüntüle', style: AppTheme.headingMedium);

// Body text
Text('Bu rota 5 durak içerir', style: AppTheme.bodyMedium);

// Custom style
Text(
  'Hoş geldiniz',
  style: AppTheme.headingLarge.copyWith(
    color: AppTheme.accentGreen,
  ),
)
```

---

## 📏 Spacing (8px Grid)

Tüm aralıklar 8px'in katları. Tutarlılık için bu ölçülerden yapın.

| İsim | Değer | Kullanım |
|------|-------|----------|
| **XS** | 4px | Çok küçük gaps (nadir) |
| **S** | 8px | İkon-text arası, dense layouts |
| **M** | 16px | **Standart** — padding, margin (en çok kullanılan) |
| **L** | 24px | Bölümler arası aralık |
| **XL** | 32px | Büyük bölümler |
| **2XL** | 48px | Sayfalar arasında |

### Kod Örneği

```dart
Padding(
  padding: const EdgeInsets.all(AppTheme.spacingM), // 16px
  child: Column(
    spacing: AppTheme.spacingS, // 8px
    children: [
      Text('Başlık', style: AppTheme.headingSmall),
      SizedBox(height: AppTheme.spacingL), // 24px
      Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.spacingM,
          vertical: AppTheme.spacingS,
        ),
        child: Text('İçerik'),
      ),
    ],
  ),
)
```

---

## 🎨 Border Radius

| İsim | Değer | Kullanım |
|------|-------|----------|
| **Small** | 4px | İnce detaylar |
| **Medium** | 8px | Butonlar, input'lar (standart) |
| **Large** | 12px | Kartlar, containers |
| **XL** | 16px | Modals, dialogs |
| **Full** | 9999px | Pill buttons, avatars |

### Kod Örneği

```dart
Card(
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
  ),
  child: Padding(
    padding: const EdgeInsets.all(AppTheme.spacingM),
    child: Text('Rota Detayları'),
  ),
)
```

---

## 🌟 Shadow (Elevation)

| İsim | Blur | Offset | Kullanım |
|------|------|--------|----------|
| **Small** | 2px | (0, 1) | Subtle depth, dividers |
| **Medium** | 8px | (0, 4) | Kartlar, dropdowns |
| **Large** | 16px | (0, 8) | Modals, floating buttons |

### Kod Örneği

```dart
Container(
  decoration: BoxDecoration(
    color: AppTheme.neutralWhite,
    borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
    boxShadow: AppTheme.shadowMedium,
  ),
  child: Text('Gölgeli Container'),
)
```

---

## 🔘 Component Örnekleri

### 1. Birincil Buton (Aksiyon)

```dart
ElevatedButton(
  onPressed: () {},
  child: const Text('Hesap Oluştur'),
)
// Otomatik olarak AppTheme'den Primary Blue, padding, radius alır
```

**Görünüm:**
- Arka plan: Primary Blue
- Metin: White
- Padding: 16px (H) × 16px (V)
- Radius: 12px
- Shadow: Medium

---

### 2. İkincil Buton (Alternatif)

```dart
OutlinedButton(
  onPressed: () {},
  child: const Text('İptal'),
)
// Otomatik olarak AppTheme'den Primary Blue border alır
```

**Görünüm:**
- Arka plan: Transparent
- Border: 2px Primary Blue
- Metin: Primary Blue
- Radius: 12px

---

### 3. Text Button (Minimal)

```dart
TextButton(
  onPressed: () {},
  child: const Text('Daha fazla bilgi'),
)
// Sadece metin, hover'da background
```

**Görünüm:**
- Arka plan: Transparent
- Metin: Primary Blue
- Hover: Light background

---

### 4. TextField (Input)

```dart
TextField(
  decoration: InputDecoration(
    labelText: 'Email Adresi',
    hintText: 'ornek@email.com',
    prefixIcon: Icon(Icons.email),
  ),
)
// Otomatik olarak AppTheme'den styling alır
```

**Görünüm:**
- Arka plan: Gray 100
- Border: Gray 300
- Focus border: Primary Blue (2px)
- Radius: 8px
- Padding: 16px

---

### 5. Card (Kontainer)

```dart
Card(
  child: Padding(
    padding: const EdgeInsets.all(AppTheme.spacingM),
    child: Column(
      children: [
        Text('Rota: İstanbul - Kadıköy', style: AppTheme.headingSmall),
        SizedBox(height: AppTheme.spacingS),
        Text('3 durak', style: AppTheme.bodyMedium),
      ],
    ),
  ),
)
```

**Görünüm:**
- Arka plan: White
- Shadow: Medium
- Radius: 12px
- Padding: 16px

---

### 6. Status Badge

```dart
Container(
  padding: const EdgeInsets.symmetric(
    horizontal: AppTheme.spacingM,
    vertical: AppTheme.spacingXS,
  ),
  decoration: BoxDecoration(
    color: AppTheme.accentGreen,
    borderRadius: BorderRadius.circular(AppTheme.radiusFull),
  ),
  child: Text(
    'Aktif',
    style: AppTheme.labelSmall.copyWith(color: AppTheme.neutralWhite),
  ),
)
```

**Görünüm:**
- Renk: Status'a göre (Green = success, Orange = warning, Red = error)
- Metin: White, Bold
- Radius: Tam yuvarlak (pill shape)
- Padding: 16px (H) × 4px (V)

---

### 7. AppBar

```dart
AppBar(
  title: const Text('Yönetici Paneli'),
  actions: [
    IconButton(
      icon: const Icon(Icons.logout),
      onPressed: () {},
    ),
  ],
)
// Otomatik olarak AppTheme'den Primary Blue alır
```

**Görünüm:**
- Arka plan: Primary Blue
- Metin: White
- Elevation: 0 (flat)
- Padding: Standart Material padding

---

## 🎯 Best Practices

### ✅ Yapın

- **Spacing:** Her zaman `AppTheme.spacingM`, `spacingL` vb. kullanın (8px grid'e uyun)
- **Renkler:** `AppTheme.primaryBlue` vs. hex kodlarını elle yazmayın
- **Typography:** `AppTheme.bodyMedium` vb. hazır stilleri kullanın
- **Consistency:** Tüm sayfalar aynı padding, radius, renkleri kullanmalı

### ❌ Yapmayın

- Sabit hex kodlar yazmak (`Color(0xFF2563EB)` yerine `AppTheme.primaryBlue`)
- Random padding/margin (`EdgeInsets.all(15)` yerine `spacingM`)
- Özel renkler/fontlar sayfada tanımlamak (AppTheme'ye ekleyin)
- Material Design 3 olmayan eski stillerle karışmak

---

## 🚀 main.dart'ta Kullanım

```dart
import 'package:rotmeet/lib/theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rotmeet',
      theme: AppTheme.lightTheme, // ← Design system uygulanıyor
      home: const LoginPage(),
    );
  }
}
```

---

## 📱 Responsive Design

### Breakpoints

| Tür | Min Width | Max Width | Örnek |
|-----|-----------|-----------|--------|
| **Mobile** | 0px | 599px | Phones |
| **Tablet** | 600px | 1199px | iPads |
| **Desktop** | 1200px | ∞ | Monitors |

### Örnek Responsive Layout

```dart
LayoutBuilder(
  builder: (context, constraints) {
    if (constraints.maxWidth < 600) {
      // Mobile layout
      return Column(children: [...]);
    } else if (constraints.maxWidth < 1200) {
      // Tablet layout
      return Row(children: [
        Expanded(flex: 1, child: Sidebar()),
        Expanded(flex: 3, child: Content()),
      ]);
    } else {
      // Desktop layout
      return Row(children: [
        Expanded(flex: 2, child: Sidebar()),
        Expanded(flex: 4, child: Content()),
      ]);
    }
  },
)
```

---

## 🔧 Statüs Renkleri

Farklı statüsler için otomatik renk seçimi:

```dart
String status = 'enroute';
Color statusColor = AppTheme.getStatusColor(status);

// Sonuç: AppTheme.accentGreen
```

**Harita:** 
- `active`, `enroute`, `success` → Green
- `warning`, `pending`, `delayed` → Orange
- `error`, `failed`, `idle` → Red

---

## 📚 Kaynaklar

- **Design System:** `lib/theme/app_theme.dart`
- **Material 3:** https://m3.material.io/
- **Figma Token:** Her renk/spacing/radius `AppTheme`'de tanımlı

**Herhangi bir sorun?** `FIRESTORE_SCHEMA.md` ile beraber kullan — ortak kaynak rehberi var.

---

**Son Güncelleme:** 29 Kasım 2025
