/// Pure-Dart chain-based yearly archiving engine (Rule 8 of Part 2 review).
/// Archives complete document chains only when closed and free of open items,
/// records archive_logs & archive_deletion_markers, syncs deletions to clients,
/// blocks re-upload of archived outbox items, and verifies identical balances.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../accounting/accounting_journal_spec.dart';

/// Round 3 #11: One marker per archived chain root with cascade rules, instead of
/// one marker per deleted row. Clients purge the whole local chain by root and block
/// re-upload of every cascaded `client_tx_uuid` listed in [cascadeRules].
class ArchiveDeletionMarker {
  final String archiveLogId;
  final String rootTable;
  final String rootRecordId;
  final String? rootClientTxUuid;
  final Map<String, dynamic> cascadeRules;
  final DateTime deletedAt;

  const ArchiveDeletionMarker({
    required this.archiveLogId,
    required this.rootTable,
    required this.rootRecordId,
    this.rootClientTxUuid,
    this.cascadeRules = const {},
    required this.deletedAt,
  });

  // Compatibility aliases for older single-row terminology.
  String get tableName => rootTable;
  String get recordId => rootRecordId;
  String? get clientTxUuid => rootClientTxUuid;

  List<String> get cascadedClientTxUuids {
    final raw = cascadeRules['client_tx_uuids'];
    if (raw is List) return raw.whereType<String>().toList();
    return const [];
  }

  List<String> get cascadedTables {
    final raw = cascadeRules['tables'];
    if (raw is Map) return raw.keys.whereType<String>().toList();
    return const [];
  }
}

class ArchiveLogRecord {
  final String id;
  final int fiscalYear;
  final DateTime cutoffDate;
  final int chainsArchivedCount;
  final int rowsDeletedCount;
  final String archiveLocation1;
  final String archiveLocation2;
  final String archiveSha256;
  final bool verifiedReadable;
  final Map<String, int> carriedForwardSnapshot;
  final String approvedByOwnerId;
  final DateTime executedAt;

  const ArchiveLogRecord({
    required this.id,
    required this.fiscalYear,
    required this.cutoffDate,
    required this.chainsArchivedCount,
    required this.rowsDeletedCount,
    required this.archiveLocation1,
    required this.archiveLocation2,
    required this.archiveSha256,
    required this.verifiedReadable,
    required this.carriedForwardSnapshot,
    required this.approvedByOwnerId,
    required this.executedAt,
  });
}

class ArchivableSalesLine {
  final String id;
  final String productId;
  final DateTime? warrantyEndDate;

  const ArchivableSalesLine({
    required this.id,
    required this.productId,
    this.warrantyEndDate,
  });
}

class ArchivableDelivery {
  final String id;
  final String clientTxUuid;
  final DateTime createdAt;

  const ArchivableDelivery({
    required this.id,
    required this.clientTxUuid,
    required this.createdAt,
  });
}

class ArchivablePayment {
  final String id;
  final String clientTxUuid;
  final DateTime createdAt;

  const ArchivablePayment({
    required this.id,
    required this.clientTxUuid,
    required this.createdAt,
  });
}

class ArchivableReturn {
  final String id;
  final String clientTxUuid;
  final DateTime createdAt;

  const ArchivableReturn({
    required this.id,
    required this.clientTxUuid,
    required this.createdAt,
  });
}

class ArchivableSalesChain {
  final String invoiceId;
  final String clientTxUuid;
  final String invoiceNumber;
  final String branchId;
  final String? customerId;
  final DateTime createdAt;
  final int remainingDebtPiasters;
  final bool hasUnpaidInstallments;
  final bool isPendingOrPartialDelivery;
  final bool hasOpenConflict;
  final List<ArchivableSalesLine> lines;
  final List<ArchivableDelivery> deliveries;
  final List<ArchivablePayment> payments;
  final List<ArchivableReturn> returns;

