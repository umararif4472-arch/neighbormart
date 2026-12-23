import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../../../data/models/borrow_request.dart';
import '../../../data/models/terms.dart';

/// Shared Terms & Requirements UI (v1): the owner's compulsory
/// requirements section on borrow/rent post flows, the borrower/
/// renter agreement sheet shown before a request is sent, and the
/// accepted-terms card on the owner request view. One wording source
/// so posting, agreeing and approving all say the same thing.
///
/// No CNIC/licence images are collected anywhere here — documents
/// are checked physically at pickup.

const String kPlatformNotResponsible =
    'NeighborMart is only a platform connecting the owner and the '
    'borrower/renter. NeighborMart is not responsible for any loss, '
    'damage, fraud or dispute — verify everything yourself before '
    'handover and payment.';

const String kOwnerAcknowledgement =
    'I will physically verify every ticked requirement before '
    'handover, and I am responsible for this handover. I understand '
    'NeighborMart is only a platform and is not responsible for any '
    'loss, damage, fraud or dispute.';

/// Human checklist labels for the ticked requirements, in a stable
/// order. The cash deposit carries its amount.
List<String> requirementLabels(ListingRequirements r) => [
  if (r.cnicCopy) 'CNIC copy (photocopy)',
  if (r.originalCnic) 'Original CNIC — shown at pickup',
  if (r.drivingLicence) 'Valid driving licence — original, shown at pickup',
  if (r.securityCheque) 'Security cheque',
  if (r.hasSecurityDeposit)
    'Cash security deposit: ${formatRs(r.securityDeposit)} '
        '(refundable on return)',
  if (r.utilityBill) 'Latest utility bill (address proof)',
  if (r.guarantor) 'Guarantor',
];

String _dateLabel(DateTime d) => '${shortDate(d)} ${d.year}';

/// 'Dec 23 2026, 20:41' from a stored ISO [termsAcceptedAt].
String termsAcceptedAtLabel(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${_dateLabel(d)}, $hh:$mm';
}

/// Read-only checklist of ticked requirements (detail screens,
/// borrower sheet, owner request view).
class RequirementsChecklist extends StatelessWidget {
  final ListingRequirements requirements;
  const RequirementsChecklist({super.key, required this.requirements});

  @override
  Widget build(BuildContext context) {
    final labels = requirementLabels(requirements);
    if (labels.isEmpty) return const Text('No requirements set.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final label in labels)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 18,
                  color: Theme.of(context).colorScheme.secondary,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(label)),
              ],
            ),
          ),
      ],
    );
  }
}

/// The compulsory owner section on borrow/rent post flows. CNIC copy
/// + original CNIC are locked on; the driving licence row appears
/// locked for self-drive vehicles. The acknowledgement checkbox is
/// required — the parent blocks publishing until it is ticked.
class OwnerRequirementsSection extends StatefulWidget {
  final ListingRequirements value;
  final ValueChanged<ListingRequirements> onChanged;
  final bool acknowledged;
  final ValueChanged<bool> onAcknowledgedChanged;

  /// Show the locked driving-licence row (self-drive vehicle rent).
  final bool showDrivingLicence;

  /// Show the cash-deposit amount field. The items wizard already
  /// has a Deposit field, so it hides this and passes [depositNote]
  /// pointing at that field instead of asking twice.
  final bool showSecurityDepositAmount;
  final String? depositNote;

  /// Inline error under the acknowledgement after a blocked publish.
  final bool acknowledgementError;

  const OwnerRequirementsSection({
    super.key,
    required this.value,
    required this.onChanged,
    required this.acknowledged,
    required this.onAcknowledgedChanged,
    this.showDrivingLicence = false,
    this.showSecurityDepositAmount = true,
    this.depositNote,
    this.acknowledgementError = false,
  });

  @override
  State<OwnerRequirementsSection> createState() =>
      _OwnerRequirementsSectionState();
}

class _OwnerRequirementsSectionState extends State<OwnerRequirementsSection> {
  late final TextEditingController _depositCtrl;

  @override
  void initState() {
    super.initState();
    _depositCtrl = TextEditingController(
      text: widget.value.securityDeposit > 0
          ? '${widget.value.securityDeposit}'
          : '',
    );
  }

  @override
  void didUpdateWidget(OwnerRequirementsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final typed = int.tryParse(_depositCtrl.text.replaceAll(',', '').trim());
    if ((typed ?? 0) != widget.value.securityDeposit) {
      _depositCtrl.text = widget.value.securityDeposit > 0
          ? '${widget.value.securityDeposit}'
          : '';
    }
  }

