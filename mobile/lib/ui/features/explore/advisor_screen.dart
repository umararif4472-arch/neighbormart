import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/services/ai/advisor_logic.dart';
import '../../../data/services/ai/ai_errors.dart';
import '../../../data/services/ai/ai_service.dart';
import '../../../data/services/ai/listing_query_service.dart';
import '../../../data/services/search_alerts_service.dart';
import '../../../data/services/speech_service.dart';
import '../../../state/app_state.dart';
import '../ai_session.dart';
import 'listing_section_view.dart';

/// Copy, in the user's language — ported verbatim from the web
/// AdvisorPanel's COPY map.
class _Copy {
  final String foundStrong;
  final String foundClose;
  final String noneTitle;
  final String noneBudget;
  final String noneCategory;
  final String noneAvailability;
  final String saveAlert;
  final String savedAlert;
  final String refineHint;
  const _Copy({
    required this.foundStrong,
    required this.foundClose,
    required this.noneTitle,
    required this.noneBudget,
    required this.noneCategory,
    required this.noneAvailability,
    required this.saveAlert,
    required this.savedAlert,
    required this.refineHint,
  });
}

const _kCopy = <AdvisorLanguage, _Copy>{
  AdvisorLanguage.en: _Copy(
    foundStrong: 'Here is what I found for you on NeighborMart:',
    foundClose: 'I could not find an exact match for everything, but these are the closest options within your budget:',
    noneTitle:
        'I searched NeighborMart, but nothing suitable is listed right now.',
    noneBudget: 'Listings like this exist, but they are priced above the budget you gave. Increasing the budget may help.',
    noneCategory: 'Nothing in this category is listed at the moment — listings come and go.',
    noneAvailability:
        'The marketplace is quiet for this right now — listings come and go.',
    saveAlert: 'Save this search as an alert',
    savedAlert: 'Alert saved',
    refineHint: 'Want to change something? Just say it — for example, "10 hazar aur barha doon" or "used bhi chalegi".',
  ),
  AdvisorLanguage.romanUr: _Copy(
    foundStrong: 'NeighborMart par aap ke liye ye options mile hain:',
    foundClose: 'Har cheez ka exact match nahi mila, lekin aap ke budget ke andar ye sab se qareebi options hain:',
    noneTitle: 'Maine NeighborMart par dhoondha, lekin filhal koi munasib cheez listed nahi hai.',
    noneBudget: 'Is qisam ki listings maujood hain, lekin un ki qeemat aap ke budget se zyada hai. Budget barhane se madad mil sakti hai.',
    noneCategory: 'Is category mein filhal kuch listed nahi hai — listings aati jaati rehti hain.',
    noneAvailability: 'Filhal is ke liye marketplace khamosh hai — listings aati jaati rehti hain.',
    saveAlert: 'Ye search alert ke tor par save kar dein',
    savedAlert: 'Alert save ho gaya',
    refineHint: 'Kuch badalna hai? Bas keh dein — masalan, "10 hazar aur barha doon" ya "used bhi chalegi".',
  ),
  AdvisorLanguage.mixed: _Copy(
    foundStrong: 'NeighborMart par aap ke liye ye options mile hain:',
    foundClose:
        'Exact match nahi mila, lekin budget ke andar ye closest options hain:',
    noneTitle: 'Maine NeighborMart search kiya, lekin filhal koi suitable cheez listed nahi hai.',
    noneBudget: 'Aisi listings maujood hain, lekin price aap ke budget se zyada hai. Budget barhane se help ho sakti hai.',
    noneCategory: 'Is category mein filhal kuch listed nahi hai — listings aati jaati rehti hain.',
    noneAvailability: 'Filhal marketplace is ke liye quiet hai — listings aati jaati rehti hain.',
    saveAlert: 'Ye search alert save kar dein',
    savedAlert: 'Alert save ho gaya',
    refineHint: 'Kuch change karna hai? Bas keh dein — "10 hazar aur barha doon" ya "used bhi chalegi".',
  ),
  AdvisorLanguage.ur: _Copy(
    foundStrong: 'نیبرمارٹ پر آپ کے لیے یہ آپشنز ملے ہیں:',
    foundClose: 'ہر چیز کا مکمل میچ نہیں ملا، لیکن آپ کے بجٹ کے اندر یہ قریب ترین آپشنز ہیں:',
    noneTitle: 'میں نے نیبرمارٹ پر تلاش کیا، لیکن فی الحال کوئی مناسب چیز لسٹ نہیں ہے۔',
    noneBudget: 'اس قسم کی لسٹنگز موجود ہیں، لیکن ان کی قیمت آپ کے بجٹ سے زیادہ ہے۔ بجٹ بڑھانے سے مدد مل سکتی ہے۔',
    noneCategory:
        'اس کیٹیگری میں فی الحال کچھ لسٹ نہیں ہے — لسٹنگز آتی جاتی رہتی ہیں۔',
    noneAvailability:
        'فی الحال اس کے لیے مارکیٹ خاموش ہے — لسٹنگز آتی جاتی رہتی ہیں۔',
    saveAlert: 'یہ تلاش الرٹ کے طور پر محفوظ کریں',
    savedAlert: 'الرٹ محفوظ ہو گیا',
    refineHint: 'کچھ بدلنا ہے؟ بس کہہ دیں — مثلاً "دس ہزار اور بڑھا دوں" یا "یوزڈ بھی چلے گی"۔',
  ),
};

