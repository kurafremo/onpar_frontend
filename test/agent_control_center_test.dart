import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:on_par/core/widgets/erp_command_palette.dart';
import 'package:on_par/core/widgets/erp_desktop_shell.dart';
import 'package:on_par/features/agents/repositories/agent_control_repository.dart';
import 'package:on_par/features/agents/views/agent_control_center_page.dart';
import 'package:on_par/features/agents/views/agent_diagnostics_tab.dart';
import 'package:on_par/features/spare_parts/models/pending_approval_model.dart';
import 'package:on_par/features/spare_parts/providers/auth_provider.dart';
import 'package:on_par/features/spare_parts/providers/price_approvals_provider.dart';
import 'package:on_par/features/spare_parts/providers/spare_part_provider.dart';
import 'package:on_par/features/spare_parts/repositories/sale_price_queue_repository.dart';
import 'package:on_par/features/spare_parts/views/app_drawer.dart';
import 'package:on_par/features/spare_parts/views/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuth extends AuthNotifier {
  _FakeAuth(this.role);
  final String role;

  @override
  AppUser? build() => AppUser(username: 'test', role: role);
}

class _FakeApprovals extends PendingApprovalsNotifier {
  @override
  Future<List<PendingPriceApproval>> build() async => [];
}

class _FakeRepo extends AgentControlRepository {
  _FakeRepo({this.empty = false, this.fail = false});

  final bool empty;
  final bool fail;
  final calls = <String>[];

  @override
  Future<Json> metrics(int days) async {
    calls.add('metrics $days');
    if (fail) throw Exception('SocketException');
    if (empty) return {'agents': {}};
    return {
      'agents': {
        'PRICING': {'total_feedback': 8, 'valid_suggestion_rate': 87.5, 'approval_rate': null, 'rejection_rate': 25.0},
      },
    };
  }

  @override
  Future<Json> diagnostics(int days) async {
    calls.add('diagnostics $days');
    if (empty) return {};
    return {
      'schedule': {'enabled': true, 'runs_per_day': 1, 'time': '12:00', 'next_run_time': '2026-12-30T12:00:00+03:00'},
      'reason_codes': {'NO_LISTINGS': 3, 'LLM_UNAVAILABLE': 1},
      'error_types': {'OUTLIER': 2},
      'judge_modes': {'HEURISTIC': 4},
      'llm_unavailable_count': 4,
      'anchor_rejected': [
        {'part_name': 'Rot Mili', 'price': 9999, 'source_name': 'a.com', 'title': 'pahalı ilan'},
      ],
      'rejected_samples': [
        {'part_name': 'Rot Mili', 'price': 100, 'label': 'MISMATCH', 'title': 'Alt Rotil', 'reason': 'Farklı parça tipi'},
      ],
      'oem_warnings': {
        'labels': {'BARCODE_IN_OEM': 'OEM alanında barkod var', 'EMPTY_OEM': 'OEM boş'},
        'counts': {'BARCODE_IN_OEM': 1, 'EMPTY_OEM': 1},
        'total_items': 2,
        'items': [
          {'part_id': 5, 'name': 'Balata', 'oem_code': '8691234567890', 'issues': ['BARCODE_IN_OEM']},
          {'part_id': 6, 'name': 'Takoz', 'oem_code': null, 'issues': ['EMPTY_OEM']},
        ],
      },
    };
  }

  @override
  Future<Json> diagnosticsExport(int days) async {
    calls.add('export $days');
    if (fail) throw Exception('SocketException');
    return {
      'days': days,
      'reason_codes': {'NO_LISTINGS': 1},
      'not_found': {
        'total': 1,
        'items': [
          {
            'part_name': 'ROTİL ÖN ALT',
            'detail': {
              'ladder': [
                {'step': 3, 'query': '364067 rotil', 'candidates': 0},
              ],
            },
          },
        ],
      },
      'domain_reliability': {'total': 1, 'items': [{'domain': 'bloklu.com', 'reliability_score': 20}]},
      'oem_warnings': {'total_items': 2, 'counts': {'EMPTY_OEM': 2}},
    };
  }

  @override
  Future<AgentPage> domains() async => empty
      ? const AgentPage(0, [])
      : const AgentPage(2, [
          {'domain': 'iyi.com', 'reliability_score': 80, 'total_attempts': 4},
          {
            'domain': 'bloklu.com',
            'reliability_score': 20,
            'bot_block_count': 5,
            'in_cooldown': true,
            'cooldown_until': '2026-12-30T09:00:00+00:00',
          },
        ]);

