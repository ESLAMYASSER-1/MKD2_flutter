import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../data/local/local_cashbox_shift_resolver.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';
import 'installment_service.dart';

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

    final openInvoices = await (db.select(db.localSalesInvoices)
          ..where((t) =>
              t.customerId.equals(request.customerId) &
              t.remainingPiasters.isBiggerThanValue(0) &
              t.status.equals('posted'))
          ..orderBy([(t) => OrderingTerm.asc(t.clientCreatedAt)]))
        .get();

    var left = request.amountPiasters;
    final allocations = <(String invoiceId, int amount)>[];
    for (final invoice in openInvoices) {
      if (left <= 0) break;
      final take = min(left, invoice.remainingPiasters);
      allocations.add((invoice.id, take));
      left -= take;
    }
    final allocated = request.amountPiasters - left;
    // Apply the payment to the stored balance without erasing an existing
    // credit, then keep the unallocated excess as customer credit.
    final excess = request.amountPiasters - allocated;
    final appliedToBalance =
        max(0, min(customer.balancePiasters, request.amountPiasters));
    final balanceAfter =
        customer.balancePiasters - appliedToBalance - excess;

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
        final invoice = await (db.select(db.localSalesInvoices)
              ..where((t) => t.id.equals(invoiceId)))
            .getSingle();
        await (db.update(db.localSalesInvoices)
              ..where((t) => t.id.equals(invoiceId)))
            .write(
          LocalSalesInvoicesCompanion(
            remainingPiasters:
                Value(max(0, invoice.remainingPiasters - amount)),
            // A collection settles the invoice too: keep paid + remaining =
            // total so a later return refunds the whole settled amount.
            paidPiasters: Value(invoice.paidPiasters + amount),
          ),
        );
        // Keep the invoice's installment plan in step with the collection.
        await InstallmentService(db: db, newId: newId).allocateForInvoice(
          invoiceId: invoiceId,
          amountPiasters: amount,
        );
      }

      await (db.update(db.localCustomers)
            ..where((t) => t.id.equals(request.customerId)))
          .write(
        LocalCustomersCompanion(
          balancePiasters: Value(balanceAfter),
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
