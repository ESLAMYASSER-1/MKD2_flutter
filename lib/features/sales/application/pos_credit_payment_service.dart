import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../data/local/local_cashbox_shift_resolver.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';
import 'installment_service.dart';
import 'invoice_balance_ledger.dart';

class CreditPaymentException implements Exception {
  final String messageAr;

  const CreditPaymentException(this.messageAr);

  @override
  String toString() => 'CreditPaymentException: $messageAr';
}

class PosCreditPaymentRequest {
  final String paymentId;
  final String clientTxUuid;
  final String receiptNumber;
  final String customerId;
  final String branchId;
  final String employeeId;
  final String? shiftId;
  final int amountPiasters;
  final String paymentMethod;
  final DateTime clientCreatedAt;
  final bool isOwnerDevice;

  const PosCreditPaymentRequest({
    required this.paymentId,
    required this.clientTxUuid,
    required this.receiptNumber,
    required this.customerId,
    required this.branchId,
    required this.employeeId,
    required this.amountPiasters,
    required this.clientCreatedAt,
    this.shiftId,
    this.paymentMethod = 'cash',
    this.isOwnerDevice = false,
  });
}

class PosCreditPaymentResult {
  final String paymentId;
  final String receiptNumber;
  final int amountPiasters;
  final int allocatedPiasters;
  final int unallocatedPiasters;
  final int customerBalanceAfterPiasters;
  final String paymentMethod;
  final JournalEntrySpec journal;

  const PosCreditPaymentResult({
    required this.paymentId,
    required this.receiptNumber,
    required this.amountPiasters,
    required this.allocatedPiasters,
    required this.unallocatedPiasters,
    required this.customerBalanceAfterPiasters,
    required this.paymentMethod,
    required this.journal,
  });
}

/// Customer payment against open invoices (oldest first). Any excess stays as
/// customer credit (a negative balance).
class PosCreditPaymentService {
  final Phase1Database db;
  final String Function() newId;
  final AccountingJournalEngine journalEngine;

  PosCreditPaymentService({
    required this.db,
    String Function()? newId,
    this.journalEngine = const AccountingJournalEngine(),
  }) : newId = newId ?? (() => const Uuid().v4());

