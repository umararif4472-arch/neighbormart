import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/listing.dart';
import '../../../data/models/showroom.dart';
import '../../../data/services/showrooms_service.dart';
import 'showroom_widgets.dart';

/// One store/showroom: identity, verified/sample badge, rating,
/// stats, contact details, offers, and its own products under the
/// All / Rent / Sell / Purchase filter.
class ShowroomProfileScreen extends StatefulWidget {
  final Showroom showroom;
  final ShowroomsService? service;
  final List<Listing>? initialProducts;
  const ShowroomProfileScreen({
    super.key,
    required this.showroom,
    this.service,
    this.initialProducts,
  });

  @override
  State<ShowroomProfileScreen> createState() => _ShowroomProfileScreenState();
}

class _ShowroomProfileScreenState extends State<ShowroomProfileScreen> {
  List<Listing>? _products;
  ListingType? _dealFilter;

  Showroom get showroom => widget.showroom;

  @override
  void initState() {
    super.initState();
    _products = widget.initialProducts;
    if (_products == null) _load();
  }

  Future<void> _load() async {
    final service = widget.service ?? ShowroomsService();
    final products = await service.fetchProducts(showroom);
    if (mounted) setState(() => _products = products);
  }

  int _count(List<Listing> products, ListingType type) =>
      products.where((l) => l.listingType == type).length;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final products = _products ?? const <Listing>[];
    final visible = filterByDeal(products, _dealFilter);
    return Scaffold(
      appBar: AppBar(title: Text(showroom.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: scheme.primary.withValues(alpha: 0.12),
                child: Text(
                  showroom.initials,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: scheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(showroom.name, style: theme.textTheme.titleLarge),
                    Text(
                      [
                        showroom.businessType.label,
                        if (showroom.brand.isNotEmpty) showroom.brand,
                      ].join(' · '),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '${showroom.area}, ${showroom.city}'
                      '${showroom.ratingCount > 0 ? ' · ★ ${showroom.ratingAvg.toStringAsFixed(1)} (${showroom.ratingCount} reviews)' : ''}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              ShowroomBadge(showroom: showroom),
            ],
          ),
          if (showroom.isSample) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Sample showroom for demo — not a real business.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (showroom.about.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(showroom.about, style: theme.textTheme.bodyMedium),
          ],
          const SizedBox(height: AppSpacing.md),
          ShowroomOffersRow(offers: showroom.offers),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              _Stat(label: 'Listed', value: '${products.length}'),
              _Stat(
                label: 'For rent',
                value: '${_count(products, ListingType.rent)}',
              ),
              _Stat(
                label: 'For sale',
                value: '${_count(products, ListingType.sell)}',
              ),
              _Stat(
                label: 'We purchase',
                value: '${_count(products, ListingType.purchase)}',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          if (showroom.phone.isNotEmpty)
            _InfoRow(icon: Icons.phone_outlined, text: showroom.phone),
          if (showroom.whatsapp.isNotEmpty &&
              showroom.whatsapp != showroom.phone)
            _InfoRow(
              icon: Icons.chat_outlined,
              text: 'WhatsApp: ${showroom.whatsapp}',
            ),
          if (showroom.hours.isNotEmpty)
            _InfoRow(icon: Icons.schedule_outlined, text: showroom.hours),
          _InfoRow(
            icon: Icons.place_outlined,
            text: '${showroom.area}, ${showroom.city}',
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Products', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          DealTypeFilterChips(
            selected: _dealFilter,
            onChanged: (deal) => setState(() => _dealFilter = deal),
          ),
          const SizedBox(height: AppSpacing.md),
          if (_products == null)
            const Center(child: CircularProgressIndicator())
          else if (visible.isEmpty)
            Text(
              'No products match this filter yet.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          else
            for (final listing in visible)
              ShowroomProductCard(
                listing: listing,
                isSample: showroom.isSample,
              ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  const _Stat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(value, style: theme.textTheme.titleLarge),
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String text;
  const _InfoRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
