import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/phase2_rules.dart' show addCalendarMonths;
import 'invoice_balance_ledger.dart';

class InstallmentPlanRequest {
  final String invoiceId;
  final String customerId;
  final String branchId;
  final int count;
  final DateTime firstDueDate;
  final String employeeId;
  final DateTime createdAt;

  /// Defaults to the invoice's remaining amount.
  final int? totalPiasters;

  const InstallmentPlanRequest({
    required this.invoiceId,
    required this.customerId,
    required this.branchId,
    required this.count,
    required this.firstDueDate,
    required this.employeeId,
    required this.createdAt,
    this.totalPiasters,
  });
}

class InstallmentPlanResult {
  final String invoiceId;
  final int totalPiasters;
  final List<LocalInstallmentSchedule> rows;

  const InstallmentPlanResult({
    required this.invoiceId,
    required this.totalPiasters,
    required this.rows,
  });
}

/// Unpaid installments of one customer, overdue ones included.
class CustomerInstallments {
  final List<LocalInstallmentSchedule> pending;
  final List<LocalInstallmentSchedule> paid;
  final int pendingRemainingPiasters;
  final int overdueRemainingPiasters;

  const CustomerInstallments({
    required this.pending,
    required this.paid,
    required this.pendingRemainingPiasters,
    required this.overdueRemainingPiasters,
  });
}

/// Installment schedules: a plan over an invoice's remaining amount, and the
/// earliest-first allocation of collections into the plan rows.
class InstallmentService {
  final Phase1Database db;
  final String Function() newId;

  InstallmentService({required this.db, String Function()? newId})
    : newId = newId ?? (() => const Uuid().v4());

  static int remainingOf(LocalInstallmentSchedule row) =>
      max(0, row.amountPiasters - row.paidPiasters);