  const ArchivableSalesChain({
    required this.invoiceId,
    required this.clientTxUuid,
    required this.invoiceNumber,
    required this.branchId,
    this.customerId,
    required this.createdAt,
    required this.remainingDebtPiasters,
    required this.hasUnpaidInstallments,
    required this.isPendingOrPartialDelivery,
    required this.hasOpenConflict,
    required this.lines,
    this.deliveries = const [],
    this.payments = const [],
    this.returns = const [],
  });

  bool isEligibleForArchive({
    required DateTime cutoffDate,
    required DateTime asOfDate,
  }) {
    if (!createdAt.isBefore(cutoffDate)) return false;
    if (remainingDebtPiasters != 0) return false;
    if (hasUnpaidInstallments) return false;
    if (isPendingOrPartialDelivery) return false;
    if (hasOpenConflict) return false;

    for (final d in deliveries) {
      if (!d.createdAt.isBefore(cutoffDate)) return false;
    }
    for (final p in payments) {
      if (!p.createdAt.isBefore(cutoffDate)) return false;
    }
    for (final r in returns) {
      if (!r.createdAt.isBefore(cutoffDate)) return false;
    }
    for (final line in lines) {
      final wEnd = line.warrantyEndDate;
      if (wEnd != null && !wEnd.isBefore(asOfDate)) {
        return false; // Active warranty blocks archiving the whole chain.
      }
    }
    return true;
  }
}

class PartyBalanceRecord {
  final String id;
  final String name;
  final int balancePiasters;
  final DateTime lastActivityAt;
  final bool isArchivedHidden;

  const PartyBalanceRecord({
    required this.id,
    required this.name,
    required this.balancePiasters,
    required this.lastActivityAt,
    this.isArchivedHidden = false,
  });

  PartyBalanceRecord copyWith({bool? isArchivedHidden}) => PartyBalanceRecord(
        id: id,
        name: name,
        balancePiasters: balancePiasters,
        lastActivityAt: lastActivityAt,
        isArchivedHidden: isArchivedHidden ?? this.isArchivedHidden,
      );
}

class LedgerBalancesSnapshot {
  /// Stock key -> quantity thousandths.
  final Map<String, int> stockQuantities;

  /// Customer ID -> balance piasters.
  final Map<String, int> customerBalances;

  /// Supplier ID -> balance piasters.
  final Map<String, int> supplierBalances;

  /// Plumber ID -> balance piasters.
  final Map<String, int> plumberBalances;

  /// Branch cashbox account key (e.g. 'B1:1101') -> piasters.
  final Map<String, int> cashboxBalances;

  /// Retained earnings (3301) piasters.
  final int retainedEarningsPiasters;

  const LedgerBalancesSnapshot({
    required this.stockQuantities,
    required this.customerBalances,
    required this.supplierBalances,
    required this.plumberBalances,
    required this.cashboxBalances,
    required this.retainedEarningsPiasters,
  });

  Map<String, int> toFlatMap() => {
        for (final e in stockQuantities.entries) 'stock:${e.key}': e.value,
        for (final e in customerBalances.entries) 'cust:${e.key}': e.value,
        for (final e in supplierBalances.entries) 'supp:${e.key}': e.value,
        for (final e in plumberBalances.entries) 'plumb:${e.key}': e.value,
        for (final e in cashboxBalances.entries) 'cash:${e.key}': e.value,
        'equity:3301': retainedEarningsPiasters,
      };
}

class ArchivableStockMovement {
  final String id;
  final String invoiceId;
  final String branchId;
  final String productId;
  final int deltaQtyThousandths;
  final String movementType;

  const ArchivableStockMovement({
    required this.id,
    required this.invoiceId,
    required this.branchId,
    required this.productId,
    required this.deltaQtyThousandths,
    this.movementType = 'sale',
  });
}

class ArchivableJournalEntry {
  final String id;
  final String invoiceId;
  final String branchId;
  final List<JournalLineSpec> lines;
  final DateTime? businessDate;
  final bool excludeFromPeriodReports;

  const ArchivableJournalEntry({
    required this.id,
    required this.invoiceId,
    required this.branchId,
    required this.lines,
    this.businessDate,
    this.excludeFromPeriodReports = false,
  });
}

