import '../../models/listing.dart';

/// Category matching — each section stores its "category" differently
/// (port of web smartSearch.ts listingCategoryText / matchesCategory,
/// plus advisorService.ts conditionTextOf).

/// The searchable category text of a listing, whatever its section.
String listingCategoryText(Listing listing) {
  return switch (listing) {
    ItemListing l => l.details.category,
    PropertyListing l => l.details.propertyType.name,
    VehicleListing l => '${l.details.make} ${l.details.model}',
    ArenaListing l => l.details.sportTypes.join(' '),
    _ => '',
  };
}

/// Does this listing belong to the parsed category? Null = any.
bool matchesCategory(Listing listing, String? category) {
  if (category == null) return true;
  final wanted = category.trim().toLowerCase();
  if (wanted.isEmpty) return true;
  return switch (listing) {
    ItemListing l => l.details.category.toLowerCase() == wanted,
    PropertyListing l => l.details.propertyType.name.toLowerCase() == wanted,
    VehicleListing l =>
      listingCategoryText(l).toLowerCase().contains(wanted) ||
          wanted.contains(l.details.make.toLowerCase()),
    ArenaListing l => l.details.sportTypes.any(
      (sport) =>
          sport.toLowerCase().contains(wanted) ||
          wanted.contains(sport.toLowerCase()),
    ),
    _ => false,
  };
}

/// Seller-stated condition text, where the section carries one.
String? conditionTextOf(Listing listing) {
  return switch (listing) {
    ItemListing l =>
      l.details.condition.trim().isEmpty ? null : l.details.condition.trim(),
    VehicleListing l =>
      l.details.condition.trim().isEmpty ? null : l.details.condition.trim(),
    PropertyListing l => l.details.furnished ? 'Furnished' : 'Unfurnished',
    ArenaListing l =>
      l.details.surface.trim().isEmpty ? null : l.details.surface.trim(),
    _ => null,
  };
}
