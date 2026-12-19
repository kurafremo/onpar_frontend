/// Barkod / OEM çözümleyicinin yanıtı (`POST /api/ai/smart-barcode`, Faz 4 alanları).
library;

String? _str(dynamic v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

List<String> _strings(dynamic v) => [
  if (v is List)
    for (final e in v) ?_str(e),
];

class BarcodeCandidate {
  final int rank;
  final int confidenceScore;
  final String partName;
  final String? brand;
  final String? manufacturerCode;
  final List<String> oemCodes;
  final String? category;
  final List<String> compatibleVehicles;
  final String? sourceLabel;
  final String? sourceUrl;
  final String? matchReason;

  const BarcodeCandidate({
    required this.rank,
    required this.confidenceScore,
    required this.partName,
    this.brand,
    this.manufacturerCode,
    this.oemCodes = const [],
    this.category,
    this.compatibleVehicles = const [],
    this.sourceLabel,
    this.sourceUrl,
    this.matchReason,
  });

  factory BarcodeCandidate.fromJson(Map<String, dynamic> json) =>
      BarcodeCandidate(
        rank: (json['rank'] as num?)?.toInt() ?? 1,
        confidenceScore: ((json['confidence_score'] as num?)?.round() ?? 0)
            .clamp(0, 100),
        partName: _str(json['part_name']) ?? '',
        brand: _str(json['brand']),
        manufacturerCode: _str(json['manufacturer_code']),
        oemCodes: _strings(json['oem_codes']),
        category: _str(json['category']),
        compatibleVehicles: _strings(json['compatible_vehicles']),
        sourceLabel: _str(json['source_label']),
        sourceUrl: _str(json['source_url']),
        matchReason: _str(json['match_reason']),
      );

  Map<String, dynamic> toJson() => {
    'rank': rank,
    'confidence_score': confidenceScore,
    'part_name': partName,
    'brand': brand,
    'manufacturer_code': manufacturerCode,
    'oem_codes': oemCodes,
    'category': category,
    'compatible_vehicles': compatibleVehicles,
    'source_label': sourceLabel,
    'source_url': sourceUrl,
  };
}

/// Aynı barkodla stokta duran ürünün özeti.
class ExistingPart {
  final String id;
  final String name;
  final String? brand;
  final String? barcode;
  final String? oemCode;
  final int stockQuantity;
  final String? location;

  const ExistingPart({
    required this.id,
    required this.name,
    this.brand,
    this.barcode,
    this.oemCode,
    this.stockQuantity = 0,
    this.location,
  });

  factory ExistingPart.fromJson(Map<String, dynamic> json) => ExistingPart(
    id: json['id'].toString(),
    name: _str(json['name']) ?? 'İsimsiz Parça',
    brand: _str(json['brand']),
    barcode: _str(json['barcode']),
    oemCode: _str(json['oem_code']),
    stockQuantity: (json['stock_quantity'] as num?)?.toInt() ?? 0,
    location: _str(json['location']),
  );
}

class BarcodeResolution {
  final List<BarcodeCandidate> candidates;
  final ExistingPart? existingPart;

  /// Kontrol basamağı / dükkan içi barkod bilgisi; kaydı engellemez.
  final String? barcodeMessage;
  final String? warning;
  final bool webSearched;

  const BarcodeResolution({
    this.candidates = const [],
    this.existingPart,
    this.barcodeMessage,
    this.warning,
    this.webSearched = false,
  });

  factory BarcodeResolution.fromJson(Map<String, dynamic> json) {
    final existing = json['existing_part'];
    final check = json['barcode_check'];
    final candidates = [
      if (json['candidates'] is List)
        for (final c in json['candidates'] as List)
          if (c is Map) BarcodeCandidate.fromJson(Map<String, dynamic>.from(c)),
    ]..sort((a, b) => a.rank.compareTo(b.rank));
    return BarcodeResolution(
      candidates: candidates
          .where((c) => c.partName.isNotEmpty)
          .take(5)
          .toList(),
      existingPart: existing is Map
          ? ExistingPart.fromJson(Map<String, dynamic>.from(existing))
          : null,
      barcodeMessage: check is Map ? _str(check['message']) : null,
      warning: _str(json['warning']),
      webSearched: json['web_searched'] == true,
    );
  }
}