  @override
  void dispose() {
    _depositCtrl.dispose();
    super.dispose();
  }

  Widget _lockedRow(String title, String subtitle) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    dense: true,
    value: true,
    onChanged: null, // locked compulsory
    title: Text(title),
    subtitle: Text(subtitle),
  );

  Widget _optionalRow(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    dense: true,
    value: value,
    onChanged: (v) => onChanged(v ?? false),
    title: Text(title),
    subtitle: Text(subtitle),
  );

  @override
  Widget build(BuildContext context) {
    final r = widget.value;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Requirements at pickup (compulsory)',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Every borrow/rent listing must have requirements. The '
              'borrower/renter sees this checklist and must agree to '
              'it before sending a request. Documents are checked in '
              'person at pickup — never upload CNIC or licence '
              'images in the app.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            _lockedRow(
              'CNIC copy (photocopy)',
              'Compulsory — cannot be removed',
            ),
            _lockedRow(
              'Original CNIC shown at pickup',
              'Compulsory — cannot be removed',
            ),
            if (widget.showDrivingLicence)
              _lockedRow(
                'Valid driving licence (original)',
                'Compulsory for self-drive vehicles — cannot be removed',
              ),
            const Divider(),
            Text(
              'Optional — tick what you also require:',
              style: theme.textTheme.titleSmall,
            ),
            _optionalRow(
              'Security cheque',
              'A signed security cheque held until return',
              r.securityCheque,
              (v) => widget.onChanged(r.copyWith(securityCheque: v)),
            ),
            if (widget.showSecurityDepositAmount) ...[
              const SizedBox(height: 4),
              TextFormField(
                controller: _depositCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Cash security deposit (Rs) — optional',
                  hintText: 'e.g. 10000 · blank = no cash deposit',
                  helperText:
                      'Refundable on return. This amount is '
                      'shown to the borrower before they agree.',
                ),
                onChanged: (v) {
                  final amount =
                      int.tryParse(v.replaceAll(',', '').trim()) ?? 0;
                  widget.onChanged(
                    r.copyWith(securityDeposit: amount < 0 ? 0 : amount),
                  );
                },
              ),
              const SizedBox(height: 4),
            ] else if (widget.depositNote != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(widget.depositNote!),
              ),
            _optionalRow(
              'Latest utility bill',
              'For address proof',
              r.utilityBill,
              (v) => widget.onChanged(r.copyWith(utilityBill: v)),
            ),
            _optionalRow(
              'Guarantor',
              'Guarantor details will be taken at pickup',
              r.guarantor,
              (v) => widget.onChanged(r.copyWith(guarantor: v)),
            ),
            const Divider(),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: widget.acknowledged,
              onChanged: (v) => widget.onAcknowledgedChanged(v ?? false),
              title: const Text(kOwnerAcknowledgement),
            ),
            if (widget.acknowledgementError && !widget.acknowledged)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Please tick the acknowledgement above to publish.',
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Borrower/renter responsibilities shown in the agreement sheet.
/// Vehicle rentals add fuel / challan / licensed-driver / no
/// sub-rent lines.
List<String> borrowerResponsibilities({
  required bool isVehicle,
  required bool selfDriveVehicle,
}) => [
  'Return it on time, in the same condition you received it.',
  'You are responsible for any damage or loss while it is with you, '
      'and for late return.',
  'Take clear condition photos at pickup and at return'
      '${isVehicle ? ', and photograph/note the meter reading' : ''} — '
      'they settle any disagreement about condition.',
  'Do not lend, sub-rent or hand it to anyone else without the '
      'owner’s permission.',
  if (isVehicle) ...[
    'Fuel: you pay for the fuel you use and return the vehicle with '
        'at least the same fuel level, unless the owner agrees '
        'otherwise.',
    'All traffic challans/fines during your rental are yours to pay.',
    if (selfDriveVehicle)
      'Only a licensed driver may drive — the licence shown at '
          'pickup must belong to the driver.'
    else
      'Only the owner-provided driver may drive — do not drive it '
          'yourself.',
    'Never sub-rent the vehicle or hand it to another driver.',
  ],
];

