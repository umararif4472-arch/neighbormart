/// The NeighborMart Services catalog — the single source of truth for
/// what the NeighborMart team itself sells (as opposed to user
/// listings). Verbatim port of web `src/services/servicesCatalog.ts`.
///
/// Honest pricing model for this release: there is NO online payment.
/// Flat-fee services are paid when the work is done (cash or bank
/// transfer); Sell It For Me takes 5% of the final sale price and only
/// if the item actually sells. Every booking snapshots the price (and
/// name) at booking time, so a later catalog change never rewrites an
/// existing booking.
class ServiceCatalogEntry {
  final String id;
  final String name;
  final String tagline;
  final String description;

  /// Exactly three short steps, shown on the service card.
  final List<String> howItWorks;

  /// Flat fee in PKR, or null for the percent-priced service.
  final int? pricePkr;

  /// Plain-English price explanation, shown wherever the price appears.
  final String priceNote;

  /// Icon key — the UI layer maps these to stroke icons:
  /// 'camera' | 'car' | 'clipboard-check'.
  final String icon;

  const ServiceCatalogEntry({
    required this.id,
    required this.name,
    required this.tagline,
    required this.description,
    required this.howItWorks,
    required this.pricePkr,
    required this.priceNote,
    required this.icon,
  });
}

const List<ServiceCatalogEntry> kServicesCatalog = [
  ServiceCatalogEntry(
    id: 'sell-it-for-me',
    name: 'Sell It For Me',
    tagline: 'Hand us the item — we handle the sale.',
    description: 'Selling takes time: photos, replies, meetups. With Sell It For Me, the NeighborMart team photographs your item, writes and posts the listing, answers buyers and arranges the handover in Lahore. You only step in to hand over the item and receive your money.',
    howItWorks: [
      'Tell us about the item and book a pickup or drop-off in Lahore.',
      'We photograph it, write the listing, post it, and handle buyer messages and meetups.',
      "When it sells, you get the sale price minus 5% — if it doesn't sell, you pay nothing.",
    ],
    pricePkr: null,
    priceNote:
        '5% of the final sale price — only if it sells. No sale, no fee.',
    icon: 'camera',
  ),
  ServiceCatalogEntry(
    id: 'car-inspection',
    name: 'Car Inspection',
    tagline: 'Know before you buy.',
    description: 'Found a car you like? Before money changes hands, a mechanic checks the engine, body, suspension, electricals and documents, and sends you a clear condition report with photos — so you negotiate with facts, anywhere in Lahore.',
    howItWorks: [
      "Book with the car's location and your preferred time.",
      'Our mechanic inspects the car on the spot — engine, body, suspension, electricals, documents.',
      'You receive a condition report with photos before you decide.',
    ],
    pricePkr: 3500,
    priceNote: 'Flat fee. Pay when the inspection is done — cash or bank transfer. No online payment.',
    icon: 'car',
  ),
  ServiceCatalogEntry(
    id: 'house-inspection',
    name: 'House Inspection',
    tagline: 'See the problems before you sign.',
    description: 'Renting or buying a house in Lahore? We visit the property and check the structure, wiring, plumbing, seepage and fittings, then deliver a photo report of everything we found — the things a quick visit usually misses.',
    howItWorks: [
      "Book with the property's area and your preferred time.",
      'Our inspector visits and checks structure, wiring, plumbing, seepage and fittings.',
      'You receive a photo report of the findings before you commit.',
    ],
    pricePkr: 5000,
    priceNote: 'Flat fee. Pay when the inspection is done — cash or bank transfer. No online payment.',
    icon: 'clipboard-check',
  ),
];

ServiceCatalogEntry? serviceById(String id) {
  for (final service in kServicesCatalog) {
    if (service.id == id) return service;
  }
  return null;
}
