import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:on_par/features/executive/models/executive_dashboard_model.dart';
import 'package:on_par/features/executive/providers/executive_provider.dart';
import 'package:on_par/features/executive/repositories/executive_repository.dart';
import 'package:on_par/features/executive/views/executive_dashboard_page.dart';

class _FakeExecutiveRepository extends ExecutiveRepository {
  final List<int> settledTxIds = [];

  @override
  Future<ExecutiveDashboardSummaryData> getSummary({
    String period = 'today',
  }) async {
    return ExecutiveDashboardSummaryData(
      period: period,
      generatedAt: DateTime(2026, 11, 21, 16, 55),
      consolidated: const ExecutiveConsolidatedKpis(
        totalRevenue: 18500.75,
        onparRevenue: 11200.50,
        torosRevenue: 7300.25,
        torosKasaBalance: 9400.00,
        onparPeriodCashRevenue: 8200.50,
        pendingVirmanTotal: 2500.50,
        pendingVirmanCount: 1,
        settledVirmanTotal: 14000.00,
        settledTodayTotal: 900.00,
        totalReceivables: 6300.00,
        totalSupplierPayables: 4200.00,
        netWorkingPosition: 19700.50,
      ),
      onpar: const OnparExecutiveStats(
        periodRevenue: 11200.50,
        periodCashRevenue: 8200.50,
        periodCreditRevenue: 3000.00,
        periodSalesCount: 8,
        periodItemsSold: 14,
        estimatedGrossProfit: 3900.00,
        totalPartsCount: 240,
        criticalStockCount: 1,
        outOfStockCount: 1,
        lowStockTotalCount: 2,
        inventoryCostValue: 180000.00,
        inventoryRetailValue: 265000.00,
        customersReceivable: 4500.00,
        suppliersPayable: 4200.00,
        pendingPriceApprovalsCount: 2,
        activeOpportunitiesCount: 1,
        paymentBreakdown: {'Nakit': 5000, 'Kredi Kartı': 3200.50, 'Açık Hesap': 3000},
      ),
      toros: const TorosExecutiveStats(
        periodRevenue: 7300.25,
        periodPartsRevenue: 2800.25,
        periodLaborRevenue: 4500.00,
        periodCollectedAmount: 7300.25,
        closedOrdersCount: 3,
        activeWorkOrdersCount: 5,
        createdCount: 1,
        diagnosticsCount: 1,
        inProgressCount: 2,
        awaitingPaymentCount: 1,
        urgentActiveCount: 1,
        awaitingPaymentAmount: 2400.00,
        torosKasaBalance: 9400.00,
        torosCustomersReceivable: 1800.00,
        torosCustomersCount: 45,
        torosVehiclesCount: 62,
      ),
      intercompany: ExecutiveIntercompanySummary(
        torosKasaBalance: 9400.00,
        pendingSettlementTotal: 2500.50,
        pendingSettlementCount: 1,
        settledTodayTotal: 900.00,
        settledTotal: 14000.00,
        settledPeriodTotal: 3000.00,
        torosNetCashAfterVirman: 6899.50,
        pendingTransactions: [
          ExecutiveIntercompanyTxItem(
            id: 101,
            sourceCompany: 'TOROS',
            targetCompany: 'ONPAR',
            transactionType: 'CROSS_COMPANY_COLLECTION_VIRMAN',
            customerName: 'Kaya Oto',
            workOrderNumber: 'TOROS-2026-0042',
            amount: 2500.50,
            paymentMethod: 'Nakit',
            status: 'PENDING_SETTLEMENT',
            description: 'Parça cari tahsilatı',
            createdAt: DateTime(2026, 11, 21, 14, 20),
          ),
        ],
        recentSettledTransactions: const [],
      ),
      recentActivities: [
        ExecutiveActivityItem(
          id: 1,
          username: 'ahmet_usta',
          action: 'WORK_ORDER_PAYMENT',
          entity: 'work_orders',
          details: 'İş Emri #TOROS-2026-0042 Tahsilat: 3500 TL',
          createdAt: DateTime(2026, 11, 21, 15, 0),
        ),
      ],
    );
  }

