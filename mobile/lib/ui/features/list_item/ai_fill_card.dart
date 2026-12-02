import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/services/ai/ai_errors.dart';
import '../../../data/services/ai/ai_service.dart';
import '../../../data/services/photo_upload_service.dart';
import '../ai_session.dart';

/// The wizard's "Fill details with AI" card (web PhotosStep parity),
/// shared by both listing flows. Renders nothing until a photo
/// exists; strictly additive — every failure lands in an inline
/// message and the manual flow continues untouched.
///
/// The parent owns the form fields: [onApply] receives the suggestion
/// and writes it into its controllers. [extraNoteFor] lets a flow
/// append its own line to the success message (e.g. a section
/// mismatch warning).
class AiFillCard extends StatefulWidget {
  final ListingPhoto? cover;
  final String? userId;
  final ValueChanged<AiListingSuggestion> onApply;
  final String? Function(AiListingSuggestion suggestion)? extraNoteFor;
  final AiService? aiService;

  const AiFillCard({
    super.key,
    required this.cover,
    required this.userId,
    required this.onApply,
    this.extraNoteFor,
    this.aiService,
  });

  @override
  State<AiFillCard> createState() => _AiFillCardState();
}

class _AiFillCardState extends State<AiFillCard> {
  bool _loading = false;
  String? _status;
  bool _isError = false;

  AiService get _ai => widget.aiService ?? AiService();

  String _mimeTypeFor(ListingPhoto cover) {
    final source = (cover.localPath ?? cover.remoteUrl ?? '').toLowerCase();
    if (source.contains('.png')) return 'image/png';
    if (source.contains('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  /// Bytes for the cover photo: the local pick when there is one,
  /// else a plain GET of the hosted URL (20s timeout).
  Future<Uint8List> _loadBytes(ListingPhoto cover) async {
    final localPath = cover.localPath;
    if (localPath != null && localPath.isNotEmpty) {
      return File(localPath).readAsBytes();
    }
    final remoteUrl = cover.remoteUrl;
    if (remoteUrl == null || remoteUrl.isEmpty) {
      throw StateError('no photo source');
    }
    final client = HttpClient();
    try {
      final request = await client
          .getUrl(Uri.parse(remoteUrl))
          .timeout(const Duration(seconds: 20));
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != 200) throw StateError('photo fetch failed');
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _run() async {
    final cover = widget.cover;
    if (cover == null || _loading) return;
    setState(() {
      _loading = true;
      _status = null;
      _isError = false;
    });
    try {
      final bytes = await _loadBytes(cover);
      final suggestion = await _ai.analyzeListingPhoto(
        imageBytes: bytes,
        mimeType: _mimeTypeFor(cover),
        userId: widget.userId,
      );
      widget.onApply(suggestion);
      final extra = widget.extraNoteFor?.call(suggestion);
      final base = suggestion.visibleDamage.isNotEmpty
          ? 'AI filled in the details — it also spotted: '
                '${suggestion.visibleDamage.join('; ')}. '
                'Review everything before publishing.'
          : 'AI filled in the details. Review everything before publishing.';
      if (!mounted) return;
      setState(() {
        _status = extra == null ? base : '$base $extra';
        _isError = false;
      });
    } on AiServiceError catch (e) {
      if (!mounted) return;
      setState(() {
        _status = e.message;
        _isError = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        // A byte-load failure and a service failure read differently:
        // aiErrorText covers the service shape; anything else here is
        // most likely the photo read, so keep the copy generic-safe.
        _status = e is StateError
            ? 'Could not read that photo — try again, or fill the details in by hand.'
            : aiErrorText(e) == 'Something went wrong — please try again.'
            ? 'AI suggestions are not available right now. You can fill the details in by hand.'
            : aiErrorText(e);
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.cover == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: isDark
            ? scheme.surfaceContainerHighest
            : AppColors.cream.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilledButton.tonalIcon(
            onPressed: _loading ? null : _run,
            icon: _loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome, size: 18),
            label: Text(
              _loading ? 'Looking at your photo…' : 'Fill details with AI',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Your photo is sent to Google AI to suggest details. '
            'You can review and edit everything.',
            style: theme.textTheme.bodySmall,
          ),
          if (_status != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _status!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: _isError
                    ? scheme.error
                    : (isDark ? AppColors.darkMoss : AppColors.mossDark),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The hint shown under an AI-filled condition field (web
/// AiConditionHint parity).
class AiConditionHint extends StatelessWidget {
  const AiConditionHint({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        'AI estimate — suggested from your photo. Check it and change it if it looks off.',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
