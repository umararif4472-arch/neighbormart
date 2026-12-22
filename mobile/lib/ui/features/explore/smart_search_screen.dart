import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/listing.dart';
import '../../../data/models/search_alert.dart';
import '../../../data/services/ai/ai_errors.dart';
import '../../../data/services/ai/ai_filters.dart';
import '../../../data/services/ai/ai_service.dart';
import '../../../data/services/ai/listing_query_service.dart';
import '../../../data/services/ai/smart_search_logic.dart';
import '../../../data/services/search_alerts_service.dart';
import '../../../data/services/speech_service.dart';
import '../../../state/app_state.dart';
import '../ai_session.dart';
import 'listing_section_view.dart';

/// Smart Search (web SmartSearchBar parity): describe what you need
/// in plain words or by voice — the AI parses it into filters, then
/// the deterministic relaxation + fuzzy pipeline finds matches.
/// Signed-in users can save a search as an alert (stored only — no
/// notifications are sent) and re-run saved alerts without an AI call.
class SmartSearchScreen extends StatefulWidget {
  final AiService? aiService;
  final SearchAlertsService? alertsService;
  final ListingQueryService? queryService;

  const SmartSearchScreen({
    super.key,
    this.aiService,
    this.alertsService,
    this.queryService,
  });

  @override
  State<SmartSearchScreen> createState() => _SmartSearchScreenState();
}

class _Outcome {
  final String text;
  final AiSearchFilters filters;
  final SmartSearchResult result;
  const _Outcome(this.text, this.filters, this.result);
}

class _SmartSearchScreenState extends State<SmartSearchScreen> {
  final _text = TextEditingController();
  final _speech = SpeechService();
  bool _busy = false;
  bool _listening = false;
  bool _urduLocale = true;
  String? _error;
  String? _speechNote;
  _Outcome? _outcome;
  List<SearchAlert> _alerts = const [];
  bool _alertSaved = false;
  bool _savingAlert = false;

