/// Round 4 client notes pure-Dart helpers.
///
/// Covers the pure-Dart calculations required by the Round 4 client notes:
/// invoice discount allocation (Round 4 #9), return refund proration (Round 4 #9),
/// physical Set disassembly cost allocation (Round 4 #4), Set block rules,
/// set disassembly POS shortage hints, overdue installments (Round 4 #3),
/// the invoice customer balance display (Round 4 #3), oldest-first customer &
/// supplier payment allocation (Round 4 #10), collection receipts (#11), and
/// owner-personal payment source / journals / reimbursements (Round 4 #12).
library;

import 'accounting/accounting_journal_spec.dart';
import 'phase2_rules.dart';

/// Validates a non-negative integer.
int _checkNonNegative(int value, String name) {
  if (value < 0) {
    throw ArgumentError('$name cannot be negative.');
  }
  return value;
}

/// Input for one invoice line's net after its own line discount.
class InvoiceDiscountLineNetInput {
  final String lineId;
  final int lineNetPiasters;

  const InvoiceDiscountLineNetInput({
    required this.lineId,
    required this.lineNetPiasters,
  });
}

/// Result of allocating the invoice-level discount across lines.
class InvoiceDiscountLineAllocation {
  final String lineId;
  final int allocatedInvoiceDiscountPiasters;
  final int refundableLineNetPiasters;

  const InvoiceDiscountLineAllocation({
    required this.lineId,
    required this.allocatedInvoiceDiscountPiasters,
    required this.refundableLineNetPiasters,
  });
}

/// Round 4 #9: Allocates the invoice-level discount proportionally to each
/// line's net after its line discount; any rounding remainder goes to the
/// largest line so the allocations sum exactly to the invoice discount.
List<InvoiceDiscountLineAllocation> allocateInvoiceDiscountAcrossLines({
  required int invoiceDiscountPiasters,
  required List<InvoiceDiscountLineNetInput> lines,
}) {
  final discount = _checkNonNegative(invoiceDiscountPiasters, 'invoiceDiscountPiasters');
  if (lines.isEmpty) {
    if (discount != 0) {
      throw ArgumentError('Invoice discount cannot be set without lines.');
    }
    return const [];
  }
  var sumNet = 0;
  for (final line in lines) {
    final net = _checkNonNegative(line.lineNetPiasters, 'lineNetPiasters');
    sumNet += net;
  }
  if (discount > sumNet) {
    throw ArgumentError('Invoice discount cannot exceed the goods net subtotal.');
  }

  var allocated = 0;
  var largestIdx = 0;
  final shares = <int>[];
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].lineNetPiasters > lines[largestIdx].lineNetPiasters) {
      largestIdx = i;
    }
    final share = (discount * lines[i].lineNetPiasters) ~/ sumNet;
    shares.add(share);
    allocated += share;
  }
  shares[largestIdx] += discount - allocated;

  return [
    for (var i = 0; i < lines.length; i++)
      InvoiceDiscountLineAllocation(
        lineId: lines[i].lineId,
        allocatedInvoiceDiscountPiasters: shares[i],
        refundableLineNetPiasters: lines[i].lineNetPiasters - shares[i],
      ),
  ];
}

/// Round 4 #9: Cumulative refundable net for the first `qtyThousandths` of a
/// line with `soldQtyThousandths` units. The last unit/return takes the
/// remainder so all partial returns sum exactly to the refundable line net.
int cumulativeLineReturnRefund(
  int refundableLineNetPiasters,
  int qtyThousandths,
  int soldQtyThousandths,
) {
  final total = _checkNonNegative(refundableLineNetPiasters, 'refundableLineNetPiasters');
  if (qtyThousandths <= 0) {
    return 0;
  }
  if (qtyThousandths >= soldQtyThousandths) {
    return total;
  }
  return (total * qtyThousandths) ~/ soldQtyThousandths;
}

/// Round 4 #9: Refund for the increment of returned units given the already
/// returned quantity.
int lineReturnRefundForIncrement({
  required int refundableLineNetPiasters,
  required int soldQtyThousandths,
  required int alreadyReturnedQtyThousandths,
  required int returningQtyThousandths,
}) {
  final after = cumulativeLineReturnRefund(
    refundableLineNetPiasters,
    alreadyReturnedQtyThousandths + returningQtyThousandths,
    soldQtyThousandths,
  );
  final before = cumulativeLineReturnRefund(
    refundableLineNetPiasters,
    alreadyReturnedQtyThousandths,
    soldQtyThousandths,
  );
  return after - before;
}

/// Input for one recipe component of a Set disassembly.
class SetDisassemblyComponentInput {
  final String productId;
  final int qtyThousandths;
  final int standaloneUnitPricePiasters;