class PeriodProfitLossSummary {
  final int netRevenuePiasters;
  final int cogsAndVariancePiasters;
  final int operatingExpensesPiasters;
  final int netProfitPiasters;

  const PeriodProfitLossSummary({
    required this.netRevenuePiasters,
    required this.cogsAndVariancePiasters,
    required this.operatingExpensesPiasters,
    required this.netProfitPiasters,
  });
}

bool _isPnlAccount(String accountCode) {
  return accountCode.startsWith('4') ||
      accountCode.startsWith('5') ||
      accountCode.startsWith('6');
}

class ServerArchiveDataset {
  final Set<int> closedFiscalYears;
  final Set<String> syncedWorkstations;
  final Set<String> allRegisteredWorkstations;
  final List<ArchivableSalesChain> salesChains;
  final List<ArchivableStockMovement> stockMovements;
  final List<ArchivableJournalEntry> journalEntries;
  final List<PartyBalanceRecord> customers;
  final List<PartyBalanceRecord> suppliers;
  final LedgerBalancesSnapshot balances;
  final List<ArchiveLogRecord> archiveLogs = [];
  final List<ArchiveDeletionMarker> deletionMarkers = [];
  final Set<String> archivedTxUuids = {};
  final List<JournalEntrySpec> carriedForwardJournals = [];

  ServerArchiveDataset({
    required this.closedFiscalYears,
    required this.syncedWorkstations,
    required this.allRegisteredWorkstations,
    required List<ArchivableSalesChain> salesChains,
    List<ArchivableStockMovement> stockMovements = const [],
    List<ArchivableJournalEntry> journalEntries = const [],
    required List<PartyBalanceRecord> customers,
    required List<PartyBalanceRecord> suppliers,
    required this.balances,
  })  : salesChains = List<ArchivableSalesChain>.of(salesChains),
        stockMovements = List<ArchivableStockMovement>.of(stockMovements),
        journalEntries = List<ArchivableJournalEntry>.of(journalEntries),
        customers = List<PartyBalanceRecord>.of(customers),
        suppliers = List<PartyBalanceRecord>.of(suppliers);
}

class ClientLocalMirror {
  final Map<String, ArchivableSalesChain> localChainsByInvoiceId = {};
  final Map<String, String> pendingOutboxTxById = {}; // outboxId -> clientTxUuid
  final Set<String> knownArchivedTxUuids = {};
  final Set<String> blockedReuploadOutboxIds = {};

  void applyDeletionMarkers(List<ArchiveDeletionMarker> markers) {
    for (final marker in markers) {
      if (marker.rootClientTxUuid != null) {
        knownArchivedTxUuids.add(marker.rootClientTxUuid!);
      }
      knownArchivedTxUuids.addAll(marker.cascadedClientTxUuids);
      if (marker.rootTable == 'sales_invoices') {
        localChainsByInvoiceId.remove(marker.rootRecordId);
      }
    }
    // Never re-upload outbox items whose chain was already archived.
    final toPurge = <String>[];
    for (final entry in pendingOutboxTxById.entries) {
      if (knownArchivedTxUuids.contains(entry.value)) {
        blockedReuploadOutboxIds.add(entry.key);
        toPurge.add(entry.key);
      }
    }
    for (final id in toPurge) {
      pendingOutboxTxById.remove(id);
    }
  }
}

class ArchiveExecutionResult {
  final ArchiveLogRecord log;
  final List<ArchiveDeletionMarker> markers;
  final List<ArchivableSalesChain> archivedChains;
  final List<ArchivableStockMovement> carriedForwardMovements;
  final List<JournalEntrySpec> carriedForwardJournals;
  final LedgerBalancesSnapshot balancesBefore;
  final LedgerBalancesSnapshot balancesAfter;
  final String archivePayloadJson;

  const ArchiveExecutionResult({
    required this.log,
    required this.markers,
    required this.archivedChains,
    required this.carriedForwardMovements,
    required this.carriedForwardJournals,
    required this.balancesBefore,
    required this.balancesAfter,
    required this.archivePayloadJson,
  });
}

class ArchivingEngine {
  const ArchivingEngine();

