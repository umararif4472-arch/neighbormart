import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../cloudinary_config.dart';
import '../config.dart';
import '../theme/app_theme.dart';
import '../utils/trust_score.dart';
import '../../data/models/item.dart';
import '../../data/models/user.dart';

/// Bottom inset for tab lists, so the last row always scrolls clear of
/// the floating "List item" button and the navigation bar. Sized to
/// cover the taller of the two: the 68dp navigation bar (theme
/// height) and the extended FAB (~48dp + 16dp float margin + slack).
/// Only Explore still shows the FAB; the other tab screens keep the
/// same reserve so lists end with a consistent, bar-clear margin.
const double kBottomListPadding = 96.0;

IconData categoryIcon(String category) {
  switch (category) {
    case 'Tools':
      return Icons.build;
    case 'Outdoor & Camping':
      return Icons.terrain;
    case 'Party & Events':
      return Icons.celebration;
    case 'Kitchen':
      return Icons.kitchen;
    case 'Electronics':
      return Icons.devices;
    case 'Sports':
      return Icons.sports;
    case 'Kids & Baby':
      return Icons.child_friendly;
    case 'Cars & Vehicles':
      return Icons.directions_car;
    case 'Houses & Places':
      return Icons.house;
    case 'Indoor Sports':
      return Icons.sports_tennis;
    default:
      return Icons.inventory_2;
  }
}

/// True for photo strings that should load over the network. Anything
/// else is treated as a local file path (e.g. from the image picker).
bool isNetworkPhotoSource(String source) =>
    source.startsWith('http://') ||
    source.startsWith('https://') ||
    source.startsWith('blob:');

/// Category tile used as the photo placeholder and error fallback.
/// Expands to [width]/[height] when given; the icon stays modest.
Widget _photoFallback(
  BuildContext context,
  String category, {
  required double iconSize,
  double? width,
  double? height,
}) => Container(
  width: width,
  height: height,
  color: Theme.of(context).colorScheme.surfaceContainerHighest,
  child: Center(
    child: Icon(
      categoryIcon(category),
      color: Theme.of(context).colorScheme.primary,
      size: iconSize,
    ),
  ),
);

/// Renders one photo [source] of an item, whatever kind of source it is:
/// network URL (seeded picsum photos) or a local file path (photos picked
/// on the phone, which live in the same photos list). Local files are
/// web-guarded — on web a file path falls back to a network load attempt,
/// which ends at the category fallback if it cannot load.
Widget itemPhotoImage(
  String source, {
  required String category,
  BoxFit fit = BoxFit.cover,
  double fallbackSize = 72,
  double? width,
  double? height,
}) {
  if (isNetworkPhotoSource(source) || kIsWeb) {
    return CachedNetworkImage(
      // Phase 4: Cloudinary photos are served with the card transform
      // (smaller, auto-format); foreign URLs pass through unchanged.
      // Wave 2 (G): disk-cached so re-scrolling a list no longer
      // re-downloads every photo; placeholder/error keep the exact
      // category fallback Image.network showed while loading/failed.
      imageUrl: cardImageUrl(source),
      fit: fit,
      width: width,
      height: height,
      placeholder: (context, _) => _photoFallback(
        context,
        category,
        iconSize: fallbackSize * 0.5,
        width: width,
        height: height,
      ),
      errorWidget: (context, _, _) => _photoFallback(
        context,
        category,
        iconSize: fallbackSize * 0.5,
        width: width,
        height: height,
      ),
    );
  }
  return Image.file(
    File(source),
    fit: fit,
    width: width,
    height: height,
    errorBuilder: (context, _, _) => _photoFallback(
      context,
      category,
      iconSize: fallbackSize * 0.5,
      width: width,
      height: height,
    ),
  );
}

/// Square photo thumbnail for an item: its first photo when it has one,
/// the category tile when it truly has none.
class ItemPhoto extends StatelessWidget {
  final String? photo;
  final String category;
  final double width;
  final double height;
  final double radius;

  const ItemPhoto({
    super.key,
    required this.photo,
    required this.category,
    this.width = 72,
    this.height = 72,
    this.radius = 14,
  });

  factory ItemPhoto.forItem(
    Item item, {
    Key? key,
    double width = 72,
    double height = 72,
    double radius = 14,
  }) {
    return ItemPhoto(
      key: key,
      photo: item.photos.isEmpty ? null : item.photos.first,
      category: item.category,
      width: width,
      height: height,
      radius: radius,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (photo == null) {
      return CategoryTile(category: category, size: width);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: itemPhotoImage(
          photo!,
          category: category,
          fit: BoxFit.cover,
          fallbackSize: width,
          width: width,
          height: height,
        ),
      ),
    );
  }
}

/// Foreground color for a trust tier, used as text/icon color on a
/// tinted chip. Dark variants are lightened to keep AA contrast on
/// the dark surfaces.
Color tierColor(String tierName, [Brightness brightness = Brightness.light]) {
  final dark = brightness == Brightness.dark;
  switch (tierName) {
    case 'Community Pillar':
      return dark ? AppColors.darkMoss : AppColors.mossDark;
    case 'Trusted':
      return dark ? AppColors.darkMoss : AppColors.moss;
    case 'Reliable':
      return amberAccentColor(brightness);
    default:
      return dark ? AppColors.darkInkSoft : AppColors.barkLight;
  }
}