  const SetDisassemblyComponentInput({
    required this.productId,
    required this.qtyThousandths,
    required this.standaloneUnitPricePiasters,
  });
}

/// Allocation result for one Set disassembly component.
class SetDisassemblyComponentAllocation {
  final String productId;
  final int allocatedCostPiasters;
  final int allocatedUnitCostPiasters;

  const SetDisassemblyComponentAllocation({
    required this.productId,
    required this.allocatedCostPiasters,
    required this.allocatedUnitCostPiasters,
  });
}

/// Round 4 #4: Splits a Set's total cost across its recipe components in
/// proportion to the components' standalone totals (`qty × standalone
/// price`), remainder to the largest component.
List<SetDisassemblyComponentAllocation> allocateSetDisassemblyCosts({
  required int setTotalCostPiasters,
  required List<SetDisassemblyComponentInput> components,
}) {
  final total = _checkNonNegative(setTotalCostPiasters, 'setTotalCostPiasters');
  if (components.isEmpty) {
    throw ArgumentError('At least one Set component is required.');
  }
  final standaloneTotals = <int>[];
  for (final component in components) {
    if (component.qtyThousandths <= 0) {
      throw ArgumentError('Component quantity must be positive.');
    }
    final unit = _checkNonNegative(
      component.standaloneUnitPricePiasters,
      'standaloneUnitPricePiasters',
    );
    standaloneTotals.add(roundHalfUpThousandths(component.qtyThousandths, unit));
  }
  final sum = standaloneTotals.fold(0, (a, b) => a + b);
  if (sum <= 0) {
    throw ArgumentError('Set component standalone total must be positive.');
  }

  var allocated = 0;
  var largestIdx = 0;
  final shares = <int>[];
  for (var i = 0; i < components.length; i++) {
    if (standaloneTotals[i] > standaloneTotals[largestIdx]) {
      largestIdx = i;
    }
    final share = (total * standaloneTotals[i]) ~/ sum;
    shares.add(share);
    allocated += share;
  }
  shares[largestIdx] += total - allocated;

  return [
    for (var i = 0; i < components.length; i++)
      SetDisassemblyComponentAllocation(
        productId: components[i].productId,
        allocatedCostPiasters: shares[i],
        allocatedUnitCostPiasters: (shares[i] * 2000 + components[i].qtyThousandths) ~/ (2 * components[i].qtyThousandths),
      ),
  ];
}

/// Round 4 #4 block rules for Set conversions.
enum SetConversionBlock { allowed, missingRecipe, blockedSetStock, blockedComponentShort }

/// A recipe line of an assembly (components -> Set).
class SetAssemblyRecipeLine {
  final String productId;
  final int qtyThousandths;

  const SetAssemblyRecipeLine({
    required this.productId,
    required this.qtyThousandths,
  });
}

/// Disassembly is blocked when the Set has no defined recipe or when local
/// Set stock is `<= 0`; assembly is blocked when any recipe component is short.
SetConversionBlock evaluateSetDisassembly({
  required int setStockQtyThousandths,
  required bool hasDefinedRecipe,
}) {
  if (!hasDefinedRecipe) {
    return SetConversionBlock.missingRecipe;
  }
  if (setStockQtyThousandths <= 0) {
    return SetConversionBlock.blockedSetStock;
  }
  return SetConversionBlock.allowed;
}

SetConversionBlock evaluateSetAssembly({
  required Map<String, int> availableQtyByProductId,
  required List<SetAssemblyRecipeLine> recipe,
}) {
  for (final line in recipe) {
    final available = availableQtyByProductId[line.productId] ?? 0;
    if (available < line.qtyThousandths) {
      return SetConversionBlock.blockedComponentShort;
    }
  }
  return SetConversionBlock.allowed;
}

/// Round 4 #4 POS hint: when requested qty exceeds available, the hint is
/// "Available [n], a set can be disassembled".
String? setDisassemblyShortageHint({
  required int availableQtyThousandths,
  required int requestedQtyThousandths,
}) {
  if (requestedQtyThousandths > availableQtyThousandths) {
    final availableUnits = availableQtyThousandths ~/ 1000;
    return 'Available $availableUnits, a set can be disassembled';
  }
  return null;
}

/// Input for an installment used by the overdue installments line.
class OverdueInstallmentInput {
  final String id;
  final DateTime dueDate;
  final int amountPiasters;
  final int paidPiasters;
  final String status;

  const OverdueInstallmentInput({
    required this.id,
    required this.dueDate,
    required this.amountPiasters,
    required this.paidPiasters,
    required this.status,
  });
}