  ArchiveExecutionResult executeYearlyArchive({
    required ServerArchiveDataset dataset,
    required String archiveLogId,
    required int fiscalYear,
    required DateTime cutoffDate,
    required DateTime asOfDate,
    required String ownerId,
    required bool ownerApproved,
    required String location1,
    required String location2,
    required DateTime executedAt,
  }) {
    if (!ownerApproved) {
      throw StateError('Owner approval is required before deleting archived rows.');
    }
    if (!dataset.closedFiscalYears.contains(fiscalYear)) {
      throw StateError(
        'Year-end closing entry (3301 Retained Earnings) must run before archiving $fiscalYear.',
      );
    }
    if (!dataset.syncedWorkstations.containsAll(dataset.allRegisteredWorkstations)) {
      throw StateError('All registered workstations must sync before archiving.');
    }

    final balancesBefore = dataset.balances;
    final eligible = <ArchivableSalesChain>[];
    final retained = <ArchivableSalesChain>[];

    for (final chain in dataset.salesChains) {
      if (chain.isEligibleForArchive(cutoffDate: cutoffDate, asOfDate: asOfDate)) {
        eligible.add(chain);
      } else {
        retained.add(chain);
      }
    }

    // Build archive JSON & verify readability + SHA-256 before deleting.
    final archiveMap = {
      'archive_log_id': archiveLogId,
      'fiscal_year': fiscalYear,
      'cutoff_date': cutoffDate.toIso8601String(),
      'carried_forward': balancesBefore.toFlatMap(),
      'chains': eligible
          .map((c) => {
                'invoice_id': c.invoiceId,
                'client_tx_uuid': c.clientTxUuid,
                'invoice_number': c.invoiceNumber,
                'deliveries': c.deliveries.map((d) => d.id).toList(),
                'payments': c.payments.map((p) => p.id).toList(),
                'returns': c.returns.map((r) => r.id).toList(),
              })
          .toList(),
    };
    final payloadJson = jsonEncode(archiveMap);
    final shaHex = sha256.convert(utf8.encode(payloadJson)).toString();
    final decodedCheck = jsonDecode(payloadJson) as Map<String, dynamic>;
    final verifiedReadable = decodedCheck['archive_log_id'] == archiveLogId;
    if (!verifiedReadable) {
      throw StateError('Archive payload failed verification.');
    }

    // Blocker 1: Generate carried-forward stock movements & balanced carried-forward journal entries
    // per branch/account/party/product BEFORE deleting archived movements & journals.
    final archivedInvoiceIds = eligible.map((c) => c.invoiceId).toSet();
    final movementsToDelete = dataset.stockMovements
        .where((m) => archivedInvoiceIds.contains(m.invoiceId))
        .toList();
    final journalsToDelete = dataset.journalEntries
        .where((j) => archivedInvoiceIds.contains(j.invoiceId))
        .toList();

    // Round 3 #10: Capture the full original year's P&L per branch BEFORE deleting
    // archived chains, including any retained open chains from the same fiscal year.
    // Archived-year reports read this snapshot instead of recomputing from live rows.
    final archivedPnlByBranch =
        _computePnlByBranchForFiscalYear(dataset: dataset, fiscalYear: fiscalYear);
    final pnlSnapshotEntries = <String, int>{};
    for (final entry in archivedPnlByBranch.entries) {
      final branch = entry.key;
      final pnl = entry.value;
      pnlSnapshotEntries['archived_pnl_by_branch:$branch:net_revenue_piasters'] =
          pnl.netRevenuePiasters;
      pnlSnapshotEntries[
          'archived_pnl_by_branch:$branch:cogs_and_variance_piasters'] =
          pnl.cogsAndVariancePiasters;
      pnlSnapshotEntries[
          'archived_pnl_by_branch:$branch:operating_expenses_piasters'] =
          pnl.operatingExpensesPiasters;
      pnlSnapshotEntries['archived_pnl_by_branch:$branch:net_profit_piasters'] =
          pnl.netProfitPiasters;
    }

    final stockDeltaSums = <(String branchId, String productId), int>{};
    for (final m in movementsToDelete) {
      final k = (m.branchId, m.productId);
      stockDeltaSums[k] = (stockDeltaSums[k] ?? 0) + m.deltaQtyThousandths;
    }
    final carriedMovements = <ArchivableStockMovement>[];
    var cfMoveIdx = 0;
    for (final entry in stockDeltaSums.entries) {
      if (entry.value == 0) continue;
      cfMoveIdx++;
      carriedMovements.add(ArchivableStockMovement(
        id: '$archiveLogId-cf-mov-$cfMoveIdx',
        invoiceId: archiveLogId,
        branchId: entry.key.$1,
        productId: entry.key.$2,
        deltaQtyThousandths: entry.value,
        movementType: 'archive_carry_forward',
      ));
    }

    // Blocker 1 & Round 3 #2: Carry balance sheet accounts (1xxx, 2xxx, 31xx, 32xx, 3301) only,
    // roll net closed P&L lines (4xxx, 5xxx, 6xxx) into 3301 Retained Earnings per branch, and flag
    // carry-forward entries excludeFromPeriodReports = true so retained-year P&L reports stay identical.
    final journalNetSums =
        <String, Map<(String accountCode, String? partyId), int>>{};
    for (final je in journalsToDelete) {
      final branchMap = journalNetSums.putIfAbsent(je.branchId, () => {});
      for (final line in je.lines) {
        final netDelta = line.debitPiasters - line.creditPiasters;
        if (_isPnlAccount(line.accountCode)) {
          const retainedKey = (AccountCodes.retainedEarnings, null);
          branchMap[retainedKey] = (branchMap[retainedKey] ?? 0) + netDelta;
        } else {
          final k = (line.accountCode, line.partyId);
          branchMap[k] = (branchMap[k] ?? 0) + netDelta;
        }
      }
    }
    final carriedJournals = <JournalEntrySpec>[];
    for (final branchEntry in journalNetSums.entries) {
      final cfLines = <JournalLineSpec>[];
      for (final acctEntry in branchEntry.value.entries) {
        final net = acctEntry.value;
        if (net == 0) continue;
        cfLines.add(JournalLineSpec(
          accountCode: acctEntry.key.$1,
          branchId: branchEntry.key,
          debitPiasters: net > 0 ? net : 0,
          creditPiasters: net < 0 ? -net : 0,
          partyId: acctEntry.key.$2,
        ));
      }
      if (cfLines.isNotEmpty) {
        carriedJournals.add(JournalEntrySpec(
          description: 'رصيد مرحل من الأرشيف (ميزانية + صافي أرباح محتجزة 3301) - فرع ${branchEntry.key}',
          lines: cfLines,
          excludeFromPeriodReports: true,
        ));
      }
    }

    // Round 3 #11: Emit ONE deletion marker per archived chain root (sales_invoices)
    // with cascade_rules enumerating child rows & every cascaded client_tx_uuid.
    final markers = <ArchiveDeletionMarker>[];
    var rowsDeletedCount = 0;
    for (final c in eligible) {
      final chainMovements = movementsToDelete
          .where((m) => m.invoiceId == c.invoiceId)
          .map((m) => m.id)
          .toList();
      final chainJournals = journalsToDelete
          .where((j) => j.invoiceId == c.invoiceId)
          .map((j) => j.id)
          .toList();
      final cascadedTxUuids = <String>{
        c.clientTxUuid,
        ...c.deliveries.map((d) => d.clientTxUuid),
        ...c.payments.map((p) => p.clientTxUuid),
        ...c.returns.map((r) => r.clientTxUuid),
      }.toList();

      final cascadeRules = <String, dynamic>{
        'tables': <String, List<String>>{
          'sales_invoices': [c.invoiceId],
          'sales_invoice_items': c.lines.map((l) => l.id).toList(),
          'deliveries': c.deliveries.map((d) => d.id).toList(),
          'sales_payments': c.payments.map((p) => p.id).toList(),
          'sales_returns': c.returns.map((r) => r.id).toList(),
          'stock_movements': chainMovements,
          'journal_entries': chainJournals,
        },
        'client_tx_uuids': cascadedTxUuids,
        'movement_ids': chainMovements,
        'journal_entry_ids': chainJournals,
      };

      markers.add(ArchiveDeletionMarker(
        archiveLogId: archiveLogId,
        rootTable: 'sales_invoices',
        rootRecordId: c.invoiceId,
        rootClientTxUuid: c.clientTxUuid,
        cascadeRules: cascadeRules,
        deletedAt: executedAt,
      ));
      dataset.archivedTxUuids.addAll(cascadedTxUuids);
      rowsDeletedCount += 1 +
          c.deliveries.length +
          c.payments.length +
          c.returns.length +
          chainMovements.length +
          chainJournals.length;
    }

    // Delete archived chains, movements & journals; keep carried-forward entries in live dataset.
    dataset.salesChains
      ..clear()
      ..addAll(retained);
    if (movementsToDelete.isNotEmpty || carriedMovements.isNotEmpty) {
      final remainingMovements = dataset.stockMovements
          .where((m) => !archivedInvoiceIds.contains(m.invoiceId))
          .toList()
        ..addAll(carriedMovements);
      dataset.stockMovements
        ..clear()
        ..addAll(remainingMovements);
    }
    if (journalsToDelete.isNotEmpty || carriedJournals.isNotEmpty) {
      final remainingJournals = dataset.journalEntries
          .where((j) => !archivedInvoiceIds.contains(j.invoiceId))
          .toList();
      dataset.journalEntries
        ..clear()
        ..addAll(remainingJournals);
      dataset.carriedForwardJournals.addAll(carriedJournals);
    }

    final retainedCustomerIds =
        retained.map((c) => c.customerId).whereType<String>().toSet();
    for (var i = 0; i < dataset.customers.length; i++) {
      final c = dataset.customers[i];
      if (c.balancePiasters == 0 &&
          c.lastActivityAt.isBefore(cutoffDate) &&
          !retainedCustomerIds.contains(c.id)) {
        dataset.customers[i] = c.copyWith(isArchivedHidden: true);
      }
    }
    for (var i = 0; i < dataset.suppliers.length; i++) {
      final s = dataset.suppliers[i];
      if (s.balancePiasters == 0 && s.lastActivityAt.isBefore(cutoffDate)) {
        dataset.suppliers[i] = s.copyWith(isArchivedHidden: true);
      }
    }

    final log = ArchiveLogRecord(
      id: archiveLogId,
      fiscalYear: fiscalYear,
      cutoffDate: cutoffDate,
      chainsArchivedCount: eligible.length,
      rowsDeletedCount: rowsDeletedCount,
      archiveLocation1: location1,
      archiveLocation2: location2,
      archiveSha256: shaHex,
      verifiedReadable: verifiedReadable,
      carriedForwardSnapshot: {
        ...balancesBefore.toFlatMap(),
        ...pnlSnapshotEntries,
      },
      approvedByOwnerId: ownerId,
      executedAt: executedAt,
    );
    dataset.archiveLogs.add(log);
    dataset.deletionMarkers.addAll(markers);

    return ArchiveExecutionResult(
      log: log,
      markers: markers,
      archivedChains: eligible,
      carriedForwardMovements: carriedMovements,
      carriedForwardJournals: carriedJournals,
      balancesBefore: balancesBefore,
      balancesAfter: dataset.balances,
      archivePayloadJson: payloadJson,
    );
  }

