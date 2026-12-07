import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/spare_part_model.dart';

enum LabelQueueStatus { pending, printing, printed, failed }

/// Mal kabul toplu etiket kuyruğundaki tek satır.
@immutable
class LabelQueueItem {
  final SparePart part;
  final int quantity;
  final LabelQueueStatus status;

  /// Son baskının motoru ve hedefi (ör. "Ethernet (TCP/IP 9100) → 192.168.1.50:9100").
  final String? resultText;

  /// Bu satır için stok artışı uygulandı mı? (tekrar basımda çift artışı önler)
  final bool stockAdded;

  const LabelQueueItem({
    required this.part,
    this.quantity = 1,
    this.status = LabelQueueStatus.pending,
    this.resultText,
    this.stockAdded = false,
  });

  String get key => part.id ?? part.barcode ?? part.oemCode ?? part.name;

  LabelQueueItem copyWith({
    SparePart? part,
    int? quantity,
    LabelQueueStatus? status,
    String? resultText,
    bool? stockAdded,
  }) {
    return LabelQueueItem(
      part: part ?? this.part,
      quantity: quantity ?? this.quantity,
      status: status ?? this.status,
      resultText: resultText ?? this.resultText,
      stockAdded: stockAdded ?? this.stockAdded,
    );
  }
}

/// Toplu etiket kuyruğu (uygulama açık kaldıkça korunur).
class LabelQueueNotifier extends Notifier<List<LabelQueueItem>> {
  @override
  List<LabelQueueItem> build() => const [];

  /// Parçayı ekler; zaten varsa adedini artırır. Dönen değer: satırın yeni adedi.
  int add(SparePart part, {int quantity = 1}) {
    final key = LabelQueueItem(part: part).key;
    final idx = state.indexWhere((e) => e.key == key);
    if (idx >= 0) {
      final current = state[idx];
      final next = current.copyWith(
        quantity: (current.quantity + quantity).clamp(1, 999),
        status: LabelQueueStatus.pending,
      );
      state = [...state]..[idx] = next;
      return next.quantity;
    }
    final item = LabelQueueItem(part: part, quantity: quantity.clamp(1, 999));
    state = [...state, item];
    return item.quantity;
  }

  void setQuantity(String key, int quantity) {
    state = [
      for (final e in state)
        if (e.key == key) e.copyWith(quantity: quantity.clamp(1, 999)) else e,
    ];
  }

  void update(String key, LabelQueueItem Function(LabelQueueItem) fn) {
    state = [
      for (final e in state)
        if (e.key == key) fn(e) else e,
    ];
  }

  void remove(String key) {
    state = state.where((e) => e.key != key).toList();
  }

  void removePrinted() {
    state = state.where((e) => e.status != LabelQueueStatus.printed).toList();
  }

  void clear() => state = const [];
}

final labelQueueProvider =
    NotifierProvider<LabelQueueNotifier, List<LabelQueueItem>>(
  LabelQueueNotifier.new,
);