  @override
  Future<String> resetCooldown(String domain) async {
    calls.add('cooldown $domain');
    return 'Bekleme kaldırıldı.';
  }

  @override
  Future<String> resetScore(String domain) async {
    calls.add('score $domain');
    return 'Puan sıfırlandı.';
  }

  @override
  Future<AgentPage> feedbackLogs(
      {int offset = 0, int limit = 50, String? agent, String? decision, String? errorType, int? days}) async {
    calls.add('logs $offset $agent $decision $errorType $days');
    if (empty) return const AgentPage(0, []);
    return AgentPage(2, [
      {
        'id': offset + 1,
        'agent_name': 'BARCODE_OEM',
        'input_ref': 'KOD-$offset',
        'decision': 'CORRECTED',
        'raw_ai_output': {'brand': 'Mann', 'oem_codes': ['A1', 'B2']},
        'user_final_output': {'brand': 'Bosch', 'corrected_fields': ['brand']},
      },
    ]);
  }

  @override
  Future<AgentPage> barcodes({int offset = 0, int limit = 50, String query = ''}) async {
    calls.add('barcodes "$query"');
    return empty
        ? const AgentPage(0, [])
        : const AgentPage(1, [
            {'id': 7, 'barcode': '869', 'part_name': 'Hava Filtresi', 'oem_codes': ['X1']},
          ]);
  }

  @override
  Future<String> deleteBarcode(int id) async {
    calls.add('delete barcode $id');
    return 'silindi';
  }

  @override
  Future<AgentPage> supplierAliases({int offset = 0, int limit = 50, String query = ''}) async => empty
      ? const AgentPage(0, [])
      : const AgentPage(1, [
          {'id': 9, 'supplier_code': 'X1', 'part_name': 'Rot Mili', 'supplier_name': 'Dinamik'},
        ]);

  @override
  Future<Json> previewZeroPrice() async {
    calls.add('preview');
    return {
      'count': 1,
      'items': [
        {'part_name': 'Sıfırlı Parça', 'oem_code': 'S1'},
      ],
    };
  }

  @override
  Future<int> cleanZeroPrice() async {
    calls.add('clean');
    return 1;
  }
}

final _saved = <String, String>{};

Future<void> _pump(WidgetTester tester, Widget page,
    {String role = 'admin', _FakeRepo? repo, Size size = const Size(1400, 1000)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: [
      authStateProvider.overrideWith(() => _FakeAuth(role)),
      agentControlRepositoryProvider.overrideWithValue(repo ?? _FakeRepo()),
      pendingApprovalsProvider.overrideWith(_FakeApprovals.new),
      diagnosticsReportSaverProvider.overrideWithValue((_, name, json) async => _saved[name] = json),
      criticalSparePartsProvider.overrideWith((ref) async => []),
      salePriceQueueCountProvider.overrideWith((ref) async => 0),
    ],
    child: MaterialApp(home: page),
  ));
  await tester.pumpAndSettle();
}

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(Tab, label));
  await tester.pumpAndSettle();
}

Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpAndSettle();
}

