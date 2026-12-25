part of '../phase1_db.dart';

// Cashbox, payouts, owner-only accounting and audit tables (Part 2 §3.1-§3.3).

class LocalCashboxShifts extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get openedBy => text().nullable()();
  TextColumn get closedBy => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get mergedIntoShiftId => text().nullable()();
  IntColumn get openingCashPiasters => integer().withDefault(const Constant(0))();
  // Employee-visible opaque projection only; the split is Owner-only.
  IntColumn get ownerCashoutTotalPiasters => integer().withDefault(const Constant(0))();
  IntColumn get expectedCashPiasters => integer().nullable()();
  IntColumn get countedCashPiasters => integer().nullable()();
  IntColumn get differencePiasters => integer().nullable()();
  TextColumn get electronicTotalsJson => text().withDefault(const Constant('{}'))();
  BoolColumn get unsyncedPcsAcknowledged => boolean().withDefault(const Constant(false))();
  IntColumn get goodsSalesCollectedPiasters => integer().withDefault(const Constant(0))();
  IntColumn get servicesCollectedPiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get openedAt => dateTime().nullable()();
  DateTimeColumn get closedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalCashboxMovements extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get originalLocalShiftId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get paymentMethod => text().nullable()();
  TextColumn get direction => text().withDefault(const Constant('in'))();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  TextColumn get sourceType => text().nullable()();
  TextColumn get sourceId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalCashboxTransfers extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get transferNumber => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get direction => text()();
  TextColumn get paymentMethod => text().nullable()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalPlumberPayouts extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get payoutNumber => text().nullable()();
  TextColumn get plumberId => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get paymentMethod => text().nullable()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalDriverPayouts extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get payoutNumber => text().nullable()();
  TextColumn get driverId => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get invoiceId => text().nullable()();
  TextColumn get paymentMethod => text().nullable()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalExpenseCategories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().nullable()();
  BoolColumn get isConfidentialToOwner => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalExpenses extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get expenseDate => dateTime().nullable()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalOwnerWithdrawals extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get ownerId => text().nullable()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  TextColumn get paymentMethod => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalOwnerReimbursements extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get reimbursementNumber => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get ownerId => text().nullable()();
  TextColumn get paymentMethod => text().nullable()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get clientCreatedAt => dateTime().nullable()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalAccounts extends Table {
  TextColumn get code => text()();
  TextColumn get nameAr => text().nullable()();
  TextColumn get nameEn => text().nullable()();
  TextColumn get accountType => text().nullable()();
  TextColumn get normalSide => text().nullable()();

  @override
  Set<Column> get primaryKey => {code};
}

class LocalAccountingPeriods extends Table {
  TextColumn get yearMonth => text()();
  BoolColumn get isLocked => boolean().withDefault(const Constant(false))();
  TextColumn get lockedBy => text().nullable()();
  DateTimeColumn get lockedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {yearMonth};
}

class LocalFiscalYearClosings extends Table {
  IntColumn get fiscalYear => integer()();
  TextColumn get branchId => text()();
  TextColumn get closingEntryId => text().nullable()();
  TextColumn get originalClosingEntryId => text().nullable()();
  TextColumn get archiveLogId => text().nullable()();
  IntColumn get netProfitPiasters => integer().withDefault(const Constant(0))();
  TextColumn get closedBy => text().nullable()();
  DateTimeColumn get closedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {fiscalYear, branchId};
}

class LocalJournalEntries extends Table {
  TextColumn get id => text()();
  TextColumn get entryNumber => text().nullable()();
  TextColumn get branchId => text().nullable()();
  DateTimeColumn get businessDate => dateTime().nullable()();
  DateTimeColumn get postingDate => dateTime().nullable()();
  TextColumn get periodMonth => text().nullable()();
  TextColumn get referenceType => text().nullable()();
  TextColumn get referenceId => text().nullable()();
  TextColumn get description => text().nullable()();
  BoolColumn get isLatePeriodAdjustment => boolean().withDefault(const Constant(false))();
  BoolColumn get excludeFromPeriodReports => boolean().withDefault(const Constant(false))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalJournalLines extends Table {
  TextColumn get id => text()();
  TextColumn get entryId => text()();
  TextColumn get accountCode => text()();
  IntColumn get debitPiasters => integer().withDefault(const Constant(0))();
  IntColumn get creditPiasters => integer().withDefault(const Constant(0))();
  TextColumn get partyType => text().nullable()();
  TextColumn get partyId => text().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalOpeningBalances extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get direction => text().withDefault(const Constant('debit'))();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  IntColumn get quantityThousandths => integer().nullable()();
  IntColumn get unitCostPiasters => integer().nullable()();
  DateTimeColumn get effectiveDate => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalArchiveLogs extends Table {
  TextColumn get id => text()();
  IntColumn get fiscalYear => integer()();
  TextColumn get branchId => text()();
  DateTimeColumn get cutoffDate => dateTime().nullable()();
  IntColumn get chainsArchivedCount => integer().withDefault(const Constant(0))();
  IntColumn get rowsDeletedCount => integer().withDefault(const Constant(0))();
  TextColumn get archiveLocation1 => text().nullable()();
  TextColumn get archiveLocation2 => text().nullable()();
  TextColumn get archiveSha256 => text().nullable()();
  BoolColumn get verifiedReadable => boolean().withDefault(const Constant(false))();
  TextColumn get carriedForwardSnapshot => text().withDefault(const Constant('{}'))();
  TextColumn get approvedBy => text().nullable()();
  DateTimeColumn get executedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalArchiveDeletionMarkers extends Table {
  TextColumn get id => text()();
  TextColumn get archiveLogId => text()();
  TextColumn get rootTable => text()();
  TextColumn get rootRecordId => text()();
  TextColumn get rootClientTxUuid => text().nullable()();
  TextColumn get cascadeRules => text().withDefault(const Constant('{}'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSyncConflicts extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get conflictType => text()();
  TextColumn get branchId => text().nullable()();
  TextColumn get actorId => text().nullable()();
  TextColumn get payload => text().withDefault(const Constant('{}'))();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  TextColumn get resolutionNotes => text().nullable()();
  TextColumn get resolvedBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  DateTimeColumn get resolvedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalAuditLog extends Table {
  TextColumn get id => text()();
  TextColumn get actorId => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get action => text().nullable()();
  TextColumn get entityType => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get details => text().withDefault(const Constant('{}'))();
  DateTimeColumn get clientCreatedAt => dateTime().nullable()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