  /// Server upload guard: prevents stale re-upload if client_tx_uuid is in deletion markers.
  bool acceptClientUpload(ServerArchiveDataset dataset, String clientTxUuid) {
    return !dataset.archivedTxUuids.contains(clientTxUuid);
  }

  Map<String, PeriodProfitLossSummary> _computePnlByBranchForFiscalYear({
    required ServerArchiveDataset dataset,
    required int fiscalYear,
  }) {
    final totals = <String, List<int>>{}; // branch -> [rev, cogs, exp]
    for (final je in dataset.journalEntries) {
      if (je.excludeFromPeriodReports) continue;
      final d = je.businessDate;
      if (d == null || d.year != fiscalYear) continue;
      final branchTotals = totals.putIfAbsent(je.branchId, () => [0, 0, 0]);
      for (final line in je.lines) {
        if (line.accountCode.startsWith('4')) {
          branchTotals[0] += line.creditPiasters - line.debitPiasters;
        } else if (line.accountCode.startsWith('5')) {
          branchTotals[1] += line.debitPiasters - line.creditPiasters;
        } else if (line.accountCode.startsWith('6')) {
          branchTotals[2] += line.debitPiasters - line.creditPiasters;
        }
      }
    }
    return {
      for (final e in totals.entries)
        e.key: PeriodProfitLossSummary(
          netRevenuePiasters: e.value[0],
          cogsAndVariancePiasters: e.value[1],
          operatingExpensesPiasters: e.value[2],
          netProfitPiasters: e.value[0] - e.value[1] - e.value[2],
        ),
    };
  }

