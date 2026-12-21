import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/core/network/dio_client.dart';
import 'package:on_par/core/services/erp_pdf_helper.dart';
import 'package:on_par/core/services/printer_service.dart';
import 'package:on_par/features/spare_parts/providers/auth_provider.dart';
import 'package:on_par/features/toros/views/toros_service_form_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _customerLabel = 'Müşteri Çıktısı (Fiyatsız)';
const _ownerLabel = 'Patron Çıktısı (Maliyet & Tutarlı)';

/// Sunucu gibi davranır: istenen nüshaya göre dosya adını başlıkta döner.
class _PdfAdapter implements HttpClientAdapter {
  _PdfAdapter({this.fixedFileName, this.failOwner = false});

  /// Eski sunucu taklidi: hangi nüsha istenirse istensin aynı dosyayı döner.
  final String? fixedFileName;
  final bool failOwner;
  final List<String?> variants = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final variant = options.queryParameters['variant'] as String?;
    variants.add(variant);
    if (failOwner && variant == 'owner') return ResponseBody.fromString('{}', 403);
    final prefix = variant == 'owner' ? 'TOROS_PATRON' : 'TOROS_MUSTERI';
    final name = fixedFileName ?? '${prefix}_TOROS-2026-0007.pdf';
    return ResponseBody.fromBytes(
      [0x25, 0x50, 0x44, 0x46],
      200,
      headers: {
        'content-type': ['application/pdf'],
        'content-disposition': ['inline; filename="$name"'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeAuth extends AuthNotifier {
  _FakeAuth(this.role);
  final String role;

  @override
  AppUser? build() => AppUser(username: 'test', role: role);
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  _PdfAdapter useAdapter(_PdfAdapter adapter) {
    final original = dioClient.httpClientAdapter;
    dioClient.httpClientAdapter = adapter;
    addTearDown(() => dioClient.httpClientAdapter = original);
    return adapter;
  }

  Future<void> pumpPage(WidgetTester tester, String role, Widget page) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(() => _FakeAuth(role)),
          availableSystemPrintersProvider.overrideWith((ref) async => []),
        ],
        child: MaterialApp(home: page),
      ),
    );
  }

  /// Dio yanıtı gerçek zamanlayıcı kullanır; önizleme sürekli animasyonlu olduğundan pumpAndSettle kullanılamaz.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('PDF indirme', () {
    test('istenen nüsha sunucuya gönderilir, dosya adı sunucudan alınır', () async {
      final adapter = useAdapter(_PdfAdapter());
      final customer = await ErpPdfHelper.fetchTorosWorkOrderPdf(7, TorosPdfVariant.customer);
      final owner = await ErpPdfHelper.fetchTorosWorkOrderPdf(7, TorosPdfVariant.owner);

      expect(adapter.variants, ['customer', 'owner']);
      expect(customer.fileName, 'TOROS_MUSTERI_TOROS-2026-0007.pdf');
      expect(owner.fileName, 'TOROS_PATRON_TOROS-2026-0007.pdf');
      expect(customer.bytes, isNotEmpty);
    });

    test('nüshayı bilmeyen eski sunucunun fiyatlı formu müşteri çıktısı diye gösterilmez', () async {
      useAdapter(_PdfAdapter(fixedFileName: 'TOROS_SERVIS_FORMU_7.pdf'));
      for (final variant in TorosPdfVariant.values) {
        await expectLater(
          ErpPdfHelper.fetchTorosWorkOrderPdf(7, variant),
          throwsA(isA<TorosPdfVariantUnsupported>()),
        );
      }
    });
  });

  group('Önizleme sayfası', () {
    testWidgets('müşteri nüshasıyla açılır; patron seçilince başlık ve dosya adı değişir', (tester) async {
      final adapter = useAdapter(_PdfAdapter());
      await pumpPage(tester, 'admin', const TorosServiceFormPage(workOrderId: 7));
      await settle(tester);

      expect(adapter.variants, ['customer']);
      expect(find.text('Toros Servis Formu — Müşteri Çıktısı'), findsOneWidget);
      expect(find.textContaining('TOROS_MUSTERI_TOROS-2026-0007.pdf'), findsOneWidget);
      expect(find.text('A4 Yazdır (Yazıcı Seç)'), findsOneWidget);
      expect(find.text('PDF Olarak Kaydet'), findsOneWidget);
      expect(find.text('Aç / Paylaş'), findsOneWidget);

      await tester.tap(find.text(_ownerLabel));
      await settle(tester);
      expect(adapter.variants, ['customer', 'owner']);
      expect(find.text('Toros Servis Formu — Patron Çıktısı'), findsOneWidget);
      expect(find.textContaining('TOROS_PATRON_TOROS-2026-0007.pdf'), findsOneWidget);
      expect(find.textContaining('TOROS_MUSTERI'), findsNothing);
      expect(find.text('PDF Olarak Kaydet'), findsOneWidget);
    });

    testWidgets('yönetici olmayan patron seçeneğini görmez ve patron nüshası istenmez', (tester) async {
      final adapter = useAdapter(_PdfAdapter());
      await pumpPage(
        tester,
        'mechanic',
        const TorosServiceFormPage(workOrderId: 7, initialVariant: TorosPdfVariant.owner),
      );
      await settle(tester);
      expect(find.text(_ownerLabel), findsNothing);
      expect(adapter.variants, ['customer']);
      expect(find.textContaining('TOROS_MUSTERI_TOROS-2026-0007.pdf'), findsOneWidget);
    });

    testWidgets('patron nüshası alınamazsa müşteri nüshası ekranda kalır', (tester) async {
      useAdapter(_PdfAdapter(failOwner: true));
      await pumpPage(tester, 'admin', const TorosServiceFormPage(workOrderId: 7));
      await settle(tester);
      await tester.tap(find.text(_ownerLabel));
      await settle(tester);
      expect(find.text('Toros Servis Formu — Müşteri Çıktısı'), findsOneWidget);
      expect(find.textContaining('oluşturulamadı'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('İş emri ekranı düğmeleri', () {
    testWidgets('yönetici iki seçeneği görür ve seçtiği nüsha açılır', (tester) async {
      final opened = <TorosPdfVariant>[];
      await pumpPage(tester, 'patron', Scaffold(body: TorosServiceFormButtons(onSelected: opened.add)));
      await tester.tap(find.text(_customerLabel));
      await tester.tap(find.text(_ownerLabel));
      expect(opened, [TorosPdfVariant.customer, TorosPdfVariant.owner]);
    });

    testWidgets('usta ve parça satış yalnız müşteri çıktısını görür', (tester) async {
      for (final role in ['mechanic', 'parts_sales']) {
        await tester.pumpWidget(const SizedBox());
        await pumpPage(tester, role, Scaffold(body: TorosServiceFormButtons(onSelected: (_) {})));
        expect(find.text(_customerLabel), findsOneWidget, reason: role);
        expect(find.text(_ownerLabel), findsNothing, reason: role);
      }
    });
  });
}