/// Summary of overdue installments (due date before today on the protected
/// clock and status `pending` or `partial`).
class OverdueInstallmentSummary {
  final int count;
  final int totalOutstandingPiasters;
  final DateTime? oldestDueDate;

  const OverdueInstallmentSummary({
    required this.count,
    required this.totalOutstandingPiasters,
    required this.oldestDueDate,
  });
}

/// Round 4 #3: overdue = `due_date < today` (protected clock) and status
/// `pending` or `partial`.
OverdueInstallmentSummary computeOverdueInstallments({
  required List<OverdueInstallmentInput> entries,
  required DateTime todayUtc,
}) {
  final today = DateTime.utc(todayUtc.year, todayUtc.month, todayUtc.day);
  final overdue = <OverdueInstallmentInput>[];
  for (final entry in entries) {
    final due = DateTime.utc(entry.dueDate.year, entry.dueDate.month, entry.dueDate.day);
    if (due.isBefore(today) &&
        (entry.status == 'pending' || entry.status == 'partial')) {
      overdue.add(entry);
    }
  }
  if (overdue.isEmpty) {
    return const OverdueInstallmentSummary(
      count: 0,
      totalOutstandingPiasters: 0,
      oldestDueDate: null,
    );
  }
  var total = 0;
  DateTime? oldest;
  for (final entry in overdue) {
    final due = DateTime.utc(entry.dueDate.year, entry.dueDate.month, entry.dueDate.day);
    if (oldest == null || due.isBefore(oldest)) {
      oldest = due;
    }
    total += entry.amountPiasters - entry.paidPiasters;
  }
  return OverdueInstallmentSummary(
    count: overdue.length,
    totalOutstandingPiasters: total,
    oldestDueDate: oldest,
  );
}

/// Invoice customer balance display (previous balance + this invoice
/// remaining). Sign convention: positive total = customer owes the store
/// (debit, label `عليه`); negative total = store owes customer (credit,
/// label `له`).
class InvoiceCustomerBalanceDisplay {
  final int previousBalancePiasters;
  final int thisInvoiceRemainingPiasters;
  final int totalBalancePiasters;
  final bool isCredit;

  const InvoiceCustomerBalanceDisplay({
    required this.previousBalancePiasters,
    required this.thisInvoiceRemainingPiasters,
    required this.totalBalancePiasters,
    required this.isCredit,
  });

  String get directionLabel => isCredit ? 'له' : 'عليه';
}

InvoiceCustomerBalanceDisplay buildInvoiceCustomerBalanceDisplay({
  required int previousBalancePiasters,
  required int thisInvoiceRemainingPiasters,
}) {
  final total = previousBalancePiasters + thisInvoiceRemainingPiasters;
  return InvoiceCustomerBalanceDisplay(
    previousBalancePiasters: previousBalancePiasters,
    thisInvoiceRemainingPiasters: thisInvoiceRemainingPiasters,
    totalBalancePiasters: total,
    isCredit: total < 0,
  );
}

/// Re-exported so tests can check the Round 4 print default without importing
/// phase2_rules.dart separately.
bool defaultShowDiscountForRound4PaperSize(InvoicePaperSize paperSize) =>
    defaultShowDiscountForPaperSize(paperSize);

// ============================================================================
// Round 4 #10 — Payment allocation (customers oldest-first + suppliers)
// ============================================================================

/// Debt target kind for a customer collection allocation.
enum DebtTargetKind {
  openingBalance,
  openingInstallment,
  invoice,
  installment,
}

/// One open customer debt target with its remaining outstanding amount.
///
/// Opening balances and opening installments are always oldest (before any
/// invoice). Installment targets carry their parent invoice id (or null for an
/// opening installment) and are settled earliest unpaid installment first.
class CustomerDebtTarget {
  final String id;
  final DebtTargetKind kind;
  final int outstandingPiasters;
  final String? parentInvoiceId;
  final DateTime? documentDate;
  final String? documentNumber;
  final int? installmentNo;
  final DateTime? dueDate;

  const CustomerDebtTarget({
    required this.id,
    required this.kind,
    required this.outstandingPiasters,
    this.parentInvoiceId,
    this.documentDate,
    this.documentNumber,
    this.installmentNo,
    this.dueDate,
  });
}

/// One row of `payment_allocations` (exactly one debt target per row).
class PaymentAllocationRecord {
  final String paymentId;
  final String targetId;
  final DebtTargetKind kind;

  /// Invoice that this allocation reduces (`null` for opening balances). For an
  /// installment target this is the parent invoice id.
  final String? invoiceId;
  final int amountPiasters;

