class ApiConstants {
  // Cloudflare tüneli üzerinden tüm dünyaya açılan Canlı (Production) sunucu adresimiz
  static const String defaultBaseUrl = 'https://api.torosoto.com';

  // Farklı sunucu: flutter build windows --dart-define=API_BASE_URL=https://api.ornek.com
  static const String _definedBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String baseUrl = _definedBaseUrl == '' ? defaultBaseUrl : _definedBaseUrl;

  // Android emülatöründe yerel backend: --dart-define=API_BASE_URL=http://10.0.2.2:8000
}

/// Müşteri servis formunda (fiyatsız nüsha) görünen serbest metin alanlarının ipucu.
const String kCustomerNoteWarning =
    'Bu nota fiyat veya tutar yazmayın; müşteri çıktısında görünebilir.';
