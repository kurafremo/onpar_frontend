import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/core/services/app_update_service.dart';
import 'package:on_par/core/services/csv_export_service.dart';
import 'package:on_par/core/theme/erp_theme.dart';
import 'package:on_par/core/widgets/erp_command_palette.dart';
import 'package:on_par/core/widgets/erp_ui.dart';
import 'package:on_par/features/spare_parts/models/sale_record_model.dart';
import 'package:on_par/features/spare_parts/views/receipt_detail_page.dart';
import 'package:on_par/main.dart';

void main() {
  testWidgets('OnParApp unauthenticated boot renders LoginPage with ERP branding',
      (WidgetTester tester) async {
    final prevErrorBuilder = ErrorWidget.builder;
    addTearDown(() {
      ErrorWidget.builder = prevErrorBuilder;
    });

    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appUpdateInfoProvider.overrideWith((ref) async => null),
          ],
          child: const OnParApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sisteme Giriş'), findsOneWidget);
      expect(find.text('SİSTEME GİRİŞ YAP'), findsOneWidget);
      // Anonim kayıt kapalı: hesap yalnız Patron tarafından açılır
      expect(find.text('Yeni sistem hesabı oluştur'), findsNothing);
      expect(find.text('Beni Hatırla'), findsOneWidget);
    } finally {
      ErrorWidget.builder = prevErrorBuilder;
    }
  });

  testWidgets('ErpDataTable and ErpPlateBadge render sticky headers and tabular figures',
      (WidgetTester tester) async {
    String? tappedItem;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        home: Scaffold(
          body: SizedBox(
            width: 1100,
            height: 500,
            child: ErpDataTable<Map<String, String>>(
              columns: const [
                ErpTableColumn(label: 'Plaka', fixedWidth: 150),
                ErpTableColumn(label: 'OEM Kodu', flex: 2),
                ErpTableColumn(
                  label: 'Tutar',
                  fixedWidth: 140,
                  alignment: Alignment.centerRight,
                ),
              ],
              items: const [
                {'plate': '01ONP999', 'oem': '04E115561H', 'price': '₺1.450,00'},
              ],
              onRowTap: (row) => tappedItem = row['oem'],
              rowBuilder: (context, row, _) => [
                ErpPlateBadge(plate: row['plate']!),
                ErpCodePill(text: row['oem']!),
                Text(row['price']!, style: AppTheme.tabular()),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('PLAKA'), findsOneWidget);
    expect(find.text('OEM KODU'), findsOneWidget);
    expect(find.text('TUTAR'), findsOneWidget);
    expect(find.text('01ONP999'), findsOneWidget);
    expect(find.text('04E115561H'), findsOneWidget);

    await tester.tap(find.text('04E115561H'));
    await tester.pump();
    expect(tappedItem, equals('04E115561H'));
  });

  testWidgets('Ctrl+K shortcut opens ErpCommandPaletteDialog and Esc closes it',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.keyK, control: true):
                    () => ErpCommandPaletteDialog.show(context),
              },
              child: const Focus(
                autofocus: true,
                child: Scaffold(body: Center(child: Text('Masaüstü Kabuk'))),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.byType(ErpCommandPaletteDialog), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(ErpCommandPaletteDialog), findsNothing);
  });

  test('AppUpdateInfo.isNewerVersion compares semver accurately', () {
    expect(AppUpdateInfo.isNewerVersion('4.7.0', '4.8.0'), isTrue);
    expect(AppUpdateInfo.isNewerVersion('4.7.0', '5.0.0'), isTrue);
    expect(AppUpdateInfo.isNewerVersion('4.7.0', '4.7.1'), isTrue);
    expect(AppUpdateInfo.isNewerVersion('4.7.0', '4.7.0'), isFalse);
    expect(AppUpdateInfo.isNewerVersion('4.7.0', '4.6.9'), isFalse);
  });

  test('CsvExportService builds UTF-8 BOM CSV with semicolon delimiter and escaping', () {
    final csv = CsvExportService.buildUtf8BomCsv(
      headers: ['Parça Adı', 'Fiyat'],
      rows: [
        ['Bosch "Aerotwin"; Silecek', '450.50'],
      ],
    );
    expect(csv.startsWith('\uFEFF'), isTrue);
    expect(csv, contains('Parça Adı;Fiyat'));
    expect(csv, contains('"Bosch ""Aerotwin""; Silecek";450.50'));
  });

  testWidgets('TOROS_VIRMAN SaleRecord parses work order metadata and renders ReceiptDetailPage in Dark Mode',
      (WidgetTester tester) async {
    final record = SaleRecord.fromJson({
      'id': 501,
      'spare_part_id': 12,
      'part_name': 'Bosch Ön Fren Balatası',
      'quantity': 2,
      'unit_price': 750.50,
      'total_price': 1501.00,
      'payment_method': 'TOROS_VIRMAN',
      'sale_type': 'TOROS_VIRMAN',
      'work_order_id': 44,
      'work_order_number': 'TOROS-2026-0044',
      'vehicle_plate': '34ONP44',
      'buyer_name': 'Ahmet Demir',
      'sale_date': '2026-12-01T08:00:00Z',
    });

    expect(record.isTorosVirman, isTrue);
    expect(record.paymentMethodLabel, equals('Toros Virman'));
    expect(record.workOrderNumber, equals('TOROS-2026-0044'));
    expect(record.vehiclePlate, equals('34ONP44'));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: ReceiptDetailPage(
          receiptId: 'TOROS-2026-0044',
          records: [record],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Toros Virman Satış Detayı'), findsOneWidget);
    expect(find.text('Toros Virman'), findsOneWidget);
    expect(find.text('İŞ EMRİ: TOROS-2026-0044'), findsOneWidget);
    expect(find.text('34ONP44'), findsOneWidget);
    expect(find.text('Bosch Ön Fren Balatası'), findsOneWidget);
  });
}
