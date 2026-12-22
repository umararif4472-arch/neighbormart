import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/showroom.dart';
import '../../../data/services/showrooms_service.dart';
import '../../../state/app_state.dart';
import '../ai_session.dart';

/// Register a store/showroom. Creates `showrooms/{ownerUid}` with
/// status `pending` — an admin verifies before it goes live in the
/// directory. One showroom per user (the document id is the uid).
class RegisterShowroomScreen extends StatefulWidget {
  final ShowroomsService? service;
  const RegisterShowroomScreen({super.key, this.service});

  @override
  State<RegisterShowroomScreen> createState() => _RegisterShowroomScreenState();
}

class _RegisterShowroomScreenState extends State<RegisterShowroomScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _city = TextEditingController();
  final _area = TextEditingController();
  final _phone = TextEditingController();
  final _whatsapp = TextEditingController();
  final _hours = TextEditingController();
  final _about = TextEditingController();
  ShowroomBusinessType _type = ShowroomBusinessType.car;
  bool _sell = true;
  bool _rent = false;
  bool _purchase = false;
  bool _borrow = false;
  bool _submitting = false;
  String? _formError;

  @override
  void dispose() {
    for (final c in [
      _name,
      _brand,
      _city,
      _area,
      _phone,
      _whatsapp,
      _hours,
      _about,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? value, String label) =>
      (value == null || value.trim().isEmpty) ? '$label is required' : null;

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_sell && !_rent && !_purchase && !_borrow) {
      setState(() => _formError = 'Pick at least one thing you offer.');
      return;
    }
    final uid = aiUserId(context.read<AppState>());
    if (uid == null) {
      setState(() => _formError = 'Sign in first to register your showroom.');
      return;
    }
    setState(() {
      _submitting = true;
      _formError = null;
    });
    final now = DateTime.now();
    final draft = Showroom(
      id: uid,
      ownerId: uid,
      name: _name.text.trim(),
      slug: Showroom.slugify(_name.text),
      brand: _brand.text.trim(),
      businessType: _type,
      city: _city.text.trim(),
      area: _area.text.trim(),
      phone: _phone.text.trim(),
      whatsapp: _whatsapp.text.trim().isEmpty
          ? _phone.text.trim()
          : _whatsapp.text.trim(),
      hours: _hours.text.trim(),
      about: _about.text.trim(),
      offers: ShowroomOffers(
        sell: _sell,
        rent: _rent,
        purchase: _purchase,
        borrow: _borrow,
      ),
      status: ShowroomStatus.pending,
      createdAt: now,
      updatedAt: now,
    );
    try {
      final service = widget.service ?? ShowroomsService();
      final saved = await service.registerShowroom(draft);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(saved ? 'Registration received' : 'Demo mode'),
          content: Text(
            saved
                ? 'Your showroom is pending admin verification. '
                      'Once verified, it appears in Stores & '
                      'Showrooms and your listings can carry its badge.'
                : 'You are in demo/offline mode, so nothing was '
                      'sent. Sign in on the live app to register — '
                      'your showroom then goes for admin verification.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(
          () => _formError =
              'Could not send your registration — please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    bool required = false,
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        maxLines: maxLines,
        decoration: InputDecoration(labelText: label, hintText: hint),
        validator: required ? (v) => _required(v, label) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Register store / showroom')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.xxl,
          ),
          children: [
            Text(
              'Grow your business on NeighborMart',
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Registration is free. An admin verifies your business '
              'before it goes live — then your listings carry your '
              'showroom badge, and you can also purchase from '
              'customers.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            _field(
              _name,
              'Store / showroom name',
              hint: 'e.g. Rana Motors',
              required: true,
            ),
            _field(_brand, 'Brand(s) (optional)', hint: 'e.g. Toyota · Honda'),
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              child: DropdownButtonFormField<ShowroomBusinessType>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Business type'),
                items: [
                  for (final type in ShowroomBusinessType.values)
                    DropdownMenuItem(value: type, child: Text(type.label)),
                ],
                onChanged: (type) => setState(() => _type = type ?? _type),
              ),
            ),
            _field(_city, 'City', hint: 'e.g. Sahiwal', required: true),
            _field(_area, 'Area', hint: 'e.g. High Street', required: true),
            _field(
              _phone,
              'Phone',
              hint: '0300 1234567',
              required: true,
              keyboardType: TextInputType.phone,
            ),
            _field(
              _whatsapp,
              'WhatsApp (optional)',
              hint: 'Same as phone if left empty',
              keyboardType: TextInputType.phone,
            ),
            _field(
              _hours,
              'Opening hours (optional)',
              hint: 'Mon–Sat, 10 AM – 8 PM',
            ),
            _field(
              _about,
              'About your business (optional)',
              hint: 'What you sell, rent or purchase…',
              maxLines: 3,
            ),
            Text('You offer', style: theme.textTheme.titleMedium),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Sell products'),
              value: _sell,
              onChanged: (v) => setState(() => _sell = v ?? false),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Rent out products'),
              value: _rent,
              onChanged: (v) => setState(() => _rent = v ?? false),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Purchase from customers'),
              subtitle: const Text('You buy their items / vehicles'),
              value: _purchase,
              onChanged: (v) => setState(() => _purchase = v ?? false),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Borrow / exchange'),
              value: _borrow,
              onChanged: (v) => setState(() => _borrow = v ?? false),
            ),
            if (_formError != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                _formError!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            FilledButton(
              key: const ValueKey('register-showroom-submit'),
              onPressed: _submitting ? null : _submit,
              child: Text(_submitting ? 'Sending…' : 'Send for verification'),
            ),
            TextButton(
              onPressed: _submitting ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