  Future<PosCreditPaymentResult> pay(PosCreditPaymentRequest request) async {
    if (request.amountPiasters <= 0) {
      throw const CreditPaymentException('المبلغ يجب أن يكون أكبر من صفر.');
    }
    final customer = await (db.select(db.localCustomers)
          ..where((t) => t.id.equals(request.customerId)))
        .getSingleOrNull();
    if (customer == null) {
      throw const CreditPaymentException('العميل غير موجود.');
    }

    // Idempotency: a payment with this clientTxUuid was already committed.
    // Replaying it must not create a second receipt, cashbox movement, or
    // allocation set. (A unique DB index on local_sales_payments.client_tx_uuid
    // is also recommended to close the concurrent-insert race.)
    final existingPayment = await (db.select(db.localSalesPayments)
          ..where((t) => t.clientTxUuid.equals(request.clientTxUuid)))
        .getSingleOrNull();
    if (existingPayment != null) {
      final allocs = await (db.select(db.localPaymentAllocations)
            ..where((t) => t.paymentId.equals(existingPayment.id)))
          .get();
      final allocated = allocs.fold<int>(0, (sum, a) => sum + a.amountPiasters);
      final freshCustomer = await (db.select(db.localCustomers)
            ..where((t) => t.id.equals(request.customerId)))
          .getSingleOrNull();
      return PosCreditPaymentResult(
        paymentId: existingPayment.id,
        receiptNumber: existingPayment.receiptNumber ?? '',
        amountPiasters: existingPayment.amountPiasters,
        allocatedPiasters: allocated,
        unallocatedPiasters:
            existingPayment.amountPiasters - allocated,
        customerBalanceAfterPiasters: freshCustomer?.balancePiasters ?? 0,
        paymentMethod: existingPayment.paymentMethod ?? 'cash',
        journal: const JournalEntrySpec(
          description: 'تحصيل من عميل (مكرر - تم تجاهله)',
          lines: [],
        ),
      );
    }

    // The original invoice is never rewritten: its open amount is derived from
    // the allocations and returns, so allocate against that.
    // G-1: Collections are branch-scoped — cash taken at a branch reduces
    // that branch's AR, not another branch's. G-2: Deposit reservations book
    // to Customer Deposits (2201), not AR (1201), so they are settled at
    // delivery time, not through the general collection screen.
    final customerInvoices = await (db.select(db.localSalesInvoices)
          ..where((t) =>
              t.customerId.equals(request.customerId) &
              t.branchId.equals(request.branchId) &
              t.status.isIn(const ['posted', 'delivered', 'partially_delivered']))
          ..orderBy([(t) => OrderingTerm.asc(t.clientCreatedAt)]))
        .get();

    var left = request.amountPiasters;
    final allocations = <(String invoiceId, int amount)>[];
    for (final invoice in customerInvoices) {
      // G-2: deposit reservations (still posted) book to Customer Deposits
      // (2201), not AR (1201); they are settled at delivery time, not via
      // collections.
      if (invoice.saleType == 'deposit_reservation' &&
          invoice.status == 'posted') {
        continue;
      }
      if (left <= 0) break;
      final open = await openAmountOf(db, invoice);
      if (open <= 0) continue;
      final take = min(left, open);
      allocations.add((invoice.id, take));
      left -= take;
    }
    final allocated = request.amountPiasters - left;
    // The exact post-payment balance is computed inside the transaction from a
    // fresh read so concurrent changes are not lost (no stale absolute write).

    final journal = JournalEntrySpec(
      description: 'تحصيل من عميل',
      lines: [
        JournalLineSpec(
          accountCode: request.paymentMethod == 'cash'
              ? AccountCodes.cashPhysical
              : AccountCodes.cashElectronic,
          branchId: request.branchId,
          debitPiasters: request.amountPiasters,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.accountsReceivable,
          branchId: request.branchId,
          creditPiasters: request.amountPiasters,
          partyType: 'customer',
          partyId: request.customerId,
        ),
      ],
    );

    late String shiftId;
    final entryId = newId();
    int balanceAfter = 0;

    await db.transaction(() async {
      shiftId = (await LocalCashboxShiftResolver(db, newId: newId).resolveOrOpen(
        branchId: request.branchId,
        employeeId: request.employeeId,
        at: request.clientCreatedAt,
        shiftId: request.shiftId,
      ))
          .id;

      await db.into(db.localSalesPayments).insert(
            LocalSalesPaymentsCompanion.insert(
              id: request.paymentId,
              clientTxUuid: Value(request.clientTxUuid),
              receiptNumber: Value(request.receiptNumber),
              customerId: Value(request.customerId),
              branchId: Value(request.branchId),
              shiftId: Value(shiftId),
              employeeId: Value(request.employeeId),
              paymentMethod: Value(request.paymentMethod),
              amountPiasters: Value(request.amountPiasters),
              direction: const Value('inflow'),
              clientCreatedAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );

      for (final (invoiceId, amount) in allocations) {
        await db.into(db.localPaymentAllocations).insert(
              LocalPaymentAllocationsCompanion.insert(
                id: newId(),
                paymentId: request.paymentId,
                invoiceId: Value(invoiceId),
                amountPiasters: Value(amount),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
        // The invoice row is left untouched (immutable document); the
        // allocation above is the link. Keep its installment plan in step.
        await InstallmentService(db: db, newId: newId).allocateForInvoice(
          invoiceId: invoiceId,
          amountPiasters: amount,
        );
      }

      // Fresh read inside the transaction + atomic relative update: never
      // clobber a concurrent balance change (lost update).
      final freshCustomer = await (db.select(db.localCustomers)
            ..where((t) => t.id.equals(request.customerId)))
          .getSingle();
      balanceAfter = freshCustomer.balancePiasters - request.amountPiasters;
      await db.customUpdate(
        'update local_customers set balance_piasters = balance_piasters - ? where id = ?',
        variables: [
          Variable.withInt(request.amountPiasters),
          Variable.withString(request.customerId),
        ],
        updates: {db.localCustomers},
      );
      await (db.update(db.localCustomers)
            ..where((t) => t.id.equals(request.customerId)))
          .write(
        LocalCustomersCompanion(
          lastActivityAt: Value(request.clientCreatedAt.toUtc()),
        ),
      );

      await db.into(db.localCashboxMovements).insert(
            LocalCashboxMovementsCompanion.insert(
              id: newId(),
              clientTxUuid: Value(request.clientTxUuid),
              branchId: Value(request.branchId),
              shiftId: Value(shiftId),
              employeeId: Value(request.employeeId),
              paymentMethod: Value(request.paymentMethod),
              direction: const Value('in'),
              amountPiasters: Value(request.amountPiasters),
              sourceType: const Value('customer_payment'),
              sourceId: Value(request.paymentId),
              createdAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );

      if (request.isOwnerDevice) {
        await db.into(db.localJournalEntries).insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(request.branchId),
                referenceType: const Value('customer_payment'),
                referenceId: Value(request.paymentId),
                description: Value(journal.description),
                createdBy: Value(request.employeeId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
        for (final line in journal.lines) {
          await db.into(db.localJournalLines).insert(
                LocalJournalLinesCompanion.insert(
                  id: newId(),
                  entryId: entryId,
                  accountCode: line.accountCode,
                  debitPiasters: Value(line.debitPiasters),
                  creditPiasters: Value(line.creditPiasters),
                  partyType: Value(line.partyType),
                  partyId: Value(line.partyId),
                ),
              );
        }
      }

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              eventType: 'sync_payment',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_payment_id': request.paymentId,
                'p_receipt_number': request.receiptNumber,
                'p_customer_id': request.customerId,
                'p_branch_id': request.branchId,
                'p_amount_piasters': request.amountPiasters,
                'p_payment_method': request.paymentMethod,
                'p_client_created_at':
                    request.clientCreatedAt.toUtc().toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_allocations': [
                  for (final (invoiceId, amount) in allocations)
                    {'invoice_id': invoiceId, 'amount_piasters': amount},
                ],
              }),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return PosCreditPaymentResult(
      paymentId: request.paymentId,
      receiptNumber: request.receiptNumber,
      amountPiasters: request.amountPiasters,
      allocatedPiasters: allocated,
      unallocatedPiasters: left,
      customerBalanceAfterPiasters: balanceAfter,
      paymentMethod: request.paymentMethod,
      journal: journal,
    );
  }
}