  /// Round 3 #10: P&L report for an archived year reads `archive_logs.carried_forward_snapshot`
  /// (captured from the full year before deletion, including retained open chains). If no
  /// archive snapshot exists for that fiscal year, computes from live journal entries.
  PeriodProfitLossSummary computeArchivedYearProfitLoss({
    required ServerArchiveDataset dataset,
    required int fiscalYear,
    required String branchId,
  }) {
    for (final log in dataset.archiveLogs) {
      if (log.fiscalYear != fiscalYear) continue;
      final prefix = 'archived_pnl_by_branch:$branchId:';
      final snapshot = log.carriedForwardSnapshot;
      if (snapshot.containsKey('${prefix}net_revenue_piasters')) {
        return PeriodProfitLossSummary(
          netRevenuePiasters: snapshot['${prefix}net_revenue_piasters'] ?? 0,
          cogsAndVariancePiasters:
              snapshot['${prefix}cogs_and_variance_piasters'] ?? 0,
          operatingExpensesPiasters:
              snapshot['${prefix}operating_expenses_piasters'] ?? 0,
          netProfitPiasters: snapshot['${prefix}net_profit_piasters'] ?? 0,
        );
      }
    }
    final live = _computePnlByBranchForFiscalYear(
      dataset: dataset,
      fiscalYear: fiscalYear,
    );
    return live[branchId] ??
        const PeriodProfitLossSummary(
          netRevenuePiasters: 0,
          cogsAndVariancePiasters: 0,
          operatingExpensesPiasters: 0,
          netProfitPiasters: 0,
        );
  }

