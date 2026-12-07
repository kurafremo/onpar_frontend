import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Okutma ve etiket basımı için sesli + dokunsal geri bildirim.
///
/// Windows'ta `SystemSound` sistem uyarı seslerini çalar (ek paket/ses dosyası gerekmez);
/// mobilde ayrıca titreşim verir. Hata sessizce yutulur, akışı asla bozmaz.
class HardwareFeedback {
  HardwareFeedback._();

  /// Barkod okundu / işlem başarılı: kısa "tık".
  static void success() => _play(SystemSoundType.click, HapticFeedback.mediumImpact);

  /// Hata, zaman aşımı, yazıcıya ulaşılamadı: sistem uyarı sesi.
  static void error() => _play(SystemSoundType.alert, HapticFeedback.heavyImpact);

  static void _play(SystemSoundType sound, Future<void> Function() haptic) {
    try {
      SystemSound.play(sound);
      haptic();
    } catch (e) {
      debugPrint('[HardwareFeedback] ses/titreşim çalınamadı: $e');
    }
  }
}
