import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/local_cashbox_shift_resolver.dart';
import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';
import 'invoice_balance_ledger.dart';

class CancelValidationException implements Exception {
  final String messageAr;

  const CancelValidationException(this.messageAr);

  @override
  String toString() => 'CancelValidationException: $messageAr';
}

class PosInvoiceCancelRequest {
  final String invoiceId;
  final String reversalInvoiceId;
  final String clientTxUuid;
  final String branchId;
  final String employeeId;
  final String? reason;
  final String refundPaymentMethod;
  final DateTime clientCreatedAt;
  final bool isOwnerDevice;
  final bool canCancelInvoice;

  const PosInvoiceCancelRequest({
    required this.invoiceId,
    required this.reversalInvoiceId,
    required this.clientTxUuid,
    required this.branchId,
    required this.employeeId,
    required this.clientCreatedAt,
    this.reason,
    this.refundPaymentMethod = 'cash',
    this.isOwnerDevice = false,
    this.canCancelInvoice = false,
  });
}

class PosInvoiceCancelResult {
  final String reversalInvoiceId;
  final String reversalInvoiceNumber;
  final int cashRefundPiasters;
  final int electronicRefundPiasters;
  final int customerBalanceReducedPiasters;
  final int restoredStockThousandths;
  final JournalEntrySpec? journal;

  const PosInvoiceCancelResult({
    required this.reversalInvoiceId,
    required this.reversalInvoiceNumber,
    required this.cashRefundPiasters,
    required this.electronicRefundPiasters,
    required this.customerBalanceReducedPiasters,
    required this.restoredStockThousandths,
    this.journal,
  });
}

/// Cancels a posted sales invoice by posting a linked counter-document:
/// stock comes back, cash/AR are reversed, the customer balance is corrected
/// for credit sales and (on an Owner device) the journal is mirrored.
///
/// Deposit reservations are cancelled from the reservations screen instead.
class PosInvoiceCancelService {
  final Phase1Database db;
  final String Function() newId;
  final AccountingJournalEngine journalEngine;

  PosInvoiceCancelService({
    required this.db,
    String Function()? newId,
    this.journalEngine = const AccountingJournalEngine(),
  }) : newId = newId ?? (() => const Uuid().v4());

  /// Cash actually received when the invoice was sold (payment_method is null or 'cash').
  Future<int> _cashTakenAtSale(String invoiceId) async {
    final rows = await (db.select(db.localCashboxMovements)
          ..where((t) =>
              t.sourceId.equals(invoiceId) &
              t.sourceType.equals('sale') &
              t.direction.equals('in') &
              (t.paymentMethod.isNull() | t.paymentMethod.equals('cash'))))
        .get();
    return rows.fold<int>(0, (sum, row) => sum + row.amountPiasters);
  }

  /// Electronic money actually received when the invoice was sold
  /// (payment_method != 'cash').
  Future<int> _electronicTakenAtSale(String invoiceId) async {
    final rows = await (db.select(db.localCashboxMovements)
          ..where((t) =>
              t.sourceId.equals(invoiceId) &
              t.sourceType.equals('sale') &
              t.direction.equals('in') &
              t.paymentMethod.isNotNull() &
              t.paymentMethod.isNotIn(const ['cash'])))
        .get();
    return rows.fold<int>(0, (sum, row) => sum + row.amountPiasters);
  }

  /// Default refund method: prefer the original tender. If any cash was taken,
  /// refund cash; otherwise use the first electronic method found, else 'cash'.
  Future<String> _defaultRefundMethod(String invoiceId) async {
    final cash = await _cashTakenAtSale(invoiceId);
    if (cash > 0) return 'cash';
    final rows = await (db.select(db.localCashboxMovements)
          ..where((t) =>
              t.sourceId.equals(invoiceId) &
              t.sourceType.equals('sale') &
              t.direction.equals('in') &
              t.paymentMethod.isNotNull() &
              t.paymentMethod.isNotIn(const ['cash']))
          ..limit(1))
        .get();
    if (rows.isNotEmpty) {
      return rows.first.paymentMethod ?? 'cash';
    }
    return 'cash';
  }