  @override
  Future<ExecutiveRevenueChartData> getRevenueChart({int days = 7}) async {
    final pts = List.generate(
      days,
      (i) => RevenueChartPoint(
        date: '2026-11-${(i + 1).toString().padLeft(2, '0')}',
        label: days == 7 ? ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'][i % 7] : '${i + 1}.11',
        torosTotal: 1000.0 * (i % 5 + 1),
        onparTotal: 1500.0 * (i % 4 + 1),
        combinedTotal: 1000.0 * (i % 5 + 1) + 1500.0 * (i % 4 + 1),
      ),
    );
    return ExecutiveRevenueChartData(
      days: days,
      torosPeriodTotal: 18000,
      onparPeriodTotal: 27000,
      combinedPeriodTotal: 45000,
      points: pts,
    );
  }

  @override
  Future<ExecutiveAlertsData> getAlerts() async {
    return ExecutiveAlertsData(
      generatedAt: DateTime(2026, 11, 21, 16, 55),
      pendingVirmansCount: 1,
      pendingVirmansTotal: 2500.50,
      awaitingPaymentCount: 1,
      awaitingPaymentTotal: 2400.00,
      criticalStockCount: 1,
      pendingVirmans: [
        ExecutiveIntercompanyTxItem(
          id: 101,
          sourceCompany: 'TOROS',
          targetCompany: 'ONPAR',
          transactionType: 'CROSS_COMPANY_COLLECTION_VIRMAN',
          customerName: 'Kaya Oto',
          workOrderNumber: 'TOROS-2026-0042',
          amount: 2500.50,
          paymentMethod: 'Nakit',
          status: 'PENDING_SETTLEMENT',
          createdAt: DateTime(2026, 11, 21, 14, 20),
        ),
      ],
      awaitingPaymentWorkOrders: const [
        AwaitingPaymentWorkOrderAlert(
          id: 42,
          orderNumber: 'TOROS-2026-0042',
          plateNumber: '34ABC123',
          vehicleInfo: 'VW Passat',
          customerName: 'Mehmet Yılmaz',
          priority: 'URGENT',
          status: 'AWAITING_PAYMENT',
          grandTotal: 2400.00,
          paidAmount: 0.0,
          remainingAmount: 2400.00,
        ),
      ],
      criticalStockParts: const [
        CriticalStockPartAlert(
          id: 7,
          name: 'Mann Yağ Filtresi',
          brand: 'Mann',
          oemCode: 'OEM-YF-03',
          stockQuantity: 0,
          minStockAlert: 5,
          sellPrice: 300.00,
          buyPrice: 150.00,
        ),
      ],
    );
  }

  @override
  Future<Map<String, dynamic>> settleIntercompanyTransaction(int txId) async {
    settledTxIds.add(txId);
    return {'id': txId, 'status': 'SETTLED'};
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('tr_TR', null);
  });

  testWidgets(
      'ExecutiveDashboardPage renders desktop & mobile layouts without overflow and opens Settlement Modal',
      (WidgetTester tester) async {
    final fakeRepo = _FakeExecutiveRepository();

    // 1. Desktop (1280x1000) testi
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          executiveRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: const MaterialApp(home: ExecutiveDashboardPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Toros Tamirhane Cirosu'), findsOneWidget);
    expect(find.text('OnPar Yedek Parça Cirosu'), findsOneWidget);
    expect(find.text('Toros Kasa Bakiyesi'), findsOneWidget);
    expect(find.text('Bekleyen Şirketler Arası Virman'), findsOneWidget);
    expect(find.text('Gelir Karşılaştırma Grafiği'), findsOneWidget);
    expect(find.text('Operasyonel Aksiyon Merkezi'), findsOneWidget);
    expect(find.text('34ABC123'), findsOneWidget);

    // 2. Virman KPI kartına tıkla -> Gün Sonu Mahsuplaşma Modalı açılmalı ve settle çağrılmalı
    await tester.tap(find.text('Bekleyen Şirketler Arası Virman'));
    await tester.pumpAndSettle();

    expect(find.text('Gün Sonu Mahsuplaşma Merkezi'), findsOneWidget);
    await tester.tap(find.text('Mahsuplaştır').first);
    await tester.pumpAndSettle();
    expect(fakeRepo.settledTxIds, contains(101));

    // Modalı kapat ve mobil genişlikte (390x844) overflow olmadığını doğrula
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.text('Executive Dashboard'), findsOneWidget);
  });
}