/// The pre-send agreement sheet for borrow/rent requests. Returns
/// true only when the borrower/renter ticked "I agree" and confirmed;
/// the caller then sends the request with termsAccepted: true, which
/// freezes the same values into the request's termsSnapshot.
Future<bool> showBorrowerTermsSheet(
  BuildContext context, {
  required String title,
  required ListingRequirements requirements,
  required int priceTotal,
  required int deposit,
  required DateTime pickupAt,
  required DateTime returnBy,
  bool isVehicle = false,
  bool selfDriveVehicle = false,
}) async {
  final agreed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _BorrowerTermsSheet(
      title: title,
      requirements: requirements,
      priceTotal: priceTotal,
      deposit: deposit,
      pickupAt: pickupAt,
      returnBy: returnBy,
      isVehicle: isVehicle,
      selfDriveVehicle: selfDriveVehicle,
    ),
  );
  return agreed ?? false;
}

class _BorrowerTermsSheet extends StatefulWidget {
  final String title;
  final ListingRequirements requirements;
  final int priceTotal;
  final int deposit;
  final DateTime pickupAt;
  final DateTime returnBy;
  final bool isVehicle;
  final bool selfDriveVehicle;
  const _BorrowerTermsSheet({
    required this.title,
    required this.requirements,
    required this.priceTotal,
    required this.deposit,
    required this.pickupAt,
    required this.returnBy,
    required this.isVehicle,
    required this.selfDriveVehicle,
  });

  @override
  State<_BorrowerTermsSheet> createState() => _BorrowerTermsSheetState();
}

class _BorrowerTermsSheetState extends State<_BorrowerTermsSheet> {
  bool _agreed = false;

  Widget _summaryRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxHeight = MediaQuery.of(context).size.height * 0.92;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            16 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Terms & requirements', style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(widget.title, style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _summaryRow('Pickup', _dateLabel(widget.pickupAt)),
                      _summaryRow('Return by', _dateLabel(widget.returnBy)),
                      _summaryRow(
                        'Total price',
                        widget.priceTotal <= 0
                            ? 'Free'
                            : formatRs(widget.priceTotal),
                      ),
                      _summaryRow(
                        'Cash deposit',
                        widget.deposit <= 0
                            ? 'None'
                            : '${formatRs(widget.deposit)} at pickup '
                                  '(refundable on return)',
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Owner’s requirements — bring/provide at pickup:',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      RequirementsChecklist(requirements: widget.requirements),
                      const SizedBox(height: 4),
                      Text(
                        'Documents are checked in person at pickup. '
                        'Do not send CNIC or licence images in chat.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Your responsibilities:',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      for (final line in borrowerResponsibilities(
                        isVehicle: widget.isVehicle,
                        selfDriveVehicle: widget.selfDriveVehicle,
                      ))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('•  '),
                              Expanded(child: Text(line)),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(kPlatformNotResponsible),
                      ),
                    ],
                  ),
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _agreed,
                onChanged: (v) => setState(() => _agreed = v ?? false),
                title: const Text(
                  'I have read and agree to these terms and the '
                  'owner’s requirements. I will bring/provide every '
                  'ticked requirement at pickup.',
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: _agreed
                          ? () => Navigator.of(context).pop(true)
                          : null,
                      child: const Text('Agree & send request'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Accepted-terms block on a request card. Owners ([isLending]) also
/// get the verify-before-handover warning; a legacy borrow/rent
/// request with no recorded acceptance says so plainly instead of
/// pretending terms were agreed.
class RequestTermsCard extends StatelessWidget {
  final BorrowRequest request;
  final bool isLending;
  const RequestTermsCard({
    super.key,
    required this.request,
    required this.isLending,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snapshot = request.termsSnapshot;
    final acceptedAt = request.termsAcceptedAt;
    if (snapshot == null || acceptedAt == null) {
      if (!isLending) return const SizedBox.shrink();
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 18),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'No terms acceptance recorded for this request '
                '(sent before Terms & Requirements). Still verify '
                'CNIC copy + original CNIC physically before '
                'handover.',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.colorScheme.secondary.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.verified_outlined,
                size: 18,
                color: theme.colorScheme.secondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Terms accepted · ${termsAcceptedAtLabel(acceptedAt)}'
                  '${request.termsVersion != null ? ' · v${request.termsVersion}' : ''}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          RequirementsChecklist(requirements: snapshot.requirements),
          const SizedBox(height: 2),
          Text(
            'Total ${snapshot.priceTotal <= 0 ? 'Free' : formatRs(snapshot.priceTotal)}'
            ' · Deposit ${snapshot.deposit <= 0 ? 'None' : formatRs(snapshot.deposit)}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          if (isLending) ...[
            const SizedBox(height: 6),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber, size: 18),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Before handover, physically verify every ticked '
                    'requirement above. Do not hand over if anything '
                    'is missing — you are responsible for this '
                    'handover; NeighborMart is only the platform.',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