  AiService get _ai => widget.aiService ?? AiService();
  SearchAlertsService get _alertsApi =>
      widget.alertsService ?? SearchAlertsService();
  ListingQueryService get _queries =>
      widget.queryService ?? ListingQueryService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAlerts());
  }

  @override
  void dispose() {
    _text.dispose();
    _speech.stop();
    super.dispose();
  }

  String? get _uid {
    if (!mounted) return null;
    return aiUserId(context.read<AppState>());
  }

  Future<void> _loadAlerts() async {
    final uid = _uid;
    if (uid == null) {
      if (mounted) setState(() => _alerts = const []);
      return;
    }
    try {
      final mine = await _alertsApi.getSearchAlerts(uid);
      if (mounted) setState(() => _alerts = mine);
    } catch (_) {
      // Quiet: alerts are a convenience, never block search on them.
      if (mounted) setState(() => _alerts = const []);
    }
  }

  Future<SmartSearchResult> _execute(AiSearchFilters filters) {
    final state = context.read<AppState>();
    return runSmartSearch(
      filters,
      fetchPage:
          ({
            ListingSection? section,
            ListingType? dealType,
            required int pageSize,
          }) => _queries.fetchPage(
            section: section,
            dealType: dealType,
            pageSize: pageSize,
            localFallback: state.listings,
          ),
    );
  }

  Future<void> _search() async {
    final text = _text.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _alertSaved = false;
    });
    try {
      final filters = await _ai.parseSearchRequest(text, userId: _uid);
      final result = await _execute(filters);
      if (!mounted) return;
      setState(() => _outcome = _Outcome(text, filters, result));
    } on AiServiceError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = aiErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Re-run with stored filters — no AI call (saved-alert re-runs).
  Future<void> _rerun(String text, AiSearchFilters filters) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _alertSaved = false;
    });
    try {
      final result = await _execute(filters);
      if (!mounted) return;
      setState(() => _outcome = _Outcome(text, filters, result));
    } catch (e) {
      if (mounted) setState(() => _error = aiErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    setState(() {
      _speechNote = null;
      _listening = true;
    });
    final ok = await _speech.initialize(
      onError: (msg) {
        if (mounted) {
          setState(() {
            _speechNote = msg;
            _listening = false;
          });
        }
      },
    );
    if (!ok) {
      if (mounted) setState(() => _listening = false);
      return;
    }
    await _speech.start(
      localeId: _urduLocale ? 'ur_PK' : 'en_PK',
      onResult: (words) {
        if (!mounted) return;
        _text.value = TextEditingValue(
          text: words,
          selection: TextSelection.collapsed(offset: words.length),
        );
      },
    );
    // The recognizer stops on its own after a pause; reflect that.
    Future.delayed(const Duration(seconds: 30), () {
      if (mounted && !_speech.isListening) setState(() => _listening = false);
    });
  }

  Future<void> _saveAlert() async {
    final uid = _uid;
    final outcome = _outcome;
    if (uid == null || outcome == null || _savingAlert || _alertSaved) return;
    setState(() => _savingAlert = true);
    try {
      await _alertsApi.createSearchAlert(uid, outcome.text, outcome.filters);
      if (!mounted) return;
      setState(() => _alertSaved = true);
      await _loadAlerts();
    } catch (e) {
      if (mounted) setState(() => _error = aiErrorText(e));
    } finally {
      if (mounted) setState(() => _savingAlert = false);
    }
  }

  Future<void> _deleteAlert(SearchAlert alert) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      await _alertsApi.deleteSearchAlert(alert.id, uid);
      if (mounted) {
        setState(
          () => _alerts = _alerts.where((a) => a.id != alert.id).toList(),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = aiErrorText(e));
    }
  }

  String _filterSummary(AiSearchFilters f) {
    final parts = <String>[
      if (f.section != null) kSectionLabel[f.section] ?? f.section!.name,
      if (f.category != null && f.category!.isNotEmpty) f.category!,
      if (f.dealType != null)
        switch (f.dealType!) {
          ListingType.borrow => 'Borrow (free)',
          ListingType.rent => 'Rent',
          ListingType.sell => 'Buy',
          ListingType.purchase => 'Purchase (showroom buys yours)',
        },
      if (f.maxBudgetPkr != null) 'Under ${formatRs(f.maxBudgetPkr!)}',
      if (f.keywords.isNotEmpty) f.keywords.join(' '),
    ];
    return parts.isEmpty ? 'No specific filters' : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final uid = aiUserId(state);
    final outcome = _outcome;
    return Scaffold(
      appBar: AppBar(title: const Text('Smart Search')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: [
          Row(
            children: [
              Text('Smart search', style: theme.textTheme.titleLarge),
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'AI',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Describe what you need — we will work out the filters.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _text,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      hintText: 'Try: I need a drill to borrow under Rs 2,000',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _text.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close),
                              tooltip: 'Clear',
                              onPressed: () => setState(_text.clear),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('Urdu'),
                        selected: _urduLocale,
                        onSelected: (_) => setState(() => _urduLocale = true),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      ChoiceChip(
                        label: const Text('English'),
                        selected: !_urduLocale,
                        onSelected: (_) => setState(() => _urduLocale = false),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      IconButton.filledTonal(
                        tooltip: _listening
                            ? 'Listening — tap to stop'
                            : 'Search by voice',
                        onPressed: _busy ? null : _toggleMic,
                        icon: Icon(_listening ? Icons.mic : Icons.mic_none),
                        color: _listening ? scheme.error : null,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: FilledButton(
                          onPressed: _busy ? null : _search,
                          child: Text(_busy ? 'Searching…' : 'Search'),
                        ),
                      ),
                    ],
                  ),
                  if (_listening) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Listening… say what you are looking for.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (_busy) ...[
                    const SizedBox(height: AppSpacing.md),
                    const Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: AppSpacing.sm),
                        Text('Understanding your request…'),
                      ],
                    ),
                  ],
                  if (_speechNote != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(_speechNote!, style: theme.textTheme.bodySmall),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      _error!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (outcome != null) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Showing: ${_filterSummary(outcome.filters)}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final note in outcome.result.relaxedNotes)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(note, style: theme.textTheme.bodySmall),
                    ),
                  ],
                ),
              ),
            if (outcome.result.usedFuzzy)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'No exact matches — showing closest matches instead.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            if (outcome.result.listings.isEmpty) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Nothing matched this search.',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Try different words, or save this search as an alert and check back — listings come and go.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (uid != null)
                        OutlinedButton.icon(
                          onPressed: (_savingAlert || _alertSaved)
                              ? null
                              : _saveAlert,
                          icon: Icon(
                            _alertSaved
                                ? Icons.check
                                : Icons.notifications_none,
                            size: 18,
                          ),
                          label: Text(
                            _alertSaved
                                ? 'Alert saved'
                                : 'Save this search as an alert',
                          ),
                        )
                      else
                        Text(
                          'Sign in to save an alert',
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ),
            ] else ...[
              Text(
                '${outcome.result.listings.length} result${outcome.result.listings.length == 1 ? '' : 's'} for “${outcome.text}”',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              for (final listing in outcome.result.listings)
                ListingCard(listing: listing, state: state),
            ],
          ],
          if (uid != null && _alerts.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xl),
            Text(
              'YOUR SAVED ALERTS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final alert in _alerts)
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              alert.text,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              _filterSummary(alert.filters),
                              style: theme.textTheme.bodySmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _rerun(alert.text, alert.filters),
                        child: const Text('Search again'),
                      ),
                      IconButton(
                        tooltip: 'Delete saved alert',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => _deleteAlert(alert),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Saved alerts are kept here so you can search again later — we do not send notifications for them.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
