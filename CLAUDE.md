# On_Par_yedek_parca_01 — Flutter (Windows + Mobil) Hafızası

Kök kurallar için `../../CLAUDE.md`. Bu dosya Flutter ve Win32 runner'a özgüdür.

## Yapı

```
lib/main.dart                        Uygulama girişi, rootNavigatorKey, GlobalBarcodeListenerWidget sarmalayıcısı
lib/core/network/dio_client.dart     Tekil Dio (baseUrl: --dart-define=API_BASE_URL || https://api.torosoto.com), token yenileme
lib/core/services/
  hardware_barcode_service.dart      HID klavye "burst" algılama + COM seri okuyucu, ScopedBarcodeHandler yığını
  printer_service.dart               Termal (TSPL) + A4 yazıcı motoru, DualPrinterSettings (SharedPreferences)
  windows_raw_printer.dart           MethodChannel 'com.onpar/windows_hardware' Dart tarafı
lib/core/widgets/
  global_barcode_listener.dart       Okutulan barkodu bağlama göre yönlendiren merkez
  barcode_action_bottom_sheet.dart   OnPar / Toros bağlamsal aksiyon modalı (1/2/3 kısayol)
  print_label_modal_sheet.dart       PrintLabelBottomSheet (etiket basım ekranı)
lib/features/spare_parts/            OnPar: modeller, repository, provider, sayfalar (new_sale_page, sales_ledger_page ...)
lib/features/toros/                  Toros: iş emri, araç, müşteri
lib/features/agents/                 Ajan Kontrol Merkezi (4 sekme, yalnız yönetici; menü, çekmece ve komut paletinde gizlenir)
lib/features/spare_parts/views/not_found_detail_dialog.dart  Onay masasında "Neden?" penceresi (sunucunun scan_detail alanı; null = eski tarama)
windows/runner/hardware_channel.cpp  Win32: EnumPrintersW, winspool RAW, COM seri port
installer/onpar_erp_setup.iss        Inno Setup 6 kurulum betiği
test/                                widget + birim testleri
```

## Kurallar

- **State**: Riverpod 3 (`Notifier`, `AsyncNotifier`, `FutureProvider.family`). `StateProvider` kullanma.
- **API çağrısı** sadece `repositories/` katmanında, `dioClient` ile ve `/api/...` önekiyle. 404'te eski `/...` yoluna düşme deseni repository içinde kalır.
- Barkod sorgularında **3 sn zaman aşımı** ve `try/finally` zorunlu; "aranıyor" durumu asla açık kalmamalı. 404 = "Kayıtsız Ürün".
- Modal açarken `HardwareBarcodeService().isGlobalModalSuppressed = true` ve `finally` içinde geri al.
- Aynı barkodun ikinci okutması ikinci adettir: `GlobalBarcodeListenerWidget` yalnız 150 ms içindeki çift bildirimi yok sayar, bu süreyi büyütme.
- Okuyucu da klavyedir: rakam kısayollu modalda tuşu hemen çalıştırma, arkasından tuş gelip gelmediğini bekle (`BarcodeActionBottomSheet._scannerKeyGap`).
- Odaklı `TextField` varken barkod servisi tuşları yutmaz; alan kendi `onSubmitted` (Enter) ile işlem yapar.
- Para gösterimi: `NumberFormat.currency(locale: 'tr_TR', symbol: '₺')`. Model alanları `double` (backend `float` döner); toplamları kuruş bazında yuvarla.
- Satış yazan işlemden sonra yalnız `salesDataVersionProvider`'ı `invalidate` et; ekrandaki satış listeleri kendiliğinden tazelenir.
  Ana sayfa/aylık liste `salesHistoryProvider`'dan (son 100 kayıt), Satış Defteri `salesLedgerPageProvider`'dan (sunucu sayfası + özeti) okur.
- Yan menü: hedefe gitmeden önce `shellNavigationProvider` ile sekmelerdeki itilmiş sayfalar kapanır. Menüde satırı olan bir sayfayı sekme
  içinden açarken `MaterialPageRoute` yerine `shellPageRoute(ShellPage.x, ...)` kullan; vurgu sayfayı bu addan tanır.
- Satış defterinde toplamı ekrandaki satırlardan hesaplama; `summary` kullan. Dışa aktarma `fetchAllLedgerSales` ile bütün sayfaları toplar.
- Renkli/kenarlıklı kutu içindeki `ListTile`/`SwitchListTile`, `Material(type: MaterialType.transparency)` ile sarılır (mürekkep uyarısı).
- Plaka girişi: büyük harfe zorla, gösterimde boşluklu (`34 ABC 123`), API'ye boşluksuz gönder.
- Sunucu hatası kullanıcıya `DioErrorHandler.getErrorMessage(e)` ile gösterilir; ham `$e` yazma.
- Müşteri servis formuna yansıyan serbest metin alanına `helperText: kCustomerNoteWarning` ekle.
- Sürüm: `kCurrentAppVersion` (app_update_service.dart), `pubspec.yaml` ve `.iss` birlikte artırılır; açılışta `/api/system/version` ile karşılaştırılır.
- `print`/`debugPrint` dışında log kütüphanesi yok; `avoid_print` açık, `debugPrint` kullan.

## Win32 C++ donanım kanalı kuralları

- Kanal adı sabit: `com.onpar/windows_hardware`. Yeni metod ekliyorsan hem `hardware_channel.cpp` hem `windows_raw_printer.dart` güncellenir.
- `OpenPrinterW` **asla boş adla** çağrılmaz; ad boşsa termal anahtar kelime → `GetDefaultPrinterW` ile çözülür.
- Her Win32 hatasında `GetLastError()` + `FormatMessageW` metni Dart'a döner (`win32Error`, `stage`, `errorMessage`).
- Bloklayan ağ/seri işlemler platform (UI) iş parçacığında yapılmaz; arka plan thread + `PostMessageW` deseni (`kWmOnParSerialBarcode`) kullan.
- Yeni `.cpp` dosyası → `windows/runner/CMakeLists.txt` `add_executable` listesine, yeni `.lib` → `target_link_libraries`.

## Doğrulama

```powershell
flutter analyze --no-pub
flutter test
flutter build windows --release
& "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\onpar_erp_setup.iss   # Inno Setup kuruluysa
```