  Future<InstallmentPlanResult> createPlan(
    InstallmentPlanRequest request,
  ) async {
    if (request.count <= 0) {
      throw const ValidationFailure('عدد الأقساط يجب أن يكون أكبر من صفر.');
    }
    final invoice = await (db.select(
      db.localSalesInvoices,
    )..where((t) => t.id.equals(request.invoiceId))).getSingleOrNull();
    if (invoice == null) {
      throw const ValidationFailure('الفاتورة غير موجودة.');
    }
    if (invoice.status != 'posted') {
      throw const ValidationFailure('لا يمكن تقسيط فاتورة غير مرحّلة.');
    }
    if (invoice.customerId != request.customerId) {
      throw const ValidationFailure('الفاتورة لا تخص هذا العميل.');
    }
    final at = request.createdAt.toUtc();
    final tx = newId();
    int? planTotalHolder;

    await db.transaction(() async {
      // Re-fetch invoice and re-derive open amount inside the transaction so a
      // concurrent collection cannot leave us with a plan on a fully-paid invoice.
      final freshInvoice = await (db.select(db.localSalesInvoices)
            ..where((t) => t.id.equals(request.invoiceId)))
          .getSingle();
      if (freshInvoice.status != 'posted') {
        throw const ValidationFailure('لا يمكن تقسيط فاتورة غير مرحّلة.');
      }
      if (freshInvoice.customerId != request.customerId) {
        throw const ValidationFailure('الفاتورة لا تخص هذا العميل.');
      }
      final open = await openAmountOf(db, freshInvoice);
      if (open <= 0) {
        throw const ValidationFailure('الفاتورة مسددة بالكامل.');
      }
      final planTotal = request.totalPiasters ?? open;
      planTotalHolder = planTotal;
      if (planTotal <= 0 || planTotal > open) {
        throw const ValidationFailure('مبلغ الأقساط يجب أن يكون داخل المتبقي.');
      }
      final planBase = planTotal ~/ request.count;
      if (planBase <= 0) {
        throw const ValidationFailure('قيمة القسط أقل من الحد الأدنى.');
      }

      final existing =
          await (db.select(db.localInstallmentSchedules)..where(
                (t) =>
                    t.invoiceId.equals(request.invoiceId) &
                    t.status.isIn(const ['pending', 'partial']),
              ))
              .get();
      if (existing.isNotEmpty) {
        throw const ValidationFailure('هناك خطة أقساط موجودة لهذه الفاتورة بالفعل.');
      }
      for (var i = 0; i < request.count; i++) {
        final amount = i == request.count - 1
            ? planTotal - planBase * (request.count - 1)
            : planBase;
        final due = addCalendarMonths(request.firstDueDate, i);
        await db
            .into(db.localInstallmentSchedules)
            .insert(
              LocalInstallmentSchedulesCompanion.insert(
                id: newId(),
                invoiceId: Value(request.invoiceId),
                branchId: Value(request.branchId),
                customerId: Value(request.customerId),
                installmentNo: Value(i + 1),
                dueDate: Value(due),
                amountPiasters: Value(amount),
              ),
            );
      }
      await db
          .into(db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: tx,
              eventType: 'sync_installments',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': tx,
                'p_invoice_id': request.invoiceId,
                'p_customer_id': request.customerId,
                'p_branch_id': request.branchId,
                'p_employee_id': request.employeeId,
                'p_total_piasters': planTotal,
                'p_client_created_at': at.toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_items': [
                  for (var i = 0; i < request.count; i++)
                    {
                      'installment_no': i + 1,
                      'due_date': addCalendarMonths(
                        request.firstDueDate,
                        i,
                      ).toIso8601String(),
                      'amount_piasters':
                          i == request.count - 1
                              ? planTotal - planBase * (request.count - 1)
                              : planBase,
                    },
                ],
              }),
              createdAt: at,
            ),
          );
    });

    final rows =
        await (db.select(db.localInstallmentSchedules)
              ..where((t) => t.invoiceId.equals(request.invoiceId))
              ..orderBy([(t) => OrderingTerm.asc(t.installmentNo)]))
            .get();
    return InstallmentPlanResult(
      invoiceId: request.invoiceId,
      totalPiasters: planTotalHolder!,
      rows: rows,
    );
  }

  /// Applies a collection to the invoice's pending installments, earliest
  /// first. Must be called inside the caller's cash transaction.
  Future<int> allocateForInvoice({
    required String invoiceId,
    required int amountPiasters,
  }) async {
    if (amountPiasters <= 0) return 0;
    final rows =
        await (db.select(db.localInstallmentSchedules)
              ..where(
                (t) =>
                    t.invoiceId.equals(invoiceId) &
                    t.status.isIn(const ['pending', 'partial']),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.installmentNo)]))
            .get();
    var left = amountPiasters;
    for (final row in rows) {
      if (left <= 0) break;
      final open = remainingOf(row);
      if (open <= 0) continue;
      final take = min(left, open);
      final paid = row.paidPiasters + take;
      final status = paid <= 0
          ? 'pending'
          : (paid >= row.amountPiasters ? 'paid' : 'partial');
      await (db.update(
        db.localInstallmentSchedules,
      )..where((t) => t.id.equals(row.id))).write(
        LocalInstallmentSchedulesCompanion(
          paidPiasters: Value(paid),
          status: Value(status),
        ),
      );
      left -= take;
    }
    return amountPiasters - left;
  }

  Future<CustomerInstallments> forCustomer(
    String customerId, {
    DateTime? now,
  }) async {
    final at = (now ?? DateTime.now()).toUtc();
    final rows =
        await (db.select(db.localInstallmentSchedules)
              ..where((t) => t.customerId.equals(customerId))
              ..orderBy([(t) => OrderingTerm.asc(t.dueDate)]))
            .get();
    final pending = rows
        .where((row) => row.status == 'pending' || row.status == 'partial')
        .toList();
    final paid = rows.where((row) => row.status == 'paid').toList();
    return CustomerInstallments(
      pending: pending,
      paid: paid,
      pendingRemainingPiasters: pending.fold(
        0,
        (sum, row) => sum + remainingOf(row),
      ),
      overdueRemainingPiasters: pending
          .where((row) => row.dueDate != null && row.dueDate!.isBefore(at))
          .fold(0, (sum, row) => sum + remainingOf(row)),
    );
  }

  /// Pending installments across the branch, overdue first.
  Future<List<LocalInstallmentSchedule>> pendingForBranch(String branchId) {
    return (db.select(db.localInstallmentSchedules)
          ..where(
            (t) =>
                t.branchId.equals(branchId) &
                t.status.isIn(const ['pending', 'partial']),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.dueDate)]))
        .get();
  }
}
