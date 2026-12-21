// Faz 6: açılışta sürüm uyumu, müşteri notu uyarısı, OnPar PDF akışı ve Türkçe hata mesajları.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:on_par/core/constants/constants.dart';
import 'package:on_par/core/network/dio_client.dart';
import 'package:on_par/core/network/dio_error_handler.dart';
import 'package:on_par/core/services/app_update_service.dart';
import 'package:on_par/core/services/erp_pdf_helper.dart';
import 'package:on_par/core/services/printer_service.dart';
import 'package:on_par/core/widgets/app_update_banner.dart';
import 'package:on_par/features/toros/models/work_order_model.dart';
import 'package:on_par/features/toros/providers/toros_provider.dart';
import 'package:on_par/features/toros/views/new_work_order_page.dart';
import 'package:on_par/features/toros/views/work_order_edit_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.reply);
  final ResponseBody Function(String path) reply;
  final List<String> paths = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? _, Future<void>? _) async {
    paths.add(options.path);
    return reply(options.path);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json'],
      },
    );

DioException _http(int status, Object? body) {
  final options = RequestOptions(path: '/api/x');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: options, statusCode: status, data: body),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  _Adapter useAdapter(ResponseBody Function(String path) reply) {
    final original = dioClient.httpClientAdapter;
    final adapter = _Adapter(reply);
    dioClient.httpClientAdapter = adapter;
    addTearDown(() => dioClient.httpClientAdapter = original);
    return adapter;
  }

  Future<AppUpdateInfo?> check() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container.read(appUpdateInfoProvider.future);
  }

  AppUpdateInfo info(Map<String, dynamic> data, {String current = '4.7.0'}) =>
      AppUpdateInfo.fromServer(data, currentVersion: current);

  group('Sürüm uyumluluğu', () {
    test('asgari sürümün altı ve yeni API sözleşmesi zorunlu güncellemedir', () {
      final ok = info({'min_client_version': '4.7.0', 'latest_client_version': '4.7.0', 'api_version': 1});
      expect((ok.isMandatory, ok.needsUpdate), (false, false));

      final old = info({'min_client_version': '4.8.0', 'latest_client_version': '4.7.0', 'api_version': 1});
      expect(old.isMandatory, isTrue);
      expect(old.targetVersion, '4.8.0');
      expect(old.bannerMessage, contains('Güncelleme gerekli'));

      final api = info({'min_client_version': '4.0.0', 'api_version': kSupportedApiVersion + 1});
      expect(api.isMandatory, isTrue);

      final optional = info({'min_client_version': '4.0.0', 'latest_client_version': '4.9.0'});
      expect((optional.isMandatory, optional.hasUpdate), (false, true));
    });

    test('yeni uç okunur; ucu bilmeyen eski sunucuda /api/app/version kullanılır', () async {
      final fresh = useAdapter((_) => _json({'min_client_version': '99.0.0', 'api_version': 1}));
      expect((await check())!.isMandatory, isTrue);
      expect(fresh.paths, ['/api/system/version']);

      final old = useAdapter((path) => path.endsWith('/app/version')
          ? _json({'latest_version': '99.1.0', 'min_supported_version': '4.0.0'})
          : _json({'detail': 'Not Found'}, 404));
      final result = (await check())!;
      expect((result.latestVersion, result.isMandatory), ('99.1.0', false));
      expect(old.paths.last, '/api/app/version');
    });

    test('sunucuya ulaşılamazsa, 500 dönerse veya yanıt bozuksa çökmez', () async {
      useAdapter((_) => throw const SocketException('Failed host lookup'));
      expect(await check(), isNull);
      useAdapter((_) => _json({'detail': 'x'}, 500));
      expect(await check(), isNull);
      useAdapter((_) => _json(['beklenmeyen']));
      expect(await check(), isNull);
    });

    Future<void> pumpBanner(WidgetTester tester, AppUpdateInfo? value) async {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [appUpdateInfoProvider.overrideWith((ref) async => value)],
        child: const MaterialApp(home: AppUpdateBanner(child: Scaffold(body: Text('uygulama')))),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('zorunlu uyarı kapatılamaz, isteğe bağlı kapatılabilir, uygulama hep açıktır', (tester) async {
      await pumpBanner(tester, info({'min_client_version': '5.0.0', 'latest_client_version': '5.0.0'}));
      expect(find.textContaining('Güncelleme gerekli'), findsOneWidget);
      expect(find.textContaining('v5.0.0'), findsOneWidget);
      expect(find.byTooltip('Daha Sonra'), findsNothing);
      expect(find.text('uygulama'), findsOneWidget);

      await pumpBanner(tester, info({'latest_client_version': '5.0.0'}));
      await tester.tap(find.byTooltip('Daha Sonra'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Yeni Sürüm Mevcut'), findsNothing);

      await pumpBanner(tester, null);
      expect(find.text('uygulama'), findsOneWidget);
    });
  });

  group('Müşteri çıktısı not uyarısı', () {
    setUpAll(() => initializeDateFormatting('tr_TR', null));

    test('metin', () {
      expect(kCustomerNoteWarning, 'Bu nota fiyat veya tutar yazmayın; müşteri çıktısında görünebilir.');
    });

    testWidgets('yeni iş emrinde kabul notu ve şikayet alanında görünür', (tester) async {
      tester.view.physicalSize = const Size(1400, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [torosMechanicsProvider.overrideWith((ref) async => [])],
        child: const MaterialApp(home: NewWorkOrderPage()),
      ));
      await tester.tap(find.text('Detaylı Araç & Kabul Bilgileri'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(kCustomerNoteWarning), findsNWidgets(2));
    });

    testWidgets('iş emri düzenlemede şikayet, teşhis ve kabul notunda görünür', (tester) async {
      tester.view.physicalSize = const Size(1400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final order = WorkOrder(
        id: 1, orderNumber: 'TOROS-2026-0001', vehicleId: 1, status: 'CREATED',
        totalPartsAmount: 0, totalLaborAmount: 0, discountAmount: 0, totalCost: 0, grandTotal: 0,
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [torosMechanicsProvider.overrideWith((ref) async => [])],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => WorkOrderEditActions.edit(context, ref, order, isAdmin: true),
              child: const Text('aç'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('aç'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(kCustomerNoteWarning), findsNWidgets(3));
    });
  });

  testWidgets('OnPar fişi ve ekstresi bayt yanıtından önizlenir', (tester) async {
    final adapter = useAdapter((_) => ResponseBody.fromBytes([0x25, 0x50, 0x44, 0x46], 200));
    late BuildContext page;
    await tester.pumpWidget(ProviderScope(
      overrides: [availableSystemPrintersProvider.overrideWith((ref) async => [])],
      child: MaterialApp(home: Builder(builder: (context) {
        page = context;
        return const SizedBox();
      })),
    ));
    ErpPdfHelper.previewOnParSaleReceiptPdf(12, basketSaleIds: [12, 13], context: page);
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(adapter.paths, ['/api/sales/12/receipt-pdf']);
    expect(find.text('On-Par Satış Fişi'), findsOneWidget);
    expect(find.textContaining('ONPAR_SATIS_FISI_12.pdf'), findsOneWidget);
  });

  test('ağ ve HTTP hataları teknik ayrıntı olmadan Türkçe gösterilir', () {
    final net = RequestOptions(path: '/api/x');
    Object? typeError;
    try {
      (<String, dynamic>{'a': 1}['a'] as dynamic) as String;
    } catch (e) {
      typeError = e;
    }
    final cases = <Object, String>{
      DioException(requestOptions: net, type: DioExceptionType.connectionError): 'VPN',
      DioException(requestOptions: net, type: DioExceptionType.connectionTimeout): 'zaman aşımı',
      DioException(requestOptions: net, type: DioExceptionType.receiveTimeout): 'süresi doldu',
      _http(401, null): 'tekrar giriş yapın',
      _http(403, null): 'yetkiniz bulunmuyor',
      _http(403, {'detail': {'message': 'Patron onayı gerekir'}}): 'Patron onayı gerekir',
      _http(500, '<html>Traceback</html>'): 'Sunucu iç hatası',
      const SocketException('Connection refused'): 'VPN',
      typeError!: 'işlenemedi',
      Exception('Parça bulunamadı'): 'Parça bulunamadı',
    };
    cases.forEach((error, expected) {
      final message = DioErrorHandler.getErrorMessage(error);
      expect(message, contains(expected));
      expect(message, isNot(matches(RegExp(r'Exception|Traceback|subtype|#0|\{'))));
    });
  });
}
