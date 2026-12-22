import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/listing.dart';
import '../../../data/models/showroom.dart';
import '../../../data/services/showrooms_service.dart';
import 'register_showroom_screen.dart';
import 'showroom_profile_screen.dart';
import 'showroom_widgets.dart';

/// Stores & Showrooms directory (additive): verified businesses,
/// filterable by business type, with their products below under
/// the All / Rent / Sell / Purchase filter. When no verified
/// showroom exists yet, clearly-labelled samples are shown so the
/// feature can be demoed — never presented as real businesses.
class ShowroomsScreen extends StatefulWidget {
  final ShowroomsService? service;
  const ShowroomsScreen({super.key, this.service});

  @override
  State<ShowroomsScreen> createState() => _ShowroomsScreenState();
}

class _ShowroomsScreenState extends State<ShowroomsScreen> {
  ShowroomsResult? _result;
  Map<String, List<Listing>> _productsByShowroom = const {};
  ShowroomBusinessType? _typeFilter;
  ListingType? _dealFilter;
  bool _loading = true;

  ShowroomsService get _service => widget.service ?? ShowroomsService();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final result = await _service.fetchVerifiedShowrooms();
    // Products for the first few showrooms power the section below;
    // each profile loads its own full list on open.
    final products = <String, List<Listing>>{};
    for (final showroom in result.showrooms.take(10)) {
      products[showroom.id] = await _service.fetchProducts(showroom);
    }
    if (!mounted) return;
    setState(() {
      _result = result;
      _productsByShowroom = products;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final result = _result;
    final showrooms = (result?.showrooms ?? const <Showroom>[])
        .where((s) => _typeFilter == null || s.businessType == _typeFilter)
        .toList();
    final visibleIds = showrooms.map((s) => s.id).toSet();
    final products = filterByDeal([
      for (final entry in _productsByShowroom.entries)
        if (visibleIds.contains(entry.key)) ...entry.value,
    ], _dealFilter);
    return Scaffold(
      appBar: AppBar(title: const Text('Stores & Showrooms')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.xxl,
              ),
              children: [
                Text(
                  'Verified stores & showrooms',
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Businesses that rent, sell — and purchase your own '
                  'items and vehicles. Individual neighbor listings '
                  'work exactly as before.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (result?.isSampleData ?? false) ...[
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.science_outlined,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            'Sample showrooms for demo — no verified '
                            'store has registered yet. These are not '
                            'real businesses.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('showrooms-register'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            RegisterShowroomScreen(service: widget.service),
                      ),
                    ),
                    icon: const Icon(Icons.storefront_outlined),
                    label: const Text('Register your store / showroom'),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    ChoiceChip(
                      label: const Text('All types'),
                      selected: _typeFilter == null,
                      onSelected: (_) => setState(() => _typeFilter = null),
                    ),
                    for (final type in ShowroomBusinessType.values)
                      ChoiceChip(
                        label: Text(type.label),
                        selected: _typeFilter == type,
                        onSelected: (_) => setState(() => _typeFilter = type),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                if (showrooms.isEmpty)
                  Text(
                    'No showrooms of this type yet.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                else
                  for (final showroom in showrooms)
                    _ShowroomCard(
                      showroom: showroom,
                      productCount:
                          _productsByShowroom[showroom.id]?.length ??
                          showroom.productCount,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ShowroomProfileScreen(
                            showroom: showroom,
                            service: widget.service,
                            initialProducts: _productsByShowroom[showroom.id],
                          ),
                        ),
                      ),
                    ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Products from showrooms',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.sm),
                DealTypeFilterChips(
                  selected: _dealFilter,
                  onChanged: (deal) => setState(() => _dealFilter = deal),
                ),
                const SizedBox(height: AppSpacing.md),
                if (products.isEmpty)
                  Text(
                    'No products match this filter yet.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                else
                  for (final listing in products)
                    ShowroomProductCard(
                      listing: listing,
                      isSample: result?.isSampleData ?? false,
                    ),
              ],
            ),
    );
  }
}

class _ShowroomCard extends StatelessWidget {
  final Showroom showroom;
  final int productCount;
  final VoidCallback onTap;
  const _ShowroomCard({
    required this.showroom,
    required this.productCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: scheme.primary.withValues(alpha: 0.12),
                    child: Text(
                      showroom.initials,
                      style: TextStyle(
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
                        Text(
                          showroom.name,
                          style: theme.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          [
                            showroom.businessType.label,
                            if (showroom.brand.isNotEmpty) showroom.brand,
                          ].join(' · '),
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${showroom.area}, ${showroom.city}'
                          '${showroom.ratingCount > 0 ? ' · ★ ${showroom.ratingAvg.toStringAsFixed(1)} (${showroom.ratingCount})' : ''}'
                          ' · $productCount products',
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  ShowroomBadge(showroom: showroom),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              ShowroomOffersRow(offers: showroom.offers),
            ],
          ),
        ),
      ),
    );
  }
}
