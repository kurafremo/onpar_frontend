/// Esnek fiyatlandırma hesapları (backend `services/erp_finance.py` ile birebir).
///
/// Tüm hesaplar kuruş (int) bazında yapılır; float toplama hatası oluşmaz.
library;

/// Genel / satır indirim modu.
enum DiscountMode {
  /// Yüzde (%)
  percent('PERCENT', '%'),

  /// Tutar (₺)
  amount('AMOUNT', '₺'),

  /// Anlaşılan son tutar (fark iskonto; yukarı ise ek ücret)
  finalTotal('FINAL_TOTAL', 'Son Tutar');

  const DiscountMode(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static DiscountMode? fromApi(String? raw) {
    final v = (raw ?? '').trim().toUpperCase();
    for (final m in DiscountMode.values) {
      if (m.apiValue == v) return m;
    }
    return null;
  }
}

/// TL değerini kuruşa çevirir (yarım yukarı yuvarlama).
int toCents(num value) => (value * 100).round();

/// Kuruşu TL'ye çevirir.
double fromCents(int cents) => cents / 100.0;

/// Yalnız 2 hane hassasiyetle yuvarlar.
double round2(num value) => fromCents(toCents(value));

/// Ara toplama uygulanacak indirim tutarını döner.
///
/// - [DiscountMode.percent]: 0..100 arası; ara toplam × oran.
/// - [DiscountMode.amount]: ara toplamı aşamaz.
/// - [DiscountMode.finalTotal]: `ara toplam − son tutar`; negatif ise ek ücrettir.
double computeDiscount(double subtotal, DiscountMode? mode, double? value) {
  final sub = toCents(subtotal);
  final v = value ?? 0;
  if (mode == null || v < 0) return 0;
  switch (mode) {
    case DiscountMode.percent:
      if (v > 100) throw ArgumentError('İndirim oranı %100\'ü aşamaz.');
      return fromCents((sub * v / 100).round());
    case DiscountMode.amount:
      final c = toCents(v);
      if (c > sub) throw ArgumentError('İndirim tutarı ara toplamı aşamaz.');
      return fromCents(c);
    case DiscountMode.finalTotal:
      return fromCents(sub - toCents(v));
  }
}

/// Satır sonucu.
class LineTotal {
  const LineTotal(this.gross, this.discount, this.net);
  final double gross;
  final double discount;
  final double net;
}

/// Satır bazlı (birim × adet) brüt/indirim/net hesabı.
LineTotal computeLineTotal(
  double unitPrice,
  num quantity,
  DiscountMode? mode,
  double? value,
) {
  final gross = fromCents((toCents(unitPrice) * quantity).round());
  // FINAL_TOTAL'da indirim negatif olabilir (ek ücret); net = istenen son tutar.
  final disc = computeDiscount(gross, mode, value);
  return LineTotal(gross, disc, round2(gross - disc));
}

/// İndirim oranı (%) – personel limit kontrolü için.
double discountPercent(double gross, double net) {
  if (gross <= 0 || net >= gross) return 0;
  return round2((gross - net) * 100 / gross);
}

/// Toplamı ağırlıklara göre kuruş hassasiyetinde dağıtır; kalan kuruş son kaleme eklenir.
List<double> allocateProportionally(List<double> weights, double total) {
  if (weights.isEmpty) return const [];
  final w = weights.map(toCents).toList();
  final sumW = w.fold<int>(0, (a, b) => a + b);
  final t = toCents(total);
  if (sumW == 0) {
    final out = List<int>.filled(w.length, 0);
    out[out.length - 1] = t;
    return out.map(fromCents).toList();
  }
  final out = <int>[];
  var used = 0;
  for (var i = 0; i < w.length; i++) {
    if (i == w.length - 1) {
      out.add(t - used);
    } else {
      final share = (t * w[i] / sumW).round();
      out.add(share);
      used += share;
    }
  }
  return out.map(fromCents).toList();
}

/// Karma/kısmi ödeme satırı.
class PaymentPart {
  const PaymentPart(this.method, this.amount);
  final String method;
  final double amount;

  Map<String, dynamic> toJson() => {'payment_method': method, 'amount': round2(amount)};
}

/// Ödeme bölme sonucu: peşin alınan, cariye kalan.
class PaymentSplitResult {
  const PaymentSplitResult(this.paid, this.remainder, this.parts);
  final double paid;
  final double remainder;
  final List<PaymentPart> parts;
}

/// Ödeme satırlarını doğrular (Açık Hesap satırları yok sayılır). Fazla ödeme hatadır.
PaymentSplitResult splitPayment(double total, List<PaymentPart> parts) {
  final clean = parts
      .where((p) => p.amount > 0 && !p.method.toLowerCase().contains('açık hesap'))
      .toList();
  final paid = clean.fold<int>(0, (a, p) => a + toCents(p.amount));
  final t = toCents(total);
  if (paid > t) {
    throw ArgumentError('Ödeme toplamı (${fromCents(paid)}) satış tutarını aşıyor.');
  }
  return PaymentSplitResult(fromCents(paid), fromCents(t - paid), clean);
}

/// Zararına satış kontrolü: net tutar maliyetin altında mı?
bool isBelowCost(double net, double cost) => cost > 0 && toCents(net) < toCents(cost);

/// WhatsApp `wa.me` için telefon normalizasyonu: 0532... → 90532...
String? normalizeWhatsAppPhone(String? raw) {
  final digits = (raw ?? '').replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;
  if (digits.startsWith('90') && digits.length == 12) return digits;
  if (digits.startsWith('0') && digits.length == 11) return '9$digits';
  if (digits.length == 10 && digits.startsWith('5')) return '90$digits';
  return digits.length >= 10 ? digits : null;
}