  Future<PosInvoiceCancelResult> cancel(PosInvoiceCancelRequest request) async {
    if (!request.canCancelInvoice) {
      throw const PermissionFailure('لا تملك صلاحية إلغاء الفواتير.');
    }
    final invoice = await (db.select(db.localSalesInvoices)
          ..where((t) => t.id.equals(request.invoiceId)))
        .getSingleOrNull();
    if (invoice == null) {
      throw const CancelValidationException('الفاتورة غير موجودة.');
    }
    if (invoice.saleType == 'deposit_reservation') {
      throw const CancelValidationException(
        'فاتورة الحجز تُلغى من شاشة الحجوزات.',
      );
    }
    if (invoice.saleType == 'reversal') {
      throw const CancelValidationException(
        'لا يمكن إلغاء مستند عكسي.',
      );
    }

    final items = await (db.select(db.localSalesInvoiceItems)
          ..where((t) => t.invoiceId.equals(invoice.id)))
        .get();

    // What was really taken at the sale: split cash vs electronic so each
    // tender is refunded the same way it was collected.
    final cashAtSale = await _cashTakenAtSale(invoice.id);
    final electronicAtSale = await _electronicTakenAtSale(invoice.id);
    // The AR the sale created (cash + credit applied = paid, rest = debt).
    final arCreated = invoice.totalPiasters - cashAtSale - electronicAtSale;
    // Refund each tender the way it was received: cash as cash, electronic as
    // electronic. Default the refund method to the original tender.
    final cashRefund = cashAtSale;
    final electronicRefund = electronicAtSale;
    final effectiveRefundMethod =
        request.refundPaymentMethod == 'cash' && cashAtSale == 0
            ? await _defaultRefundMethod(invoice.id)
            : request.refundPaymentMethod;
    final balanceReduced = invoice.customerId == null ? 0 : arCreated;
    final restoredStock =
        items.fold<int>(0, (sum, item) => sum + item.qtyThousandths);

    // Mirror the original Owner journal, when present.
    JournalEntrySpec? originalEntry;
    final entry = await (db.select(db.localJournalEntries)
          ..where((t) =>
              t.referenceId.equals(invoice.id) &
              t.referenceType.equals('sale')))
        .getSingleOrNull();
    if (entry != null) {
      final lines = await (db.select(db.localJournalLines)
            ..where((t) => t.entryId.equals(entry.id)))
          .get();
      if (lines.isNotEmpty) {
        originalEntry = JournalEntrySpec(
          description: entry.description ?? 'فاتورة مبيعات',
          lines: [
            for (final line in lines)
              JournalLineSpec(
                accountCode: line.accountCode,
                branchId: invoice.branchId,
                debitPiasters: line.debitPiasters,
                creditPiasters: line.creditPiasters,
                partyId: line.partyId,
                partyType: line.partyType,
              ),
          ],
        );
      }
    }
    final reversalEntry = originalEntry == null
        ? null
        : journalEngine.buildDocumentReversal(
            original: originalEntry,
            reversalDescription:
                'إلغاء فاتورة ${invoice.invoiceNumber}',
          );

    final ledger = LocalStockDeltaLedger(db);
    final reversalNumber = 'CANCEL-${invoice.invoiceNumber}';
    late String shiftId;
    final entryId = newId();

    await db.transaction(() async {
      shiftId = (await LocalCashboxShiftResolver(db, newId: newId).resolveOrOpen(
        branchId: request.branchId,
        employeeId: request.employeeId,
        at: request.clientCreatedAt,
      ))
          .id;

      // Re-fetch the invoice inside the transaction and re-validate all
      // concurrency-sensitive conditions before making any changes.
      final freshInvoice = await (db.select(db.localSalesInvoices)
            ..where((t) => t.id.equals(invoice.id)))
          .getSingle();
      if (freshInvoice.status != 'posted') {
        throw const CancelValidationException(
          'لا يمكن إلغاء فاتورة غير مرحّلة.',
        );
      }
      final alreadyReversed = await (db.select(db.localSalesInvoices)
            ..where((t) => t.reversalOf.equals(freshInvoice.id)))
          .getSingleOrNull();
      if (alreadyReversed != null) {
        throw const CancelValidationException('الفاتورة ملغاة بالفعل.');
      }
      final existingReturns = await (db.select(db.localSalesReturns)
            ..where((t) =>
                t.originalInvoiceId.equals(freshInvoice.id) &
                t.status.equals('posted')))
          .get();
      if (existingReturns.isNotEmpty) {
        throw const CancelValidationException(
          'لا يمكن إلغاء فاتورة عليها استرجاعات. ألغِ الاسترجاع أولاً.',
        );
      }
      final txCollections = await allocatedToInvoice(db, freshInvoice.id);
      if (txCollections > 0) {
        throw const CancelValidationException(
          'الفاتورة عليها تحصيلات. لا يمكن إلغاؤها قبل معالجة التحصيلات.',
        );
      }

      // Counter-document with mirrored (negative) totals.
      await db.into(db.localSalesInvoices).insert(
            LocalSalesInvoicesCompanion.insert(
              id: request.reversalInvoiceId,
              clientTxUuid: request.clientTxUuid,
              invoiceNumber: reversalNumber,
              branchId: invoice.branchId,
              customerId: Value(invoice.customerId),
              employeeId: Value(request.employeeId),
              saleType: const Value('reversal'),
              status: const Value('posted'),
              subtotalPiasters: Value(-invoice.subtotalPiasters),
              discountPiasters: Value(-invoice.discountPiasters),
              taxPiasters: Value(-invoice.taxPiasters),
              totalPiasters: -invoice.totalPiasters,
              paidPiasters: -(cashRefund + electronicRefund),
              remainingPiasters: Value(-arCreated),
              reversalOf: Value(invoice.id),
              clientCreatedAt: request.clientCreatedAt.toUtc(),
            ),
          );

      for (final item in items) {
        await db.into(db.localStockMovements).insert(
              LocalStockMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: request.clientTxUuid,
                documentLineId: Value(item.id),
                branchId: invoice.branchId,
                productId: item.productId,
                deltaQtyThousandths: item.qtyThousandths,
                movementType: const Value('invoice_cancel'),
                referenceId: request.reversalInvoiceId,
                createdAt: request.clientCreatedAt.toUtc(),
              ),
            );
        await ledger.applyDelta(
          txUuid: request.clientTxUuid,
          branchId: invoice.branchId,
          productId: item.productId,
          qtyDeltaThousandths: item.qtyThousandths,
        );
      }

      if (cashRefund > 0) {
        await db.into(db.localCashboxMovements).insert(
              LocalCashboxMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: Value(request.clientTxUuid),
                branchId: Value(request.branchId),
                shiftId: Value(shiftId),
                employeeId: Value(request.employeeId),
                paymentMethod: Value(effectiveRefundMethod),
                direction: const Value('out'),
                amountPiasters: Value(cashRefund),
                sourceType: const Value('invoice_cancel'),
                sourceId: Value(request.reversalInvoiceId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
      }
      if (electronicRefund > 0) {
        await db.into(db.localCashboxMovements).insert(
              LocalCashboxMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: Value(request.clientTxUuid),
                branchId: Value(request.branchId),
                shiftId: Value(shiftId),
                employeeId: Value(request.employeeId),
                paymentMethod: Value(effectiveRefundMethod),
                direction: const Value('out'),
                amountPiasters: Value(electronicRefund),
                sourceType: const Value('invoice_cancel'),
                sourceId: Value(request.reversalInvoiceId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
      }

      if (balanceReduced > 0) {
        final customer = await (db.select(db.localCustomers)
              ..where((t) => t.id.equals(invoice.customerId!)))
            .getSingleOrNull();
        if (customer != null) {
          // No clamp: an existing credit must be restored exactly.
          await db.customUpdate(
            'update local_customers set balance_piasters = balance_piasters - ? where id = ?',
            variables: [
              Variable.withInt(balanceReduced),
              Variable.withString(customer.id),
            ],
            updates: {db.localCustomers},
          );
          await (db.update(db.localCustomers)
                ..where((t) => t.id.equals(customer.id)))
              .write(
            LocalCustomersCompanion(
              lastActivityAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );
        }
      }

      // Keep the plan rows for audit trail; mark them voided.
      await (db.update(db.localInstallmentSchedules)
            ..where((t) => t.invoiceId.equals(invoice.id)))
          .write(
        const LocalInstallmentSchedulesCompanion(
          status: Value('voided'),
        ),
      );

      // Optimistic status transition: only reverse if still 'posted', so a
      // concurrent cancel cannot double-refund or double-restore stock.
      final statusUpdated = await (db.update(db.localSalesInvoices)
            ..where((t) => t.id.equals(invoice.id) &
                t.status.equals('posted')))
          .write(
        const LocalSalesInvoicesCompanion(
          status: Value('reversed'),
          remainingPiasters: Value(0),
        ),
      );
      if (statusUpdated == 0) {
        throw const CancelValidationException(
          'تم إلغاء الفاتورة بالفعل بواسطة عملية أخرى.',
        );
      }

      if (request.isOwnerDevice && reversalEntry != null) {
        await db.into(db.localJournalEntries).insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(invoice.branchId),
                referenceType: const Value('reversal'),
                referenceId: Value(request.reversalInvoiceId),
                description: Value(reversalEntry.description),
                createdBy: Value(request.employeeId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
        for (final line in reversalEntry.lines) {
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

      // The sale credited the plumber/driver accounts; a cancellation must
      // take those payables back out.
      final serviceRows = await (db.select(db.localSalesInvoiceServices)
            ..where((t) => t.invoiceId.equals(invoice.id)))
          .get();
      for (final row in serviceRows) {
        if (row.serviceType == 'plumber' && row.plumberId != null) {
          await db.customUpdate(
            'update local_plumbers '
            'set balance_piasters = balance_piasters - ? where id = ?',
            variables: [
              Variable.withInt(row.amountPiasters),
              Variable.withString(row.plumberId!),
            ],
            updates: {db.localPlumbers},
          );
        } else if (row.serviceType == 'delivery' && row.driverId != null) {
          await db.customUpdate(
            'update local_drivers '
            'set balance_piasters = balance_piasters - ? where id = ?',
            variables: [
              Variable.withInt(row.amountPiasters),
              Variable.withString(row.driverId!),
            ],
            updates: {db.localDrivers},
          );
        }
      }

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              dependsOnTxUuid: Value(invoice.clientTxUuid),
              eventType: 'sync_document_reversal',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_original_invoice_id': invoice.id,
                'p_reversal_invoice_id': request.reversalInvoiceId,
                'p_branch_id': invoice.branchId,
                'p_reason': request.reason,
                'p_refund_payment_method': request.refundPaymentMethod,
                'p_client_created_at':
                    request.clientCreatedAt.toUtc().toIso8601String(),
                'p_sync_protocol_version': 1,
              }),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return PosInvoiceCancelResult(
      reversalInvoiceId: request.reversalInvoiceId,
      reversalInvoiceNumber: reversalNumber,
      cashRefundPiasters: cashRefund,
      electronicRefundPiasters: electronicRefund,
      customerBalanceReducedPiasters: balanceReduced,
      restoredStockThousandths: restoredStock,
      journal: reversalEntry,
    );
  }
}