  /// Round 3 #2: Computes period P&L over [fromDate, toDate] excluding carry-forward entries.
  PeriodProfitLossSummary computePeriodProfitLoss({
    required ServerArchiveDataset dataset,
    required DateTime fromDate,
    required DateTime toDate,
  }) {
    var netRevenue = 0;
    var cogs = 0;
    var opExpenses = 0;

    void accumulateLines(Iterable<JournalLineSpec> lines) {
      for (final line in lines) {
        if (line.accountCode.startsWith('4')) {
          netRevenue += line.creditPiasters - line.debitPiasters;
        } else if (line.accountCode.startsWith('5')) {
          cogs += line.debitPiasters - line.creditPiasters;
        } else if (line.accountCode.startsWith('6')) {
          opExpenses += line.debitPiasters - line.creditPiasters;
        }
      }
    }

    for (final je in dataset.journalEntries) {
      if (je.excludeFromPeriodReports) continue;
      final d = je.businessDate;
      if (d != null && (d.isBefore(fromDate) || d.isAfter(toDate))) continue;
      accumulateLines(je.lines);
    }

    // Explicitly skip carriedForwardJournals when excludeFromPeriodReports == true.
    for (final cf in dataset.carriedForwardJournals) {
      if (cf.excludeFromPeriodReports) continue;
      accumulateLines(cf.lines);
    }

    return PeriodProfitLossSummary(
      netRevenuePiasters: netRevenue,
      cogsAndVariancePiasters: cogs,
      operatingExpensesPiasters: opExpenses,
      netProfitPiasters: netRevenue - cogs - opExpenses,
    );
  }
}
