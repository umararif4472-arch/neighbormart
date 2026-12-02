import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/service_booking.dart';
import '../../../data/services/api_exception.dart';
import '../../../data/services/service_booking_validation.dart';
import '../../../data/services/service_bookings_service.dart';
import '../../../data/services/services_catalog.dart';
import '../../../state/app_state.dart';
import '../ai_session.dart';

/// Services (web ServicesPage parity): NeighborMart's own services,
/// provided by the NeighborMart team in Lahore. Booking is a
/// signed-in form that creates a request the team works offline.
/// Payment copy is honest: no online payment exists — flat fees are
/// paid when the work is done, and Sell It For Me charges 5% only if
/// it sells.
class ServicesScreen extends StatefulWidget {
  final ServiceBookingsService? bookingsService;

  /// A catalog service to open pre-selected (e.g. its card was
  /// tapped on Home): as soon as the screen loads, that service's
  /// booking form opens — the same form, through the same code
  /// path, as tapping its own Book button below.
  final String? initialServiceId;

  const ServicesScreen({super.key, this.bookingsService, this.initialServiceId});

  @override
  State<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends State<ServicesScreen> {
  List<ServiceBooking>? _mine;
  String? _bookingsError;
  bool _cancelling = false;

  ServiceBookingsService get _bookings =>
      widget.bookingsService ?? ServiceBookingsService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadMine();
      final entry = widget.initialServiceId == null
          ? null
          : serviceById(widget.initialServiceId!);
      if (entry != null && mounted) {
        _openBooking(context, entry, aiUserId(context.read<AppState>()));
      }
    });
  }

  Future<void> _loadMine() async {
    if (!mounted) return;
    final uid = aiUserId(context.read<AppState>());
    if (uid == null) {
      setState(() => _mine = const []);
      return;
    }
    try {
      final rows = await _bookings.getMyServiceBookings(uid);
      if (mounted) {
        setState(() {
          _mine = rows;
          _bookingsError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _mine = const [];
          _bookingsError = e is ApiException
              ? e.message
              : 'Could not load your bookings.';
        });
      }
    }
  }

  Future<void> _cancel(ServiceBooking booking) async {
    final uid = aiUserId(context.read<AppState>());
    if (uid == null || _cancelling) return;
    setState(() => _cancelling = true);
    try {
      await _bookings.cancelServiceBooking(booking.id, uid);
      await _loadMine();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is ApiException
                  ? e.message
                  : 'Could not cancel that booking — try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  void _openBooking(
    BuildContext context,
    ServiceCatalogEntry entry,
    String? uid,
  ) {
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to book this service.')),
      );
      return;
    }
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => BookingFormScreen(
              entry: entry,
              uid: uid,
              bookingsService: widget.bookingsService,
            ),
          ),
        )
        .then((_) => _loadMine());
  }

  IconData _iconFor(String icon) => switch (icon) {
    'camera' => Icons.photo_camera_outlined,
    'car' => Icons.directions_car_outlined,
    'clipboard-check' => Icons.assignment_turned_in_outlined,
    _ => Icons.room_service_outlined,
  };

  String _windowLabel(ServiceTimeWindow w) => switch (w) {
    ServiceTimeWindow.morning => 'Morning',
    ServiceTimeWindow.afternoon => 'Afternoon',
    ServiceTimeWindow.evening => 'Evening',
  };

  (String, Color) _statusStyle(BuildContext context, ServiceBookingStatus s) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return switch (s) {
      ServiceBookingStatus.requested => ('Requested', amberAccentOf(context)),
      ServiceBookingStatus.confirmed => ('Confirmed', scheme.primary),
      ServiceBookingStatus.completed => (
        'Completed',
        isDark ? AppColors.darkMoss : AppColors.mossDark,
      ),
      ServiceBookingStatus.cancelled => ('Cancelled', scheme.onSurfaceVariant),
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final uid = aiUserId(state);
    return Scaffold(
      appBar: AppBar(title: const Text('Services')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: [
          Text('NeighborMart services', style: theme.textTheme.headlineSmall),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Some jobs are easier with a team behind you. These services are provided by NeighborMart itself, here in Lahore — book in a minute, and pay only when the work is done. No online payment, no advance.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          for (final entry in kServicesCatalog) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(_iconFor(entry.icon), color: scheme.primary),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(entry.name, style: theme.textTheme.titleLarge),
                    Text(
                      entry.tagline,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      entry.description,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'HOW IT WORKS',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    for (var i = 0; i < entry.howItWorks.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                entry.howItWorks[i],
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      entry.pricePkr != null
                          ? '${formatRs(entry.pricePkr!)} — ${entry.priceNote}'
                          : entry.priceNote,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => _openBooking(context, entry, uid),
                        child: Text(
                          uid != null ? 'Book this service' : 'Sign in to book',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (uid != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text('My service bookings', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.md),
            if (_bookingsError != null)
              Text(
                _bookingsError!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.error,
                ),
              )
            else if (_mine == null)
              const Text('Loading your bookings…')
            else if (_mine!.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No bookings yet.',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Book Sell It For Me or an inspection and it will show up here — our team confirms every request by phone.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              for (final booking in _mine!) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                booking.serviceName,
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            Builder(
                              builder: (context) {
                                final (label, color) = _statusStyle(
                                  context,
                                  booking.status,
                                );
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: color,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '${booking.preferredDate} · ${_windowLabel(booking.timeWindow)} · ${booking.area}',
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          booking.pricePkr != null
                              ? formatRs(booking.pricePkr!)
                              : '5% only if it sells',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (booking.status ==
                            ServiceBookingStatus.requested) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _cancelling
                                  ? null
                                  : () => _cancel(booking),
                              child: const Text('Cancel'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
          ],
        ],
      ),
    );
  }
}

/// The booking form for one catalog service (web BookingModal
/// parity, as a full screen). Validates with the shared
/// [validateServiceBookingInput] so per-field errors match the
/// service layer exactly.
class BookingFormScreen extends StatefulWidget {
  final ServiceCatalogEntry entry;
  final String uid;
  final ServiceBookingsService? bookingsService;

  const BookingFormScreen({
    super.key,
    required this.entry,
    required this.uid,
    this.bookingsService,
  });

  @override
  State<BookingFormScreen> createState() => _BookingFormScreenState();
}

class _BookingFormScreenState extends State<BookingFormScreen> {
  final _listingRef = TextEditingController();
  final _area = TextEditingController();
  final _phone = TextEditingController();
  final _notes = TextEditingController();
  ServiceTimeWindow _window = ServiceTimeWindow.morning;
  String? _dateStr; // 'yyyy-mm-dd'
  Map<String, String> _errors = const {};
  String? _formError;
  bool _submitting = false;

  ServiceBookingsService get _bookings =>
      widget.bookingsService ?? ServiceBookingsService();

  @override
  void dispose() {
    _listingRef.dispose();
    _area.dispose();
    _phone.dispose();
    _notes.dispose();
    super.dispose();
  }

  String _friendlyDate(String yyyyMmDd) {
    final parsed = DateTime.tryParse(yyyyMmDd);
    if (parsed == null) return yyyyMmDd;
    return '${shortDate(parsed)}, ${parsed.year}';
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (picked == null) return;
    String pad(int n) => n.toString().padLeft(2, '0');
    setState(() {
      _dateStr = '${picked.year}-${pad(picked.month)}-${pad(picked.day)}';
      _errors = {..._errors}..remove('preferredDate');
    });
  }

  Future<void> _submit() async {
    final input = CreateServiceBookingInput(
      serviceId: widget.entry.id,
      listingRef: _listingRef.text.trim(),
      area: _area.text.trim(),
      phone: _phone.text.trim(),
      preferredDate: _dateStr ?? '',
      timeWindow: _window,
      notes: _notes.text.trim(),
    );
    final errors = validateServiceBookingInput(input);
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    setState(() {
      _submitting = true;
      _formError = null;
    });
    try {
      await _bookings.createServiceBooking(widget.uid, input);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Request received'),
          content: Text(
            'Booking requested — the team will call to confirm. '
            '${widget.entry.pricePkr != null ? 'Pay when the service is done — cash or bank transfer. No online payment.' : 'You pay 5% only if your item sells — no sale, no fee.'}',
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
    } on ApiException catch (e) {
      if (mounted) setState(() => _formError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _formError = 'Could not send your booking — please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entry = widget.entry;
    return Scaffold(
      appBar: AppBar(title: const Text('Book a service')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: [
          Text(entry.name, style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.xs),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              entry.pricePkr != null
                  ? 'Pay when the service is done — cash or bank transfer. No online payment. ${entry.priceNote}'
                  : 'You pay 5% only if your item sells. ${entry.priceNote}',
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _listingRef,
            decoration: const InputDecoration(
              labelText: 'Link to the listing (optional)',
              hintText: 'Paste a listing link, or just name the item',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _area,
            decoration: InputDecoration(
              labelText: 'Area',
              hintText: 'e.g. DHA Phase 5, Johar Town, Gulberg',
              errorText: _errors['area'],
            ),
            onChanged: (_) =>
                setState(() => _errors = {..._errors}..remove('area')),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: 'Phone number',
              hintText: '0300 1234567',
              errorText: _errors['phone'],
            ),
            onChanged: (_) =>
                setState(() => _errors = {..._errors}..remove('phone')),
          ),
          const SizedBox(height: AppSpacing.lg),
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Preferred date',
              errorText: _errors['preferredDate'],
            ),
            child: InkWell(
              onTap: _pickDate,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _dateStr == null
                            ? 'Pick the day that suits you'
                            : _friendlyDate(_dateStr!),
                        style: _dateStr == null
                            ? theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              )
                            : theme.textTheme.bodyMedium,
                      ),
                    ),
                    const Icon(Icons.calendar_today_outlined, size: 18),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Preferred time', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final w in ServiceTimeWindow.values)
                ChoiceChip(
                  label: Text(switch (w) {
                    ServiceTimeWindow.morning => 'Morning',
                    ServiceTimeWindow.afternoon => 'Afternoon',
                    ServiceTimeWindow.evening => 'Evening',
                  }),
                  selected: _window == w,
                  onSelected: (_) => setState(() => _window = w),
                ),
            ],
          ),
          if (_errors['timeWindow'] != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              _errors['timeWindow']!,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _notes,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Notes (optional)',
              hintText: 'Anything the team should know — the car\'s model, the house size, access details…',
            ),
          ),
          if (_formError != null) ...[
            const SizedBox(height: AppSpacing.lg),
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
            onPressed: _submitting ? null : _submit,
            child: Text(_submitting ? 'Sending…' : 'Send booking request'),
          ),
          TextButton(
            onPressed: _submitting ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}
