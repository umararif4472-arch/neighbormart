import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/trust_score.dart';
import '../../../core/widgets/profile_header.dart';
import '../../../core/widgets/reviews_list.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../data/models/report.dart';
import '../../../data/models/user.dart';
import '../../../state/app_state.dart';
import '../../app_drawer.dart';
import '../item_detail/item_detail_screen.dart';
import '../list_item/list_item_screen.dart';
import '../messages/chat_screen.dart';
import '../not_found/not_found_screen.dart';
import '../safety/report_sheet.dart';
import '../trust/trust_explainer_screen.dart';
import 'edit_profile_screen.dart';
import 'manage_items_screen.dart';
import 'settings_screen.dart';
import 'verification_screen.dart';

/// Profile for any user. The Profile tab renders this for the current
/// user, which adds the account-management entries at the bottom.
///
/// Profiles are NOT mirrored wholesale in live mode: opening this
/// screen fetches just this user's profile document and their
/// reviews (one bounded query each) into AppState's caches, with a
/// loading state until the profile lands. Local/demo mode already
/// holds every seed user, so nothing loads and nothing changes.
class UserProfileScreen extends StatefulWidget {
  final String userId;
  const UserProfileScreen({super.key, required this.userId});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  bool _loadDone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = context.read<AppState>();
    await state.ensureUserLoaded(widget.userId);
    await state.ensureReviewsForUser(widget.userId);
    if (mounted) setState(() => _loadDone = true);
  }

  String get userId => widget.userId;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.userByIdOrNull(userId);
    if (user == null) {
      if (!_loadDone && state.liveMode) {
        return Scaffold(
          appBar: AppBar(
            leading: const ShellMenuButton(),
            title: const Text('Neighbor profile'),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      return const NotFoundScreen(
        message: 'That neighbor is not on the block anymore.',
      );
    }
    final isOwn = user.id == state.currentUser.id;
    final trust = state.trustFor(user);
    final items = state.items.where((i) => i.ownerId == user.id).toList();
    final reviews = state.reviewsFor(user.id);
    return Scaffold(
      appBar: AppBar(
        leading: const ShellMenuButton(),
        title: Text(isOwn ? 'Profile' : 'Neighbor profile'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          kBottomListPadding,
        ),
        children: [
          ProfileHeaderCard(user: user, trust: trust),
          const SizedBox(height: AppSpacing.md),
          Text(user.bio),
          if (isOwn && user.interests.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: user.interests
                  .map(
                    (interest) => Chip(
                      label: Text(interest),
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      visualDensity: VisualDensity.compact,
                    ),
                  )
                  .toList(),
            ),
          ],
          if (!isOwn) ...[
            const SizedBox(height: 14),
            if (state.isBlocked(user.id)) ...[
              // Phase 8 blocked state: banner + the way back.
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.block,
                      size: 20,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'You blocked this neighbor — their listings are '
                        'hidden from your Explore.',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    context.read<AppState>().unblockUser(user.id);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          '${user.name.split(' ').first} unblocked.',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.lock_open_outlined),
                  label: const Text('Unblock'),
                ),
              ),
            ] else ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ChatScreen.forUser(otherUserId: user.id),
                    ),
                  ),
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: Text('Message ${user.name.split(' ').first}'),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => ReportSheet.show(
                        context,
                        targetType: ReportTargetType.user,
                        targetId: user.id,
                        targetOwnerId: user.id,
                        targetLabel: user.name.split(' ').first,
                      ),
                      icon: const Icon(Icons.flag_outlined, size: 18),
                      label: const Text('Report user'),
                    ),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => _confirmBlock(context, user),
                      icon: const Icon(Icons.block, size: 18),
                      label: const Text('Block user'),
                    ),
                  ),
                ],
              ),
            ],
          ],
          const SizedBox(height: AppSpacing.xl),
          Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const TrustExplainerScreen()),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${trust.total}',
                          style: TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Trust score',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: TrustBadge(result: trust),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _Bar(
                      label: 'On-time returns',
                      points: trust.breakdown.onTimeReturns,
                      max: kOnTimeMax,
                    ),
                    _Bar(
                      label: 'Reviews',
                      points: trust.breakdown.reviews,
                      max: kReviewsMax,
                    ),
                    _Bar(
                      label: 'Completed deals',
                      points: trust.breakdown.completedDeals,
                      max: kDealsMax,
                    ),
                    _Bar(
                      label: 'Verified profile',
                      points: trust.breakdown.verification,
                      max: 10,
                    ),
                    _Bar(
                      label: 'Account age',
                      points: trust.breakdown.accountAge,
                      max: kAccountAgeMax,
                    ),
                    _Bar(
                      label: 'Responsiveness',
                      points: trust.breakdown.responsiveness,
                      max: 15,
                    ),
                    if (trust.breakdown.confirmedPenalty > 0)
                      _Bar(
                        label: 'Confirmed report/damage penalty',
                        points: -trust.breakdown.confirmedPenalty,
                        max: kPenaltyMax,
                      ),
                    Text(
                      'Tap to see how trust works',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  label: 'Lends',
                  value: '${user.stats.successfulLends}',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatCard(
                  label: 'Borrows',
                  value: '${user.stats.successfulBorrows}',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatCard(
                  label: 'On-time',
                  value:
                      '${user.stats.onTimeReturns}/${user.stats.onTimeReturns + user.stats.lateReturns}',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          Text('Badges', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (user.badges.isEmpty)
            const Text('No badges yet — the first completed deal earns one.')
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: user.badges
                  .map(
                    (b) => Chip(
                      avatar: const Icon(Icons.emoji_events, size: 16),
                      label: Text(b.label),
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                    ),
                  )
                  .toList(),
            ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            isOwn
                ? 'My listings (${items.length})'
                : 'Listed by ${user.name.split(' ').first} (${items.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (items.isEmpty && isOwn)
            _EmptyStateCard(
              icon: Icons.inventory_2_outlined,
              message:
                  'Nothing listed yet — share something your neighbors '
                  'will love.',
              actionLabel: 'List your first item',
              onAction: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const ListItemScreen())),
            )
          else if (items.isEmpty)
            const Text('Nothing listed yet.')
          else
            ...items.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    leading: ItemPhoto.forItem(
                      item,
                      width: 44,
                      height: 44,
                      radius: 12,
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text('${item.category} · ${item.availability}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ItemDetailScreen(itemId: item.id),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            'Reviews (${reviews.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (reviews.isEmpty && isOwn)
            const _EmptyStateCard(
              icon: Icons.rate_review_outlined,
              message:
                  'No reviews yet — your first completed deal will '
                  'bring one in.',
            )
          else
            ReviewsList(reviews: reviews, showItemTitle: true),
          if (isOwn) ...[
            const SizedBox(height: AppSpacing.xl),
            Text('Account', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            _AccountTile(
              icon: Icons.edit_outlined,
              title: 'Edit profile',
              subtitle: 'Name, bio, phone, area & interests',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const EditProfileScreen()),
              ),
            ),
            _AccountTile(
              icon: Icons.verified_outlined,
              title: 'Verification',
              subtitle: 'Verify phone and email to earn trust points',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const VerificationScreen()),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Marketplace', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            _AccountTile(
              icon: Icons.inventory_2_outlined,
              title: 'Manage my items',
              subtitle: 'Edit, delete, or pause your listings',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ManageItemsScreen()),
              ),
            ),
            _AccountTile(
              icon: Icons.school_outlined,
              title: 'How trust works',
              subtitle: 'The five ingredients of your trust score',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const TrustExplainerScreen()),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('App', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            _AccountTile(
              icon: Icons.settings_outlined,
              title: 'Settings',
              subtitle: 'Notifications, reset, sign out',
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            ),
          ],
        ],
      ),
    );
  }
}

