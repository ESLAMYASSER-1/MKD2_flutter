part of '../phase1_db.dart';

// Inventory, transfer, purchase and supplier tables (Part 2 §3.1-§3.3).

class LocalStockMovementCosts extends Table {
  TextColumn get movementId => text()();
  IntColumn get unitCostPiasters => integer().withDefault(const Constant(0))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {movementId};
}

class LocalBranchTransfers extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get transferNumber => text().nullable()();
  TextColumn get fromBranchId => text().nullable()();
  TextColumn get toBranchId => text().nullable()();
  TextColumn get createdBy => text().nullable()();
  TextColumn get receivedBy => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('in_transit'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  BoolColumn get isAutoCrossBranchSale => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().nullable()();
  DateTimeColumn get receivedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalBranchTransferItems extends Table {
  TextColumn get id => text()();
  TextColumn get transferId => text()();
  TextColumn get productId => text().nullable()();
  IntColumn get quantityThousandths => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalBranchTransferItemCosts extends Table {
  TextColumn get transferItemId => text()();
  IntColumn get unitCostPiasters => integer().withDefault(const Constant(0))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {transferItemId};
}

class LocalInventoryAdjustments extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get docNumber => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get docType => text().withDefault(const Constant('adjustment'))();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdBy => text().nullable()();
  BoolColumn get isTimeUnverified => boolean().withDefault(const Constant(false))();
  DateTimeColumn get clientCreatedAt => dateTime().nullable()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalInventoryAdjustmentItems extends Table {
  TextColumn get id => text()();
  TextColumn get adjustmentId => text()();
  TextColumn get productId => text().nullable()();
  IntColumn get expectedQtyThousandths => integer().nullable()();
  IntColumn get countedQtyThousandths => integer().nullable()();
  IntColumn get deltaQtyThousandths => integer().withDefault(const Constant(0))();
  TextColumn get reason => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalInventoryAdjustmentItemCosts extends Table {
  TextColumn get adjustmentItemId => text()();
  IntColumn get unitCostPiasters => integer().withDefault(const Constant(0))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {adjustmentItemId};
}

class LocalPurchases extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get purchaseNumber => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get supplierId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('received'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  TextColumn get paymentSource => text().withDefault(const Constant('cashbox'))();
  TextColumn get paymentMethod => text().nullable()();
  IntColumn get subtotalPiasters => integer().withDefault(const Constant(0))();
  IntColumn get discountPiasters => integer().withDefault(const Constant(0))();
  IntColumn get taxPiasters => integer().withDefault(const Constant(0))();
  IntColumn get totalPiasters => integer().withDefault(const Constant(0))();
  IntColumn get paidPiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get receivedAt => dateTime().nullable()();
  DateTimeColumn get clientCreatedAt => dateTime().nullable()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalPurchaseItems extends Table {
  TextColumn get id => text()();
  TextColumn get purchaseId => text()();
  TextColumn get productId => text().nullable()();
  IntColumn get quantityThousandths => integer().withDefault(const Constant(0))();
  IntColumn get returnedQtyThousandths => integer().withDefault(const Constant(0))();
  IntColumn get unitCostPiasters => integer().withDefault(const Constant(0))();
  IntColumn get netUnitCostPiasters => integer().withDefault(const Constant(0))();
  IntColumn get lineTotalPiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalPurchaseReturns extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get returnNumber => text().nullable()();
  TextColumn get originalPurchaseId => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get supplierId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get paymentMethod => text().nullable()();
  TextColumn get reason => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  IntColumn get totalPiasters => integer().withDefault(const Constant(0))();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalPurchaseReturnItems extends Table {
  TextColumn get id => text()();
  TextColumn get returnId => text()();
  TextColumn get originalPurchaseItemId => text().nullable()();
  TextColumn get productId => text().nullable()();
  IntColumn get quantityThousandths => integer().withDefault(const Constant(0))();
  IntColumn get unitCostPiasters => integer().withDefault(const Constant(0))();
  IntColumn get lineTotalPiasters => integer().withDefault(const Constant(0))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSupplierPayments extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get paymentNumber => text().nullable()();
  TextColumn get supplierId => text().nullable()();
  TextColumn get purchaseId => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get paymentSource => text().withDefault(const Constant('cashbox'))();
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

class LocalSupplierPaymentAllocations extends Table {
  TextColumn get id => text()();
  TextColumn get paymentId => text()();
  TextColumn get purchaseId => text()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}