  const PaymentAllocationRecord({
    required this.paymentId,
    required this.targetId,
    required this.kind,
    required this.amountPiasters,
    this.invoiceId,
  });
}

/// Result of allocating one customer collection oldest-first.
class CustomerPaymentAllocationResult {
  final List<PaymentAllocationRecord> allocations;

  /// Excess above total customer debt: stays as customer credit (`له`), never revenue.
  final int creditPiasters;

  const CustomerPaymentAllocationResult({
    required this.allocations,
    required this.creditPiasters,
  });

  int get allocatedPiasters =>
      allocations.fold(0, (sum, a) => sum + a.amountPiasters);
}

int _compareNullableDates(DateTime? a, DateTime? b) {
  final da = a ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  final db = b ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  return da.compareTo(db);
}

int _customerTargetGroup(DebtTargetKind kind) {
  switch (kind) {
    case DebtTargetKind.openingBalance:
      return 0;
    case DebtTargetKind.openingInstallment:
      return 1;
    case DebtTargetKind.invoice:
    case DebtTargetKind.installment:
      return 2;
  }
}

int _compareCustomerTargets(CustomerDebtTarget a, CustomerDebtTarget b) {
  final ga = _customerTargetGroup(a.kind);
  final gb = _customerTargetGroup(b.kind);
  if (ga != gb) return ga.compareTo(gb);

  if (ga == 0) {
    var c = _compareNullableDates(a.documentDate, b.documentDate);
    if (c != 0) return c;
    c = (a.documentNumber ?? '').compareTo(b.documentNumber ?? '');
    if (c != 0) return c;
    return a.id.compareTo(b.id);
  }

  if (ga == 1) {
    var c = (a.installmentNo ?? 0).compareTo(b.installmentNo ?? 0);
    if (c != 0) return c;
    c = _compareNullableDates(a.dueDate, b.dueDate);
    if (c != 0) return c;
    return a.id.compareTo(b.id);
  }

  // Invoices & invoice installments: order by invoice document date/number,
  // then within the same invoice settle the invoice target (if any) before its
  // installments, earliest unpaid installment first.
  final aInvoiceKey =
      a.kind == DebtTargetKind.invoice ? a.id : (a.parentInvoiceId ?? a.id);
  final bInvoiceKey =
      b.kind == DebtTargetKind.invoice ? b.id : (b.parentInvoiceId ?? b.id);

  var c = _compareNullableDates(a.documentDate, b.documentDate);
  if (c != 0) return c;
  c = (a.documentNumber ?? '').compareTo(b.documentNumber ?? '');
  if (c != 0) return c;
  c = aInvoiceKey.compareTo(bInvoiceKey);
  if (c != 0) return c;

  final rankA = a.kind == DebtTargetKind.invoice ? 0 : 1;
  final rankB = b.kind == DebtTargetKind.invoice ? 0 : 1;
  if (rankA != rankB) return rankA.compareTo(rankB);

  if (a.kind == DebtTargetKind.installment) {
    c = (a.installmentNo ?? 0).compareTo(b.installmentNo ?? 0);
    if (c != 0) return c;
    c = _compareNullableDates(a.dueDate, b.dueDate);
    if (c != 0) return c;
  }
  return a.id.compareTo(b.id);
}

/// Round 4 #10: Oldest-first ordering. Opening balances and opening
/// installments are oldest, then invoices by document date/number; for an
/// installment invoice the earliest unpaid installment comes first. When the
/// employee picks an invoice, that invoice's targets are settled before the
/// remaining oldest-first order.
List<CustomerDebtTarget> orderCustomerDebtTargetsOldestFirst(
  List<CustomerDebtTarget> targets, {
  String? preferredInvoiceId,
}) {
  final ordered = List<CustomerDebtTarget>.from(targets)
    ..sort(_compareCustomerTargets);
  if (preferredInvoiceId == null) return ordered;

  bool belongsToPreferred(CustomerDebtTarget t) {
    if (t.kind == DebtTargetKind.invoice) return t.id == preferredInvoiceId;
    if (t.kind == DebtTargetKind.installment) {
      return t.parentInvoiceId == preferredInvoiceId;
    }
    return false;
  }

  return [
    ...ordered.where(belongsToPreferred),
    ...ordered.where((t) => !belongsToPreferred(t)),
  ];
}

