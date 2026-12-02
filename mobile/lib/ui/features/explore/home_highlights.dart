import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/services/services_catalog.dart';
import '../list_item/list_item_screen.dart';
import '../services/services_screen.dart';
import 'advisor_screen.dart';
import 'smart_search_screen.dart';

/// The Home (Explore) highlights block: the parity features that
/// used to live only in the drawer, surfaced at the top of the home
/// feed — an AI tools block (voice advisor banner + Smart Search /
/// AI listing camera tiles) and a NeighborMart services strip.
///
/// Pure presentation + navigation: every tile pushes the same
/// screen the drawer pushes, and a service card opens the Services
/// screen with that service preselected, so its booking form opens
/// straight away. No feature logic lives here.
class HomeHighlights extends StatelessWidget {
  const HomeHighlights({super.key});

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    // The services strip has a fixed height so its cards line up;
    // grow it with the text scaler so the name/tagline/price
    // column still fits at large accessibility text sizes (at the
    // default scale this is exactly 158).
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stripHeight = 158.0 + 68.0 * (textScale - 1).clamp(0.0, 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _HighlightsHeader('AI tools'),
        _AdvisorBanner(onTap: () => _push(context, const AdvisorScreen())),
        const SizedBox(height: AppSpacing.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _AiTile(
                key: const ValueKey('home-smart-search'),
                icon: Icons.manage_search,
                title: 'Smart Search',
                subtitle: 'Search in your own words, or by voice',
                onTap: () => _push(context, const SmartSearchScreen()),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: _AiTile(
                key: const ValueKey('home-ai-camera'),
                icon: Icons.photo_camera_outlined,
                title: 'AI Listing Camera',
                subtitle: 'Snap a photo — AI fills the listing details',
                onTap: () => _push(context, const ListItemScreen()),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        _HighlightsHeader(
          'NeighborMart services',
          actionLabel: 'See all',
          onAction: () => _push(context, const ServicesScreen()),
        ),
        SizedBox(
          height: stripHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            // No horizontal padding: the block already sits inside
            // the feed list's own side padding, so the first card
            // aligns with the AI tiles above it and the strip
            // scrolls within the content width.
            padding: EdgeInsets.zero,
            itemCount: kServicesCatalog.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
            itemBuilder: (context, index) {
              final entry = kServicesCatalog[index];
              return _ServiceStripCard(
                key: ValueKey('home-service-${entry.id}'),
                entry: entry,
                onTap: () =>
                    _push(context, ServicesScreen(initialServiceId: entry.id)),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Section label for a highlights block, in the same register as
/// the category headers in the feed below it, with an optional
/// trailing text action.
class _HighlightsHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _HighlightsHeader(this.title, {this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (actionLabel != null)
            TextButton(
              key: const ValueKey('home-services-all'),
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

/// The flagship AI entry: a full-width hero banner for the voice
/// advisor — a rich terracotta → door-dark gradient band (the kit
/// pair cream is AA-measured on: 4.93:1 on terracotta, 9.97:1 on
/// door dark) with cream text, a cream voice medallion and an
/// amber chevron, so it reads as the premium front door of the
/// AI tools block in both themes instead of a washed-out tint.
class _AdvisorBanner extends StatelessWidget {
  final VoidCallback onTap;
  const _AdvisorBanner({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      key: const ValueKey('home-ai-advisor'),
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      elevation: 3,
      shadowColor: AppColors.doorDark.withValues(alpha: 0.4),
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.terracottaDark, AppColors.doorDark],
          ),
        ),
        child: InkWell(
          onTap: onTap,
          splashColor: AppColors.cream.withValues(alpha: 0.16),
          highlightColor: AppColors.cream.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                    color: AppColors.cream,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.record_voice_over,
                    size: 28,
                    color: AppColors.terracottaDark,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'AI Shopping Assistant',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: AppColors.cream,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Tell it what you need — Urdu or English — and it finds the listing for you.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.cream,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                const Icon(Icons.chevron_right, color: AppColors.brandAmber),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One half-width AI tile (Smart Search / AI Listing Camera).
class _AiTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _AiTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 21, color: scheme.primary),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One card in the services strip: catalog icon, name, tagline and
/// the honest price line. Tapping opens Services with this service
/// preselected (its booking form).
class _ServiceStripCard extends StatelessWidget {
  final ServiceCatalogEntry entry;
  final VoidCallback onTap;
  const _ServiceStripCard({
    super.key,
    required this.entry,
    required this.onTap,
  });

  IconData get _icon => switch (entry.icon) {
    'camera' => Icons.photo_camera_outlined,
    'car' => Icons.directions_car_outlined,
    'clipboard-check' => Icons.assignment_turned_in_outlined,
    _ => Icons.room_service_outlined,
  };

  String get _priceLine => entry.pricePkr != null
      ? '${formatRs(entry.pricePkr!)} flat fee'
      : '5% — only if it sells';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      width: 228,
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(_icon, size: 21, color: scheme.primary),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.arrow_forward,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  entry.name,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  entry.tagline,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const Spacer(),
                Text(
                  _priceLine,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