/// Testin geniş yazı tipi gerçek ekranda olmayan taşma hataları üretir; bunlar ayrı toplanır.
Future<List<String>> _collectErrors(Future<void> Function() body) async {
  final errors = <String>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (d) => errors.add(d.exceptionAsString());
  try {
    await body();
  } finally {
    FlutterError.onError = previous;
  }
  return errors;
}

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  for (final (role, expected) in [('admin', 1), ('mechanic', 0), ('parts_sales', 0)]) {
    testWidgets('menü, çekmece ve komut paleti: $role', (tester) async {
      final label = find.text('Ajan Kontrol Merkezi');
      const size = Size(1400, 2400); // menünün tamamı kaydırmadan çizilsin
      for (final (page, anchor) in const [
        (ErpDesktopShell(child: SizedBox()), 'Sistem Ayarları'),
        (Scaffold(body: AppDrawer()), 'Sistem Ayarları'),
      ]) {
        final errors = await _collectErrors(() => _pump(tester, page, role: role, size: size));
        expect(errors.where((e) => !e.contains('overflowed')), isEmpty);
        expect(find.text(anchor), findsOneWidget); // menü gerçekten çizildi
        expect(label, findsNWidgets(expected));
        await tester.pumpWidget(const SizedBox());
      }
      await _pump(tester, const Scaffold(body: ErpCommandPaletteDialog()), role: role, size: size);
      await tester.enterText(find.byType(TextField), 'koyu tema');
      await tester.pumpAndSettle();
      expect(find.text('Açık / Koyu Tema Değiştir'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'kontrol merkezi');
      await tester.pumpAndSettle();
      expect(label, findsNWidgets(expected));
    });
  }

  testWidgets('yönetici olmayan sayfayı doğrudan açsa da veri istenmez', (tester) async {
    final repo = _FakeRepo();
    await _pump(tester, const AgentControlCenterPage(), role: 'mechanic', repo: repo);
    expect(find.text('Yetkisiz İşlem'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets('genel bakış: zamanlama, null oran, boş ajan ve dönem seçimi', (tester) async {
    final repo = _FakeRepo();
    await _pump(tester, const AgentControlCenterPage(), repo: repo);
    expect(find.text('Günde 1 kez, saat 12:00 (TSİ)'), findsOneWidget);
    expect(find.text('%87,5'), findsOneWidget);
    expect(find.text('-'), findsWidgets); // onay oranı null
    expect(find.text('Henüz yeterli veri yok'), findsNWidgets(3));
    await tester.tap(find.text('90 Gün'));
    await tester.pumpAndSettle();
    expect(repo.calls, containsAll(['metrics 90', 'diagnostics 90']));
  });

  testWidgets('boş veri: dört sekme de hatasız çizilir', (tester) async {
    await _pump(tester, const AgentControlCenterPage(), repo: _FakeRepo(empty: true));
    expect(find.text('Henüz yeterli veri yok'), findsNWidgets(4));
    for (final tab in ['Site Güvenliği', 'Öğrenme Hafızası', 'Sorun Teşhis & Bakım']) {
      await _tab(tester, tab);
      expect(find.text('Henüz yeterli veri yok'), findsWidgets, reason: tab);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('sunucu hatası ham metin yerine tekrar dene ekranı gösterir', (tester) async {
    await _pump(tester, const AgentControlCenterPage(), repo: _FakeRepo(fail: true));
    expect(find.text('Tekrar Dene'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
  });

  testWidgets('site güvenliği: işlem yalnız onaydan sonra gider', (tester) async {
    final repo = _FakeRepo();
    await _pump(tester, const AgentControlCenterPage(), repo: repo);
    await _tab(tester, 'Site Güvenliği');
    expect(find.text('BOT ENGELİ: 5'), findsOneWidget);
    expect(find.textContaining('SOĞUMADA'), findsOneWidget);
    final cooldown = find.widgetWithText(OutlinedButton, 'Soğumayı Kaldır');
    expect(cooldown, findsOneWidget); // yalnız soğumadaki sitede
    await tester.tap(cooldown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(repo.calls, isNot(contains('cooldown bloklu.com')));
    await tester.tap(cooldown);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Soğumayı Kaldır'));
    await _drain(tester);
    expect(repo.calls, contains('cooldown bloklu.com'));
    await tester.tap(find.widgetWithText(OutlinedButton, 'Skoru Sıfırla').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Skoru Sıfırla'));
    await _drain(tester);
    expect(repo.calls, contains('score iyi.com'));
  });

  testWidgets('öğrenme hafızası: karşılaştırma, sayfalama, filtre, arama ve onaylı silme', (tester) async {
    final repo = _FakeRepo();
    await _pump(tester, const AgentControlCenterPage(), repo: repo);
    await _tab(tester, 'Öğrenme Hafızası');
    await tester.tap(find.text('Daha Fazla Göster (1 / 2)'));
    await tester.pumpAndSettle();
    expect(find.text('KOD-1'), findsOneWidget);
    await tester.tap(find.text('KOD-0'));
    await tester.pumpAndSettle();
    expect(find.text('Ajanın önerisi'), findsOneWidget);
    expect(find.text('Mann'), findsOneWidget);
    expect(find.text('Bosch'), findsOneWidget);
    expect(find.text('A1, B2'), findsOneWidget);
    await tester.tap(find.text('Kapat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fatura Okuma').last);
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'logs 0 INVOICE_PARSER null null 30');

    await tester.tap(find.text('Barkod/OEM Önbelleği'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'X1');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'barcodes "X1"');
    await tester.tap(find.byTooltip('Hafızadan sil'));
    await tester.pumpAndSettle();
    expect(repo.calls, isNot(contains('delete barcode 7')));
    await tester.tap(find.widgetWithText(FilledButton, 'Sil'));
    await _drain(tester);
    expect(repo.calls, contains('delete barcode 7'));

    await tester.tap(find.text('Tedarikçi Eşleşmeleri'));
    await tester.pumpAndSettle();
    expect(find.textContaining('X1  →  Rot Mili'), findsOneWidget);
  });

  testWidgets('teşhis: dağılımlar, OEM uyarı süzgeci, 0 TL önizleme ve onaylı temizlik', (tester) async {
    final repo = _FakeRepo();
    await _pump(tester, const AgentControlCenterPage(), repo: repo, size: const Size(1400, 3000));
    await _tab(tester, 'Sorun Teşhis & Bakım');
    for (final text in ['İlan bulunamadı', 'Yüksek sapma', 'Yapay zekâ servisi yoğundu', '#5 Balata', '#6 Takoz']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.textContaining('Alt Rotil'), findsOneWidget);
    await tester.tap(find.text('OEM boş (1)'));
    await tester.pumpAndSettle();
    expect(find.text('#5 Balata'), findsNothing);

    expect(repo.calls, isNot(contains('preview')));
    await tester.tap(find.text('Önizle'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sıfırlı Parça'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Temizle'));
    await tester.pumpAndSettle();
    expect(repo.calls, isNot(contains('clean')));
    await tester.tap(find.widgetWithText(FilledButton, 'Temizle').last);
    await _drain(tester);
    expect(repo.calls, contains('clean'));
  });

  testWidgets('teşhis raporu: seçili dönem JSON olarak kopyalanır ve indirilir', (tester) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    _saved.clear();
    final repo = _FakeRepo();
    await _pump(tester, const AgentControlCenterPage(), repo: repo);
    await _tab(tester, 'Sorun Teşhis & Bakım');
    await tester.tap(find.text('30 Gün'));
    await tester.pumpAndSettle();
    final button = find.text('Teşhis & Bulunamadı Raporu Kopyala / İndir (JSON)');

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 bulunamayan ürün, 1 site, 2 OEM uyarısı'), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect((clipboard, _saved.length), (null, 0));

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kopyala'));
    await _drain(tester);
    final copied = jsonDecode(clipboard!) as Map;
    expect(copied['days'], 30);
    expect(copied['reason_codes'], {'NO_LISTINGS': 1});
    expect(copied['not_found']['items'][0]['part_name'], 'ROTİL ÖN ALT');
    expect(copied['not_found']['items'][0]['detail']['ladder'][0]['query'], '364067 rotil');
    expect(copied['domain_reliability']['items'][0]['domain'], 'bloklu.com');
    expect(copied['oem_warnings']['counts'], {'EMPTY_OEM': 2});

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('İndir'));
    await _drain(tester);
    expect(_saved.keys.single, matches(r'^fiyat_ajani_teshis_30gun_\d{8}_\d{4}\.json$'));
    expect(_saved.values.single, clipboard);
    expect(repo.calls.where((c) => c == 'export 30'), hasLength(3));
  });

  testWidgets('dar ekranda hiçbir sekme taşmaz', (tester) async {
    await _pump(tester, const AgentControlCenterPage(), size: const Size(380, 800));
    for (final tab in ['Site Güvenliği', 'Öğrenme Hafızası', 'Sorun Teşhis & Bakım']) {
      await tester.ensureVisible(find.widgetWithText(Tab, tab));
      await _tab(tester, tab);
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('ayarlar: Seri Test Modu satırı ListTile mürekkep uyarısı üretmez', (tester) async {
    var found = 0;
    final errors = await _collectErrors(() async {
      await tester.binding.setSurfaceSize(const Size(3000, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(ProviderScope(
        retry: (_, _) => null,
        overrides: [authStateProvider.overrideWith(() => _FakeAuth('admin'))],
        child: const MaterialApp(home: SettingsPage()),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      found = find.textContaining('Seri Test Modu', skipOffstage: false).evaluate().length;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
    expect(found, 1);
    expect(errors.where((e) => e.contains('ListTile background')), isEmpty);
  });
}