/// AI Shopping Assistant (web AdvisorPanel parity). The user speaks
/// or types what they need — Urdu, Roman Urdu, English, or mixed —
/// the AI extracts requirements (one capped call), and real listings
/// are ranked deterministically. Session requirements live in state,
/// so follow-ups ("used bhi chalegi") update the same search. Voice
/// audio is never stored; only the transcript text is used, and it
/// never auto-submits.
class AdvisorScreen extends StatefulWidget {
  final AiService? aiService;
  final SearchAlertsService? alertsService;
  final ListingQueryService? queryService;

  const AdvisorScreen({
    super.key,
    this.aiService,
    this.alertsService,
    this.queryService,
  });

  @override
  State<AdvisorScreen> createState() => _AdvisorScreenState();
}

class _AdvisorScreenState extends State<AdvisorScreen>
    with SingleTickerProviderStateMixin {
  final _text = TextEditingController();
  final _speech = SpeechService();
  AnimationController? _pulse;

  bool _busy = false;
  bool _listening = false;
  bool _urduLocale = true;
  String? _error;
  String? _speechNote;
  AdvisorRequirements? _requirements;
  String? _followUp;
  AdvisorOutcome? _outcome;
  String _lastText = '';
  String _alertState = 'idle'; // idle | saving | saved | error

  AiService get _ai => widget.aiService ?? AiService();
  SearchAlertsService get _alertsApi =>
      widget.alertsService ?? SearchAlertsService();
  ListingQueryService get _queries =>
      widget.queryService ?? ListingQueryService();

  AdvisorLanguage get _language =>
      _requirements?.language ?? AdvisorLanguage.en;
  _Copy get _copy => _kCopy[_language] ?? _kCopy[AdvisorLanguage.en]!;
  bool get _isUrdu => _language == AdvisorLanguage.ur;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _pulse?.dispose();
    _text.dispose();
    _speech.stop();
    super.dispose();
  }

  String? get _uid => mounted ? aiUserId(context.read<AppState>()) : null;

  /// Full turn: AI parse (capped) → deterministic ranking over a
  /// real listing pool.
  Future<void> _ask() async {
    final query = _text.text.trim();
    if (query.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _alertState = 'idle';
    });
    try {
      final parsed = await _ai.parseAdvisorRequest(
        query,
        _requirements,
        userId: _uid,
      );
      if (!mounted) return;
      setState(() {
        _requirements = parsed.requirements;
        _followUp = parsed.followUpQuestion;
        _lastText = query;
      });
      if (parsed.missing == AdvisorMissing.category) {
        setState(() => _outcome = null);
      } else {
        await _runOutcome(parsed.requirements);
      }
    } on AiServiceError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = aiErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runOutcome(AdvisorRequirements req) async {
    final state = context.read<AppState>();
    final pool = await _queries.fetchPage(
      section: req.section,
      pageSize: 100,
      localFallback: state.listings,
    );
    if (!mounted) return;
    setState(() => _outcome = advisorOutcomeForPool(pool, req));
  }

  /// Re-run with edited requirements — no AI call, no quota (chip
  /// removal).
  Future<void> _research(AdvisorRequirements next) async {
    setState(() {
      _requirements = next;
      _busy = true;
      _error = null;
    });
    try {
      await _runOutcome(next);
    } catch (e) {
      if (mounted) setState(() => _error = aiErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Removes ONE understood field and re-runs — no AI call.
  /// (AdvisorRequirements fields are mutable; there is no copyWith.)
  void _clearChip({
    bool category = false,
    bool budget = false,
    bool condition = false,
    bool location = false,
  }) {
    final req = _requirements;
    if (req == null) return;
    if (category) req.category = null;
    if (budget) req.maxBudgetPkr = null;
    if (condition) req.conditionPreference = null;
    if (location) req.locationText = null;
    _research(req);
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      _stopPulse();
      if (mounted) setState(() => _listening = false);
      return;
    }
    setState(() {
      _speechNote = null;
      _listening = true;
    });
    _startPulse();
    final ok = await _speech.initialize(
      onError: (msg) {
        if (mounted) {
          _stopPulse();
          setState(() {
            _speechNote = msg;
            _listening = false;
          });
        }
      },
    );
    if (!ok) {
      _stopPulse();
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
    Future.delayed(const Duration(seconds: 30), () {
      if (mounted && !_speech.isListening) {
        _stopPulse();
        setState(() => _listening = false);
      }
    });
  }

  void _startPulse() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _pulse ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _pulse!.repeat(reverse: true);
  }

  void _stopPulse() {
    _pulse?.stop();
    _pulse?.value = 0;
  }

  Future<void> _saveAlert() async {
    final uid = _uid;
    final req = _requirements;
    if (uid == null || req == null) return;
    setState(() => _alertState = 'saving');
    try {
      await _alertsApi.createSearchAlert(
        uid,
        _lastText.isNotEmpty
            ? _lastText
            : (req.keywords.isNotEmpty
                  ? req.keywords.join(' ')
                  : 'Advisor search'),
        advisorFiltersFromRequirements(req),
      );
      if (mounted) setState(() => _alertState = 'saved');
    } catch (_) {
      if (mounted) setState(() => _alertState = 'error');
    }
  }

  bool get _inputIsUrduScript =>
      _isUrdu || RegExp(r'[\u0600-\u06FF]').hasMatch(_text.text);

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final uid = aiUserId(state);
    final req = _requirements;
    final outcome = _outcome;
    final micIcon = Icon(Icons.mic, size: 20);

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Shopping Assistant'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.lg),
            child: Chip(
              label: const Text('Advisor'),
              backgroundColor: scheme.primary,
              labelStyle: TextStyle(
                color: scheme.onPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: isDark ? scheme.surfaceContainerHighest : AppColors.cream,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.3),
                width: 2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Tell me your budget and what you need — in Urdu, Roman Urdu, or English — and I will find the best matches on NeighborMart.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Directionality(
                  textDirection: _inputIsUrduScript
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  child: TextField(
                    controller: _text,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      hintText: 'Try: Mera budget 1.3 lakh hai, mujhe rozana chalane ke liye achi average wali bike chahiye',
                    ),
                  ),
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
                SizedBox(
                  height: 46,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _toggleMic,
                    style: FilledButton.styleFrom(
                      backgroundColor: _listening
                          ? const Color(0xFFB3261E)
                          : scheme.primary,
                      foregroundColor: Colors.white,
                    ),
                    icon: _pulse == null
                        ? micIcon
                        : AnimatedBuilder(
                            animation: _pulse!,
                            builder: (_, _) => Opacity(
                              opacity: _listening
                                  ? 0.45 + 0.55 * _pulse!.value
                                  : 1,
                              child: micIcon,
                            ),
                          ),
                    label: Text(
                      _listening
                          ? 'Listening… tap again to stop'
                          : 'Ask AI to Find Something',
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  height: 46,
                  child: FilledButton(
                    onPressed: _busy ? null : _ask,
                    child: Text(_busy ? 'Thinking…' : 'Find for me'),
                  ),
                ),
                if (_listening) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                          color: Color(0xFFB3261E),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Recording… speak now. Your words appear above — check them, then tap "Find for me".',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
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
                if (_busy) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'The advisor is thinking and checking real listings…',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          if (_followUp != null && !_busy) ...[
            const SizedBox(height: AppSpacing.lg),
            Directionality(
              textDirection: _isUrdu ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _followUp!,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Answer in the box above — I remember everything you already told me.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (req != null &&
              (req.category != null ||
                  req.maxBudgetPkr != null ||
                  req.purpose.isNotEmpty)) ...[
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Understood:',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (req.category != null)
                  InputChip(
                    label: Text(req.category!),
                    onDeleted: () => _clearChip(category: true),
                  ),
                if (req.maxBudgetPkr != null)
                  InputChip(
                    label: Text('Budget up to ${formatRs(req.maxBudgetPkr!)}'),
                    onDeleted: () => _clearChip(budget: true),
                  ),
                if (req.conditionPreference != null)
                  InputChip(
                    label: Text('Condition: ${req.conditionPreference}'),
                    onDeleted: () => _clearChip(condition: true),
                  ),
                if (req.locationText != null)
                  InputChip(
                    label: Text(req.locationText!),
                    onDeleted: () => _clearChip(location: true),
                  ),
                if (req.purpose.isNotEmpty)
                  Chip(label: Text('For: ${req.purpose}')),
              ],
            ),
          ],
          if (outcome != null && !_busy) ...[
            const SizedBox(height: AppSpacing.lg),
            if (outcome.scenario == AdvisorScenario.c)
              _noneCard(context, uid)
            else
              _results(context, state, outcome),
          ],
        ],
      ),
    );
  }

  Widget _noneCard(BuildContext context, String? uid) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final outcome = _outcome!;
    final limiting = switch (outcome.limitingFactor) {
      AdvisorLimitingFactor.budget => _copy.noneBudget,
      AdvisorLimitingFactor.category => _copy.noneCategory,
      _ => _copy.noneAvailability,
    };
    return Directionality(
      textDirection: _isUrdu ? TextDirection.rtl : TextDirection.ltr,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_copy.noneTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.sm),
              Text(limiting, style: theme.textTheme.bodyMedium),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'I will not recommend something unsuitable just to give an answer.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              if (uid != null)
                OutlinedButton(
                  onPressed: (_alertState == 'saving' || _alertState == 'saved')
                      ? null
                      : _saveAlert,
                  child: Text(
                    _alertState == 'saved' ? _copy.savedAlert : _copy.saveAlert,
                  ),
                )
              else
                Text(
                  'Sign in to save an alert',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (_alertState == 'error') ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Could not save the alert — please try again.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _results(
    BuildContext context,
    AppState state,
    AdvisorOutcome outcome,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Directionality(
          textDirection: _isUrdu ? TextDirection.rtl : TextDirection.ltr,
          child: Text(
            outcome.scenario == AdvisorScenario.a
                ? _copy.foundStrong
                : _copy.foundClose,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (outcome.scenario == AdvisorScenario.b &&
            outcome.compromises.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Directionality(
            textDirection: _isUrdu ? TextDirection.rtl : TextDirection.ltr,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final note in outcome.compromises)
                    Text('• $note', style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        for (var i = 0; i < outcome.recommendations.length; i++) ...[
          Row(
            children: [
              if (i == 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Best match',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: scheme.onPrimary,
                    ),
                  ),
                ),
              if (i == 0) const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${outcome.recommendations[i].matchLabel} · ${outcome.recommendations[i].matchPercent}%',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ListingCard(
            listing: outcome.recommendations[i].listing,
            state: state,
          ),
          for (final reason in outcome.recommendations[i].reasons)
            Padding(
              padding: const EdgeInsets.only(left: AppSpacing.xs, bottom: 2),
              child: Text('• $reason', style: theme.textTheme.bodySmall),
            ),
          const SizedBox(height: AppSpacing.md),
        ],
        Directionality(
          textDirection: _isUrdu ? TextDirection.rtl : TextDirection.ltr,
          child: Text(_copy.refineHint, style: theme.textTheme.bodySmall),
        ),
      ],
    );
  }
}
