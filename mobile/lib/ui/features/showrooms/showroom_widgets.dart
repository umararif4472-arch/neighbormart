import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/listing.dart';
import '../../../data/models/showroom.dart';
import '../../../state/app_state.dart';
import '../explore/listing_section_view.dart';
import '../listing_detail/listing_detail_screen.dart';

/// Shared Stores & Showrooms pieces: verified/sample badge, the
/// Rent/Sell/Purchase filter, and the product card (with the
/// showroom badge). Used by the directory and the profile so both
/// behave identically.

class ShowroomBadge extends StatelessWidget {
  final Showroom showroom;
  const ShowroomBadge({super.key, required this.showroom});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (label, icon, color) = showroom.isSample
        ? ('Sample', Icons.science_outlined, scheme.onSurfaceVariant)
        : showroom.isVerified
        ? ('Verified', Icons.verified, scheme.primary)
        : ('Pending review', Icons.hourglass_top, scheme.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// All / Rent / Sell / Purchase — the showroom deal filter.
/// `null` means All.
class DealTypeFilterChips extends StatelessWidget {
  final ListingType? selected;
  final ValueChanged<ListingType?> onChanged;
  const DealTypeFilterChips({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    const options = <(ListingType?, String)>[
      (null, 'All'),
      (ListingType.rent, 'Rent'),
      (ListingType.sell, 'Sell'),
      (ListingType.purchase, 'Purchase'),
    ];
    return Wrap(
      spacing: AppSpacing.sm,
      children: [
        for (final (type, label) in options)
          ChoiceChip(
            key: ValueKey('showroom-deal-${type?.name ?? 'all'}'),
            label: Text(label),
            selected: selected == type,
            onSelected: (_) => onChanged(type),
          ),
      ],
    );
  }
}

List<Listing> filterByDeal(List<Listing> products, ListingType? deal) =>
    deal == null
    ? products
    : products.where((l) => l.listingType == deal).toList();

/// One showroom product. Tapping opens the normal listing detail
/// when the listing is loaded in app state; sample products (and
/// any not in the loaded window) open an info sheet instead, so
/// the demo never lands on a "not found" screen.
class ShowroomProductCard extends StatelessWidget {
  final Listing listing;
  final bool isSample;
  const ShowroomProductCard({
    super.key,
    required this.listing,
    this.isSample = false,
  });

  void _open(BuildContext context) {
    final state = context.read<AppState>();
    if (!isSample && state.listingByIdOrNull(listing.id) != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ListingDetailScreen(listingId: listing.id),
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(listing.title, style: Theme.of(sheetCtx).textTheme.titleLarge),
            const SizedBox(height: AppSpacing.sm),
            Text(
              listingPriceLabel(listing),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Theme.of(sheetCtx).colorScheme.secondary,
              ),
            ),
            if (listing.showroomName != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Icon(
                    Icons.storefront_outlined,
                    size: 16,
                    color: Theme.of(sheetCtx).colorScheme.primary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    listing.showroomName!,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (isSample) const Text(' · Sample'),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Text(listing.description),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(sheetCtx).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(context),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Text(
                  kSectionEmoji[listing.section] ?? '📦',
                  style: const TextStyle(fontSize: 26),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      listing.title,
                      style: theme.textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      listingPriceLabel(listing),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: scheme.secondary,
                      ),
                    ),
                    if (listing.showroomName != null &&
                        listing.showroomName!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.storefront_outlined,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              listing.showroomName!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                          if (isSample)
                            Text(
                              ' · Sample',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ],
                    Text(
                      '${listing.location.area}, ${listing.location.city}',
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Chip(
                label: Text(
                  listingTypeLabel(listing),
                  style: const TextStyle(fontSize: 11),
                ),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Offers row: Sell / Rent out / Purchase from customers / Borrow.
class ShowroomOffersRow extends StatelessWidget {
  final ShowroomOffers offers;
  const ShowroomOffersRow({super.key, required this.offers});

  @override
  Widget build(BuildContext context) {
    final labels = <String>[
      if (offers.sell) 'Sell',
      if (offers.rent) 'Rent out',
      if (offers.purchase) 'Purchase from customers',
      if (offers.borrow) 'Borrow / exchange',
    ];
    if (labels.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        for (final label in labels)
          Chip(
            label: Text(label, style: const TextStyle(fontSize: 11)),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
          ),
      ],
    );
  }
}