/// Round 4 #10: Allocates a customer collection oldest-first into
/// `payment_allocations` rows. Any excess above total debt stays as customer
/// credit. Retries must be idempotent (see [applyPaymentAllocationsIdempotent]).
CustomerPaymentAllocationResult allocateCustomerPayment({
  required String paymentId,
  required int paymentPiasters,
  required List<CustomerDebtTarget> targets,
  String? preferredInvoiceId,
}) {
  if (paymentPiasters <= 0) {
    throw ArgumentError('Customer payment amount must be positive.');
  }
  for (final target in targets) {
    if (target.outstandingPiasters < 0) {
      throw ArgumentError('Target outstanding amount cannot be negative.');
    }
  }

  final ordered = orderCustomerDebtTargetsOldestFirst(
    targets,
    preferredInvoiceId: preferredInvoiceId,
  );
  var remaining = paymentPiasters;
  final allocations = <PaymentAllocationRecord>[];

  for (final target in ordered) {
    if (remaining <= 0) break;
    final outstanding = target.outstandingPiasters;
    if (outstanding <= 0) continue;
    final take = remaining < outstanding ? remaining : outstanding;
    String? invoiceId;
    if (target.kind == DebtTargetKind.invoice) {
      invoiceId = target.id;
    } else if (target.kind == DebtTargetKind.installment) {
      invoiceId = target.parentInvoiceId;
    }
    allocations.add(
      PaymentAllocationRecord(
        paymentId: paymentId,
        targetId: target.id,
        kind: target.kind,
        invoiceId: invoiceId,
        amountPiasters: take,
      ),
    );
    remaining -= take;
  }

  return CustomerPaymentAllocationResult(
    allocations: allocations,
    creditPiasters: remaining,
  );
}

/// Round 4 #10: Replay-safe allocation application. If `existing` already has
/// rows for this payment id, the retry is ignored and the original allocations
/// are returned unchanged (no duplicate rows).
List<PaymentAllocationRecord> applyPaymentAllocationsIdempotent({
  required String paymentId,
  required List<PaymentAllocationRecord> existing,
  required List<PaymentAllocationRecord> incoming,
}) {
  final alreadyApplied = existing.any((a) => a.paymentId == paymentId);
  if (alreadyApplied) return List<PaymentAllocationRecord>.from(existing);
  for (final row in incoming) {
    if (row.paymentId != paymentId) {
      throw ArgumentError('Incoming allocation belongs to another payment.');
    }
    if (row.amountPiasters <= 0) {
      throw ArgumentError('Allocation amount must be positive.');
    }
  }
  return [...existing, ...incoming];
}

/// Round 4 #10: Reversing a payment removes all of its allocation rows so
/// invoice remaining and installment paid/status are recomputed.
List<PaymentAllocationRecord> reversePaymentAllocations({
  required List<PaymentAllocationRecord> existing,
  required String paymentId,
}) =>
    existing.where((a) => a.paymentId != paymentId).toList();

/// Server-derived invoice remaining after charge adjustments minus allocations.
int deriveInvoiceRemainingPiasters({
  required String invoiceId,
  required int invoiceTotalAfterAdjustmentsPiasters,
  required List<PaymentAllocationRecord> allocations,
}) {
  final total =
      _checkNonNegative(invoiceTotalAfterAdjustmentsPiasters, 'invoiceTotalAfterAdjustmentsPiasters');
  var allocated = 0;
  for (final row in allocations) {
    final targetsInvoice = row.invoiceId == invoiceId ||
        (row.kind == DebtTargetKind.invoice && row.targetId == invoiceId);
    if (targetsInvoice) allocated += row.amountPiasters;
  }
  if (allocated > total) {
    throw ArgumentError('Allocated amount exceeds invoice total after adjustments.');
  }
  return total - allocated;
}

/// Server-derived installment paid/status from its allocation rows.
class InstallmentStateDerivation {
  final int paidPiasters;
  final int remainingPiasters;
  final String status;

  const InstallmentStateDerivation({
    required this.paidPiasters,
    required this.remainingPiasters,
    required this.status,
  });
}

InstallmentStateDerivation deriveInstallmentState({
  required int amountPiasters,
  required int allocatedPiasters,
}) {
  final amount = _checkNonNegative(amountPiasters, 'amountPiasters');
  final allocated = _checkNonNegative(allocatedPiasters, 'allocatedPiasters');
  if (allocated > amount) {
    throw ArgumentError('Installment allocations cannot exceed installment amount.');
  }
  final status = allocated >= amount && amount > 0
      ? 'paid'
      : (allocated > 0 ? 'partial' : 'pending');
  return InstallmentStateDerivation(
    paidPiasters: allocated,
    remainingPiasters: amount - allocated,
    status: status,
  );
}

/// One open purchase for oldest-first supplier payment allocation.
class SupplierPurchaseTarget {
  final String purchaseId;
  final int outstandingPiasters;
  final DateTime receivedDate;
  final String purchaseNumber;