class TrustBadge extends StatelessWidget {
  final TrustScoreResult result;
  final bool compact;
  const TrustBadge({super.key, required this.result, this.compact = false});
  @override
  Widget build(BuildContext context) {
    final color = tierColor(result.tierName, Theme.of(context).brightness);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified, size: compact ? 13 : 15, color: color),
          const SizedBox(width: 4),
          Text(
            '${result.total} · ${result.tierName}',
            style: TextStyle(
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class UserAvatar extends StatelessWidget {
  final AppUser user;
  final double radius;
  const UserAvatar({super.key, required this.user, this.radius = 20});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.secondary.withValues(alpha: 0.18),
      child: Text(
        user.initials,
        style: TextStyle(
          fontSize: radius * 0.8,
          fontWeight: FontWeight.w700,
          color: scheme.secondary,
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  final String status;
  final bool isOverdue;
  const StatusChip({super.key, required this.status, this.isOverdue = false});
  @override
  Widget build(BuildContext context) {
    final label = isOverdue ? 'Overdue' : _label(status);
    final color = isOverdue
        ? Theme.of(context).colorScheme.error
        : _color(status, Theme.of(context).brightness);
    // Width-capped with an ellipsized single-line label: the chip
    // usually sits as a non-flex child in a card header row, where
    // it sizes to its text. Under coarse font metrics (2.0x text
    // scale, CI test font) a long label like "Completed" grew
    // wide enough to overflow the row outright and to squeeze
    // the flexible title column beside it below the width its
    // own rows need (CI overflow harness, ActivityScreen cards
    // @ 320dp / 2.0x). Real fonts stay far under the cap, so the
    // chip looks identical in normal use.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 160),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    );
  }

  String _label(String s) {
    switch (s) {
      case 'pending':
        return 'Pending';
      case 'approved':
        return 'Approved';
      case 'active':
        return 'Active';
      case 'returned':
        return 'Returned';
      case 'completed':
        return 'Completed';
      case 'reviewed':
        return 'Reviewed';
      case 'declined':
        return 'Declined';
      case 'cancelled':
        return 'Cancelled';
      default:
        return s;
    }
  }

  Color _color(String s, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    switch (s) {
      case 'pending':
        return amberAccentColor(brightness);
      case 'approved':
        return dark ? AppColors.darkMoss : AppColors.moss;
      case 'active':
        return dark ? AppColors.darkPrimary : AppColors.terracotta;
      case 'returned':
        return dark ? AppColors.darkMoss : AppColors.mossDark;
      case 'completed':
        return dark ? AppColors.darkMoss : AppColors.moss;
      case 'reviewed':
        return dark ? AppColors.darkInkSoft : AppColors.barkLight;
      case 'declined':
        return dark ? AppColors.darkError : AppColors.errorRed;
      default:
        return dark ? AppColors.darkInkSoft : AppColors.barkLight;
    }
  }
}

class CategoryTile extends StatelessWidget {
  final String category;
  final double size;
  const CategoryTile({super.key, required this.category, this.size = 56});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        categoryIcon(category),
        color: Theme.of(context).colorScheme.primary,
        size: size * 0.5,
      ),
    );
  }
}

/// Celebration feedback for a completed action: a moss-green check that
/// pops in with a short easeOutBack scale animation, plus a short
/// explanation. Used after publishing a listing and sending a request.
Future<void> showSuccessDialog(
  BuildContext context, {
  required String title,
  required String message,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SuccessDialog(title: title, message: message),
  );
}

class _SuccessDialog extends StatefulWidget {
  final String title;
  final String message;
  const _SuccessDialog({required this.title, required this.message});
  @override
  State<_SuccessDialog> createState() => _SuccessDialogState();
}

class _SuccessDialogState extends State<_SuccessDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  )..forward();
  late final Animation<double> _scale = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutBack,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // Scrollable: at very large text scales the title +
      // content must scroll instead of overflowing the dialog.
      scrollable: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          ScaleTransition(
            scale: _scale,
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.secondary,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check,
                color: Theme.of(context).colorScheme.onSecondary,
                size: 40,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            widget.title,
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(widget.message, textAlign: TextAlign.center),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Google's official multicolour "G" logo, from the canonical
/// artwork in Google's Sign in with Google branding guidelines.
/// Rendered from the bundled SVG asset ([kGoogleGLogoAsset]) —
/// never hand-paint, redraw or recolour it.
class GoogleGLogo extends StatelessWidget {
  final double size;

  const GoogleGLogo({super.key, this.size = 22});

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      kGoogleGLogoAsset,
      width: size,
      height: size,
      semanticsLabel: 'Google',
    );
  }
}

/// Premium press feedback: scales to 0.97 while pressed, springs back
/// with the shared cubic-bezier(0.22, 1, 0.36, 1) curve. Transform
/// only; reduced-motion users get no scaling.
class PressScale extends StatefulWidget {
  final Widget child;
  const PressScale({super.key, required this.child});

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    // Listener (not GestureDetector) so press feedback never steals
    // the tap from an inner InkWell/button.
    return Listener(
      onPointerDown: reduce ? null : (_) => setState(() => _pressed = true),
      onPointerUp: reduce ? null : (_) => setState(() => _pressed = false),
      onPointerCancel: reduce ? null : (_) => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1,
        duration: const Duration(milliseconds: 220),
        curve: const Cubic(0.22, 1, 0.36, 1),
        child: widget.child,
      ),
    );
  }
}

/// Entrance fade + rise for list/hero elements, staggered by [index].
class FadeRise extends StatelessWidget {
  final Widget child;
  final int index;
  const FadeRise({super.key, required this.child, this.index = 0});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 550 + (index.clamp(0, 8) * 45)),
      curve: const Cubic(0.22, 1, 0.36, 1),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
