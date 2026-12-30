import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/plate_utils.dart';
import '../models/sale_record_model.dart';
import '../models/sales_history_page_model.dart';
import '../repositories/spare_part_repository.dart';
import 'auth_provider.dart';
import 'spare_part_provider.dart';

const int kLedgerPageSize = 50;

/// Dışa aktarma sunucunun izin verdiği en büyük sayfayla toplanır; üst sınır aşılırsa yarım liste verilmez.
const int kLedgerExportPageSize = 200;
const int kLedgerExportLimit = 5000;

enum LedgerDatePreset {
  today('Bugün'),
  yesterday('Dün'),
  last7Days('Son 7 Gün'),
  thisMonth('Bu Ay'),
  lastMonth('Geçen Ay'),
  all('Tüm Zamanlar'),
  custom('Özel Tarih Aralığı');

  const LedgerDatePreset(this.label);
  final String label;
}

/// Testte sabitlenebilen saat.
final ledgerClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// Bilgisayarın saat dilimi ne olursa olsun Türkiye takvim günü (sunucu da günü TSİ'ye göre keser).
DateTime ledgerToday(DateTime now) {
  final tr = now.toUtc().add(const Duration(hours: 3));
  return DateTime(tr.year, tr.month, tr.day);
}

/// Satış defteri ekranının seçimleri. [offset] dışındaki her değişiklik ilk sayfaya döner.
class SalesLedgerQuery {
  final LedgerDatePreset preset;
  final DateTime? customStart;
  final DateTime? customEnd;
  final String plate;
  final String search;
  final String paymentMethod;
  final int offset;

  const SalesLedgerQuery({
    this.preset = LedgerDatePreset.today,
    this.customStart,
    this.customEnd,
    this.plate = '',
    this.search = '',
    this.paymentMethod = '',
    this.offset = 0,
  });

  SalesLedgerQuery _with({
    LedgerDatePreset? preset,
    DateTime? customStart,
    DateTime? customEnd,
    String? plate,
    String? search,
    String? paymentMethod,
    int offset = 0,
  }) =>
      SalesLedgerQuery(
        preset: preset ?? this.preset,
        customStart: customStart ?? this.customStart,
        customEnd: customEnd ?? this.customEnd,
        plate: plate ?? this.plate,
        search: search ?? this.search,
        paymentMethod: paymentMethod ?? this.paymentMethod,
        offset: offset,
      );

  /// Çalışan yalnız bugünü görür; yönetici seçtiği aralığı.
  (DateTime?, DateTime?) range(DateTime today, {required bool isAdmin}) {
    DateTime day(int offset) => DateTime(today.year, today.month, today.day + offset);
    if (!isAdmin) return (today, today);
    return switch (preset) {
      LedgerDatePreset.today => (today, today),
      LedgerDatePreset.yesterday => (day(-1), day(-1)),
      LedgerDatePreset.last7Days => (day(-6), today),
      LedgerDatePreset.thisMonth => (DateTime(today.year, today.month), today),
      LedgerDatePreset.lastMonth => (
          DateTime(today.year, today.month - 1),
          DateTime(today.year, today.month, 0),
        ),
      LedgerDatePreset.all => (null, null),
      LedgerDatePreset.custom => (customStart, customEnd),
    };
  }

  SalesHistoryFilter toFilter(DateTime today, {required bool isAdmin}) {
    final (start, end) = range(today, isAdmin: isAdmin);
    return SalesHistoryFilter(
      startDate: start,
      endDate: end,
      plate: plate,
      search: search,
      paymentMethod: paymentMethod,
    );
  }
}

class SalesLedgerQueryNotifier extends Notifier<SalesLedgerQuery> {
  @override
  SalesLedgerQuery build() => const SalesLedgerQuery();

  void setPreset(LedgerDatePreset preset) {
    if (preset != state.preset) state = state._with(preset: preset);
  }

  void setCustomRange(DateTime start, DateTime end) =>
      state = state._with(preset: LedgerDatePreset.custom, customStart: start, customEnd: end);

  void setText({required String plate, required String search}) {
    final normalized = PlateUtils.normalize(plate);
    final term = search.trim();
    if (normalized == state.plate && term == state.search) return;
    state = state._with(plate: normalized, search: term);
  }

  void setPaymentMethod(String method) {
    if (method != state.paymentMethod) state = state._with(paymentMethod: method);
  }

  void setOffset(int offset) => state = state._with(offset: offset < 0 ? 0 : offset);
}

final salesLedgerQueryProvider =
    NotifierProvider.autoDispose<SalesLedgerQueryNotifier, SalesLedgerQuery>(SalesLedgerQueryNotifier.new);

/// Ekrandaki sayfa. Filtre değişince sağlayıcı yeniden kurulur; önceki istekten geç gelen yanıt atılır.
final salesLedgerPageProvider = FutureProvider.autoDispose<SalesHistoryPage>((ref) async {
  ref.watch(salesDataVersionProvider);
  final query = ref.watch(salesLedgerQueryProvider);
  final isAdmin = isManagerOrOwner(ref.watch(userRoleProvider).value);
  final repository = ref.read(sparePartRepositoryProvider);
  final filter = query.toFilter(ledgerToday(ref.read(ledgerClockProvider)()), isAdmin: isAdmin);

  final page = await repository.getSalesHistoryPage(filter, offset: query.offset, limit: kLedgerPageSize);
  if (page.items.isNotEmpty || page.total == 0 || !ref.mounted) return page;
  // Son sayfadaki kayıtlar bu arada silindi: boş sayfa yerine son dolu sayfayı göster.
  final lastOffset = (page.total - 1) ~/ kLedgerPageSize * kLedgerPageSize;
  return repository.getSalesHistoryPage(filter, offset: lastOffset, limit: kLedgerPageSize);
});

/// Filtreye uyan bütün kayıtlar (dışa aktarma ve virman fişi için).
Future<SalesHistoryPage> fetchAllLedgerSales(SparePartRepository repository, SalesHistoryFilter filter) async {
  final byId = <String, SaleRecord>{}; // arada yeni satış girerse sayfalar kayar; aynı kayıt iki kez yazılmaz
  var offset = 0;
  while (true) {
    final page = await repository.getSalesHistoryPage(filter, offset: offset, limit: kLedgerExportPageSize);
    if (page.total > kLedgerExportLimit) {
      throw Exception(
        'Seçimde ${page.total} kayıt var; en çok $kLedgerExportLimit kayıt dışa aktarılabilir. Tarih aralığını daraltın.',
      );
    }
    for (final sale in page.items) {
      byId[sale.id ?? sale.clientTransactionId] = sale;
    }
    offset += page.items.length;
    if (!page.hasMore || page.items.isEmpty) {
      return SalesHistoryPage(
        items: byId.values.toList(),
        total: page.total,
        limit: page.limit,
        offset: 0,
        hasMore: false,
        summary: page.summary,
      );
    }
  }
}