  const SupplierPurchaseTarget({
    required this.purchaseId,
    required this.outstandingPiasters,
    required this.receivedDate,
    required this.purchaseNumber,
  });
}

/// One row of `supplier_payment_allocations`.
class SupplierPaymentAllocationRecord {
  final String paymentId;
  final String purchaseId;
  final int amountPiasters;

  const SupplierPaymentAllocationRecord({
    required this.paymentId,
    required this.purchaseId,
    required this.amountPiasters,
  });
}

class SupplierPaymentAllocationResult {
  final List<SupplierPaymentAllocationRecord> allocations;

  /// Unallocated payment before receipt: supplier balance in our favor,
  /// netted oldest-first against purchases when received.
  final int advancePiasters;

  const SupplierPaymentAllocationResult({
    required this.allocations,
    required this.advancePiasters,
  });
}

int _compareSupplierPurchaseTargets(
  SupplierPurchaseTarget a,
  SupplierPurchaseTarget b,
) {
  var c = a.receivedDate.compareTo(b.receivedDate);
  if (c != 0) return c;
  c = a.purchaseNumber.compareTo(b.purchaseNumber);
  if (c != 0) return c;
  return a.purchaseId.compareTo(b.purchaseId);
}

/// Round 4 #10: Supplier payments with no chosen purchase allocate oldest-first
/// by purchase receipt date/number; employee-picked purchase settles first.
/// Unallocated remainder is an advance (supplier balance in our favor).
SupplierPaymentAllocationResult allocateSupplierPayment({
  required String paymentId,
  required int paymentPiasters,
  required List<SupplierPurchaseTarget> purchases,
  String? preferredPurchaseId,
}) {
  if (paymentPiasters <= 0) {
    throw ArgumentError('Supplier payment amount must be positive.');
  }
  for (final purchase in purchases) {
    if (purchase.outstandingPiasters < 0) {
      throw ArgumentError('Purchase outstanding amount cannot be negative.');
    }
  }

  final ordered = List<SupplierPurchaseTarget>.from(purchases)
    ..sort(_compareSupplierPurchaseTargets);
  final orderedWithPreference = preferredPurchaseId == null
      ? ordered
      : [
          ...ordered.where((p) => p.purchaseId == preferredPurchaseId),
          ...ordered.where((p) => p.purchaseId != preferredPurchaseId),
        ];

  var remaining = paymentPiasters;
  final allocations = <SupplierPaymentAllocationRecord>[];
  for (final purchase in orderedWithPreference) {
    if (remaining <= 0) break;
    if (purchase.outstandingPiasters <= 0) continue;
    final take = remaining < purchase.outstandingPiasters
        ? remaining
        : purchase.outstandingPiasters;
    allocations.add(
      SupplierPaymentAllocationRecord(
        paymentId: paymentId,
        purchaseId: purchase.purchaseId,
        amountPiasters: take,
      ),
    );
    remaining -= take;
  }
  return SupplierPaymentAllocationResult(
    allocations: allocations,
    advancePiasters: remaining,
  );
}

List<SupplierPaymentAllocationRecord> applySupplierPaymentAllocationsIdempotent({
  required String paymentId,
  required List<SupplierPaymentAllocationRecord> existing,
  required List<SupplierPaymentAllocationRecord> incoming,
}) {
  final alreadyApplied = existing.any((a) => a.paymentId == paymentId);
  if (alreadyApplied) {
    return List<SupplierPaymentAllocationRecord>.from(existing);
  }
  for (final row in incoming) {
    if (row.paymentId != paymentId) {
      throw ArgumentError('Incoming supplier allocation belongs to another payment.');
    }
    if (row.amountPiasters <= 0) {
      throw ArgumentError('Supplier allocation amount must be positive.');
    }
  }
  return [...existing, ...incoming];
}

List<SupplierPaymentAllocationRecord> reverseSupplierPaymentAllocations({
  required List<SupplierPaymentAllocationRecord> existing,
  required String paymentId,
}) =>
    existing.where((a) => a.paymentId != paymentId).toList();

// ============================================================================
// Round 4 #11 — Collection receipt
// ============================================================================

/// Collection receipts use the same per-paper-size settings and printing path
/// as invoices, for these four paper sizes.
const collectionReceiptPaperSizes = <InvoicePaperSize>[
  InvoicePaperSize.a4,
  InvoicePaperSize.a5,
  InvoicePaperSize.thermal80,
  InvoicePaperSize.thermal58,
];

