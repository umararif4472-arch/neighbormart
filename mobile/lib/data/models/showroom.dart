/// Stores & Showrooms (additive feature): a verified business that
/// posts listings under its own name. Mirrors the planned web
/// `showrooms/{showroomId}` document — one showroom per owner, so
/// the document id IS the owner's uid. Individual posting is
/// untouched: a listing without `showroomId` is a normal listing.
enum ShowroomBusinessType {
  car,
  furniture,
  electronics,
  tools,
  property,
  arena,
  other,
}

enum ShowroomStatus { pending, verified, suspended }

extension ShowroomBusinessTypeLabel on ShowroomBusinessType {
  String get label => switch (this) {
    ShowroomBusinessType.car => 'Cars',
    ShowroomBusinessType.furniture => 'Furniture',
    ShowroomBusinessType.electronics => 'Electronics',
    ShowroomBusinessType.tools => 'Tools',
    ShowroomBusinessType.property => 'Property',
    ShowroomBusinessType.arena => 'Arenas & Venues',
    ShowroomBusinessType.other => 'Other',
  };
}

/// What a showroom offers its customers. `purchase` is the new deal
/// kind: the showroom buys the customer's own item/vehicle.
class ShowroomOffers {
  final bool sell;
  final bool rent;
  final bool purchase;
  final bool borrow;
  const ShowroomOffers({
    this.sell = true,
    this.rent = false,
    this.purchase = false,
    this.borrow = false,
  });

  Map<String, dynamic> toMap() => {
    'sell': sell,
    'rent': rent,
    'purchase': purchase,
    'borrow': borrow,
  };

  static ShowroomOffers fromMap(Map<String, dynamic>? map) {
    if (map == null) return const ShowroomOffers();
    return ShowroomOffers(
      sell: map['sell'] as bool? ?? true,
      rent: map['rent'] as bool? ?? false,
      purchase: map['purchase'] as bool? ?? false,
      borrow: map['borrow'] as bool? ?? false,
    );
  }
}

class Showroom {
  final String id;
  final String ownerId;
  final String name;
  final String slug;
  final String brand;
  final ShowroomBusinessType businessType;
  final String city;
  final String area;
  final String? logoUrl;
  final String? coverUrl;
  final String phone;
  final String whatsapp;
  final String hours;
  final String about;
  final ShowroomOffers offers;
  final ShowroomStatus status;
  final double ratingAvg;
  final int ratingCount;
  final int productCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Demo-only sample businesses shown when no verified showroom
  /// exists yet. Never written to Firestore; the UI labels them
  /// "Sample" everywhere they appear.
  final bool isSample;

  const Showroom({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.slug,
    this.brand = '',
    this.businessType = ShowroomBusinessType.other,
    this.city = '',
    this.area = '',
    this.logoUrl,
    this.coverUrl,
    this.phone = '',
    this.whatsapp = '',
    this.hours = '',
    this.about = '',
    this.offers = const ShowroomOffers(),
    this.status = ShowroomStatus.pending,
    this.ratingAvg = 0,
    this.ratingCount = 0,
    this.productCount = 0,
    required this.createdAt,
    required this.updatedAt,
    this.isSample = false,
  });

  bool get isVerified => status == ShowroomStatus.verified;

  /// Two-letter avatar initials ("Rana Motors" -> "RM").
  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'))
      ..removeWhere((p) => p.isEmpty);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  static String slugify(String name) => name
      .toLowerCase()
      .trim()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');

  /// Tolerant parse of a `showrooms/{id}` document: unknown enum
  /// values fall back instead of crashing the directory.
  static Showroom fromMap(String id, Map<String, dynamic> map) {
    T byName<T extends Enum>(List<T> values, Object? raw, T fallback) {
      for (final v in values) {
        if (v.name == raw) return v;
      }
      return fallback;
    }

    DateTime date(String key) =>
        DateTime.tryParse(map[key] as String? ?? '') ?? DateTime.now();
    return Showroom(
      id: id,
      ownerId: map['ownerId'] as String? ?? id,
      name: map['name'] as String? ?? '',
      slug: map['slug'] as String? ?? slugify(map['name'] as String? ?? ''),
      brand: map['brand'] as String? ?? '',
      businessType: byName(
        ShowroomBusinessType.values,
        map['businessType'],
        ShowroomBusinessType.other,
      ),
      city: map['city'] as String? ?? '',
      area: map['area'] as String? ?? '',
      logoUrl: map['logoUrl'] as String?,
      coverUrl: map['coverUrl'] as String?,
      phone: map['phone'] as String? ?? '',
      whatsapp: map['whatsapp'] as String? ?? '',
      hours: map['hours'] as String? ?? '',
      about: map['about'] as String? ?? '',
      offers: ShowroomOffers.fromMap(map['offers'] as Map<String, dynamic>?),
      status: byName(
        ShowroomStatus.values,
        map['status'],
        ShowroomStatus.pending,
      ),
      ratingAvg: (map['ratingAvg'] as num?)?.toDouble() ?? 0,
      ratingCount: (map['ratingCount'] as num?)?.toInt() ?? 0,
      productCount: (map['productCount'] as num?)?.toInt() ?? 0,
      createdAt: date('createdAt'),
      updatedAt: date('updatedAt'),
    );
  }

  /// The document body written on registration. Status is always
  /// forced to `pending` here — only an admin can verify (rules
  /// enforce the same server-side).
  Map<String, dynamic> toRegistrationMap() => {
    'ownerId': ownerId,
    'name': name,
    'slug': slug,
    'brand': brand,
    'businessType': businessType.name,
    'city': city,
    'area': area,
    if (logoUrl != null) 'logoUrl': logoUrl,
    if (coverUrl != null) 'coverUrl': coverUrl,
    'phone': phone,
    'whatsapp': whatsapp,
    'hours': hours,
    'about': about,
    'offers': offers.toMap(),
    'status': ShowroomStatus.pending.name,
    'ratingAvg': 0,
    'ratingCount': 0,
    'productCount': 0,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };
}
