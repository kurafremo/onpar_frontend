import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/utils/erp_discount.dart';
import '../models/spare_part_model.dart';

// Sepetteki her bir ürünü ve miktarını tutacak sınıf
class CartItem {
  final SparePart part;
  final int quantity;

  /// Yalnız bu satış için özel birim fiyat (katalog değişmez). `null` = katalog satış fiyatı.
  final double? unitPriceOverride;

  /// Satır indirimi (% veya ₺). `null` = indirim yok.
  final DiscountMode? lineDiscountMode;
  final double? lineDiscountValue;

  CartItem({
    required this.part,
    this.quantity = 1,
    this.unitPriceOverride,
    this.lineDiscountMode,
    this.lineDiscountValue,
  });

  /// Uygulanan birim fiyat.
  double get unitPrice => unitPriceOverride ?? part.sellPrice;

  /// Satır brüt/indirim/net (kuruş hassasiyetinde).
  LineTotal get line =>
      computeLineTotal(unitPrice, quantity, lineDiscountMode, lineDiscountValue);

  double get netTotal => line.net;

  /// Katalog fiyatından farklı fiyat veya satır indirimi var mı?
  bool get hasCustomPricing =>
      (unitPriceOverride != null && toCents(unitPriceOverride!) != toCents(part.sellPrice)) ||
      (lineDiscountMode != null && (lineDiscountValue ?? 0) > 0);

  CartItem copyWith({SparePart? part, int? quantity}) {
    return CartItem(
      part: part ?? this.part,
      quantity: quantity ?? this.quantity,
      unitPriceOverride: unitPriceOverride,
      lineDiscountMode: lineDiscountMode,
      lineDiscountValue: lineDiscountValue,
    );
  }

  CartItem withPricing({
    double? unitPriceOverride,
    DiscountMode? lineDiscountMode,
    double? lineDiscountValue,
  }) {
    return CartItem(
      part: part,
      quantity: quantity,
      unitPriceOverride: unitPriceOverride,
      lineDiscountMode: lineDiscountMode,
      lineDiscountValue: lineDiscountValue,
    );
  }
}

// Sepet State Yöneticisi (Riverpod Notifier)
class CartNotifier extends Notifier<List<CartItem>> {
  @override
  List<CartItem> build() => []; // Başlangıçta sepet boş

  // Sepete ürün ekle (Eğer ürün zaten varsa miktarını artırır)
  void addToCart(SparePart part, {int quantity = 1}) {
    final existingIndex = state.indexWhere((item) => item.part.id == part.id);
    
    if (existingIndex >= 0) {
      // Ürün zaten sepette var, miktarını güncelle
      final updatedItem = state[existingIndex].copyWith(
        quantity: state[existingIndex].quantity + quantity,
      );
      state = [
        ...state.sublist(0, existingIndex),
        updatedItem,
        ...state.sublist(existingIndex + 1),
      ];
    } else {
      // Ürün sepette yok, yeni ekle
      state = [...state, CartItem(part: part, quantity: quantity)];
    }
  }

  // Sepetten ürün çıkar
  void removeFromCart(String partId) {
    state = state.where((item) => item.part.id != partId).toList();
  }

  // Ürün miktarını doğrudan güncelle (+ / - butonları için)
  void updateQuantity(String partId, int quantity) {
    if (quantity <= 0) {
      removeFromCart(partId);
      return;
    }
    
    final existingIndex = state.indexWhere((item) => item.part.id == partId);
    if (existingIndex >= 0) {
      final updatedItem = state[existingIndex].copyWith(quantity: quantity);
      state = [
        ...state.sublist(0, existingIndex),
        updatedItem,
        ...state.sublist(existingIndex + 1),
      ];
    }
  }

  /// Satır fiyatı / satır indirimi (yalnız bu satış; katalog değişmez).
  void setLinePricing(
    String partId, {
    double? unitPriceOverride,
    DiscountMode? lineDiscountMode,
    double? lineDiscountValue,
  }) {
    state = [
      for (final item in state)
        if (item.part.id == partId)
          item.withPricing(
            unitPriceOverride: unitPriceOverride,
            lineDiscountMode: lineDiscountMode,
            lineDiscountValue: lineDiscountValue,
          )
        else
          item,
    ];
  }

  // Sepeti tamamen boşalt
  void clearCart() {
    state = [];
  }

  // Sepetin genel toplam tutarını hesapla
  double get totalPrice {
    return fromCents(state.fold<int>(0, (sum, item) => sum + toCents(item.netTotal)));
  }
}

// Tüm uygulamadan erişilecek Global Provider
final cartProvider = NotifierProvider<CartNotifier, List<CartItem>>(() {
  return CartNotifier();
});