/// Round 4 #11: Unique workstation-prefixed receipt number using the same
/// numbering discipline as invoices (e.g. `B1-W1-RCPT-000001`).
String formatCollectionReceiptNumber({
  required String workstationCode,
  required int sequenceNumber,
}) {
  final prefix = workstationCode.trim();
  if (prefix.isEmpty) {
    throw ArgumentError('Workstation code is required for receipt numbering.');
  }
  if (sequenceNumber <= 0) {
    throw ArgumentError('Receipt sequence number must be positive.');
  }
  return '$prefix-RCPT-${sequenceNumber.toString().padLeft(6, '0')}';
}

class CollectionReceiptData {
  final String receiptNumber;
  final DateTime dateUtc;
  final String branchName;
  final String employeeName;
  final String customerName;
  final String paymentMethod;
  final int previousBalancePiasters;
  final int amountPaidPiasters;
  final int remainingBalancePiasters;
  final bool isReprint;

  const CollectionReceiptData({
    required this.receiptNumber,
    required this.dateUtc,
    required this.branchName,
    required this.employeeName,
    required this.customerName,
    required this.paymentMethod,
    required this.previousBalancePiasters,
    required this.amountPaidPiasters,
    required this.remainingBalancePiasters,
    required this.isReprint,
  });

  /// Positive = customer owes (`عليه`); negative = customer credit (`له`).
  String get remainingDirectionLabel =>
      remainingBalancePiasters < 0 ? 'له' : 'عليه';

  /// Reprint mark printed on every duplicate copy; empty on the first print.
  String get reprintMark => isReprint ? 'إعادة طباعة (REPRINT)' : '';
}

/// Builds the printable collection receipt; remaining = previous - paid.
CollectionReceiptData buildCollectionReceipt({
  required String receiptNumber,
  required DateTime dateUtc,
  required String branchName,
  required String employeeName,
  required String customerName,
  required String paymentMethod,
  required int previousBalancePiasters,
  required int amountPaidPiasters,
  bool isReprint = false,
}) {
  if (receiptNumber.trim().isEmpty) {
    throw ArgumentError('Receipt number is required.');
  }
  if (amountPaidPiasters <= 0) {
    throw ArgumentError('Paid amount must be positive.');
  }
  return CollectionReceiptData(
    receiptNumber: receiptNumber,
    dateUtc: dateUtc,
    branchName: branchName,
    employeeName: employeeName,
    customerName: customerName,
    paymentMethod: paymentMethod,
    previousBalancePiasters: previousBalancePiasters,
    amountPaidPiasters: amountPaidPiasters,
    remainingBalancePiasters: previousBalancePiasters - amountPaidPiasters,
    isReprint: isReprint,
  );
}

// ============================================================================
// Round 4 #12 — Owner-personal payment source, reimbursements & journals
// ============================================================================

enum PaymentSource { cashbox, ownerPersonal }

String paymentSourceDbValue(PaymentSource source) =>
    source == PaymentSource.ownerPersonal ? 'owner_personal' : 'cashbox';

/// Round 4 #12: `owner_personal` is owner-only — never an employee even with
/// `can_purchase = true`. Cashbox purchases/supplier payments need
/// `can_purchase` for employees; Owner always allowed.
bool canSelectPurchasePaymentSource({
  required String role,
  required bool canPurchase,
  required PaymentSource source,
}) {
  if (role == 'owner') return true;
  if (!canPurchase) return false;
  return source == PaymentSource.cashbox;
}

/// `shift_id` is required only for cashbox purchases with `paid > 0`.
bool purchaseRequiresShift({
  required PaymentSource paymentSource,
  required int paidPiasters,
}) =>
    paymentSource == PaymentSource.cashbox && paidPiasters > 0;

/// Supplier payments always require a shift when paid from the cashbox;
/// `owner_personal` never touches drawer/shift.
bool supplierPaymentRequiresShift({required PaymentSource paymentSource}) =>
    paymentSource == PaymentSource.cashbox;

/// Resolves the credit account for a purchase/supplier payment: `3102` Owner
/// Current Account for `owner_personal`, else `1101` cash or `1102` electronic.
String resolvePaymentCreditAccount({
  required PaymentSource paymentSource,
  String? paymentMethod,
}) {
  if (paymentSource == PaymentSource.ownerPersonal) {
    return AccountCodes.ownerCurrentAccount;
  }
  switch (paymentMethod) {
    case 'cash':
      return AccountCodes.cashPhysical;
    case 'bank_transfer':
    case 'instapay':
    case 'mobile_wallet':
    case 'card':
      return AccountCodes.cashElectronic;
    default:
      throw ArgumentError('Cashbox payment requires a known payment_method.');
  }
}