/// Block confirmation: explains the effect before it happens, then
/// confirms with a snackbar once done.
Future<void> _confirmBlock(BuildContext context, AppUser user) async {
  final firstName = user.name.split(' ').first;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      // Scrollable: at very large text scales the title +
      // content must scroll instead of overflowing the dialog.
      scrollable: true,
      title: Text('Block $firstName?'),
      content: Text(
        'Their listings will be hidden from your Explore and section '
        'lists. You can unblock them anytime from Settings.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Block'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  context.read<AppState>().blockUser(user.id);
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('$firstName blocked.')));
}

class _AccountTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _AccountTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Card(
        child: ListTile(
          // ListTile with a subtitle is ~72dp — comfortably over the
          // 48dp minimum row height.
          leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      ),
    );
  }
}

/// Friendly empty state: icon, one warm line, and (when it makes
/// sense) a call to action — instead of a bare "Nothing here" text.
class _EmptyStateCard extends StatelessWidget {
  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _EmptyStateCard({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });
  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          children: [
            Icon(
              icon,
              size: 36,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(message, textAlign: TextAlign.center),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.add),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  final String label;
  final int points;
  final int max;
  const _Bar({required this.label, required this.points, required this.max});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: max == 0 ? 0 : points.clamp(0, max) / max,
                minHeight: 9,
                backgroundColor: Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest,
                color: Theme.of(context).colorScheme.secondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$points/$max',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  const _StatCard({required this.label, required this.value});
  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