/// Round 4 #12 `[PROPOSED FOR ACCOUNTANT]`: purchase paid partly/fully from
/// owner personal funds: Dr 1301 Inventory / Cr 3102 paid + Cr 2101 remaining.
JournalEntrySpec buildOwnerPersonalPurchaseEntry({
  required String branchId,
  required String supplierId,
  required int totalNetPurchasePiasters,
  required int paidFromOwnerPiasters,
}) {
  if (totalNetPurchasePiasters <= 0) {
    throw ArgumentError('Purchase net amount must be positive.');
  }
  if (paidFromOwnerPiasters < 0 ||
      paidFromOwnerPiasters > totalNetPurchasePiasters) {
    throw ArgumentError('Owner-paid amount must be within the purchase net.');
  }
  final remaining = totalNetPurchasePiasters - paidFromOwnerPiasters;
  final lines = <JournalLineSpec>[
    JournalLineSpec(
      accountCode: AccountCodes.inventory,
      branchId: branchId,
      debitPiasters: totalNetPurchasePiasters,
    ),
  ];
  if (paidFromOwnerPiasters > 0) {
    lines.add(JournalLineSpec(
      accountCode: AccountCodes.ownerCurrentAccount,
      branchId: branchId,
      creditPiasters: paidFromOwnerPiasters,
    ));
  }
  if (remaining > 0) {
    lines.add(JournalLineSpec(
      accountCode: AccountCodes.accountsPayable,
      branchId: branchId,
      creditPiasters: remaining,
      partyId: supplierId,
    ));
  }
  return JournalEntrySpec(
    description: 'مشتريات مدفوعة من حساب المالك الجاري',
    lines: lines,
  );
}

/// Round 4 #12: supplier payment/advance paid by the owner (including before
/// receipt with no purchase): Dr 2101 AP / Cr 3102 Owner Current Account.
JournalEntrySpec buildOwnerPersonalSupplierPaymentEntry({
  required String branchId,
  required String supplierId,
  required int amountPiasters,
}) {
  if (amountPiasters <= 0) {
    throw ArgumentError('Supplier payment amount must be positive.');
  }
  return JournalEntrySpec(
    description: 'دفعة مورد من حساب المالك الجاري',
    lines: [
      JournalLineSpec(
        accountCode: AccountCodes.accountsPayable,
        branchId: branchId,
        debitPiasters: amountPiasters,
        partyId: supplierId,
      ),
      JournalLineSpec(
        accountCode: AccountCodes.ownerCurrentAccount,
        branchId: branchId,
        creditPiasters: amountPiasters,
      ),
    ],
  );
}

/// Round 4 #12 `[PROPOSED FOR ACCOUNTANT]`: shop repays the owner from the
/// drawer: Dr 3102 Owner Current Account / Cr 1101 or 1102 (never 3201).
JournalEntrySpec buildOwnerReimbursementEntry({
  required String branchId,
  required int amountPiasters,
  required String paymentMethod,
}) {
  if (amountPiasters <= 0) {
    throw ArgumentError('Owner reimbursement amount must be positive.');
  }
  final creditAccount = resolvePaymentCreditAccount(
    paymentSource: PaymentSource.cashbox,
    paymentMethod: paymentMethod,
  );
  return JournalEntrySpec(
    description: 'سداد المالك من الخزينة',
    lines: [
      JournalLineSpec(
        accountCode: AccountCodes.ownerCurrentAccount,
        branchId: branchId,
        debitPiasters: amountPiasters,
      ),
      JournalLineSpec(
        accountCode: creditAccount,
        branchId: branchId,
        creditPiasters: amountPiasters,
      ),
    ],
  );
}

/// Round 4 #12: nets available supplier advances (balance in our favor)
/// oldest-first against a newly received purchase. Returns how much of the
/// advance was applied and the purchase's remaining AP.
class SupplierAdvanceNettingResult {
  final int nettedAdvancePiasters;
  final int remainingPayablePiasters;
  final int leftoverAdvancePiasters;

  const SupplierAdvanceNettingResult({
    required this.nettedAdvancePiasters,
    required this.remainingPayablePiasters,
    required this.leftoverAdvancePiasters,
  });
}

SupplierAdvanceNettingResult netSupplierAdvanceAgainstPurchase({
  required int availableAdvancePiasters,
  required int purchaseTotalPiasters,
}) {
  final advance = _checkNonNegative(availableAdvancePiasters, 'availableAdvancePiasters');
  final total = _checkNonNegative(purchaseTotalPiasters, 'purchaseTotalPiasters');
  final netted = advance < total ? advance : total;
  return SupplierAdvanceNettingResult(
    nettedAdvancePiasters: netted,
    remainingPayablePiasters: total - netted,
    leftoverAdvancePiasters: advance - netted,
  );
}
