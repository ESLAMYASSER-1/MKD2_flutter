part of '../phase1_db.dart';

// Synced catalog, party and branch tables (Part 2 §3.1-§3.3).
// Naming convention: local mirror of server table <name> is local_<name>.

class LocalBranches extends Table {
  TextColumn get id => text()();
  TextColumn get code => text()();
  TextColumn get name => text()();
  TextColumn get address => text().nullable()();
  TextColumn get phone => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalWorkstationCounters extends Table {
  TextColumn get id => text()();
  TextColumn get branchId => text()();
  TextColumn get workstationCode => text()();
  DateTimeColumn get lastSyncAt => dateTime().nullable()();
  TextColumn get appVersion => text().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalUserProfiles extends Table {
  TextColumn get id => text()();
  TextColumn get email => text().nullable()();
  TextColumn get username => text().nullable()();
  TextColumn get fullName => text().nullable()();
  TextColumn get role => text().withDefault(const Constant('employee'))();
  TextColumn get branchId => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get pinHash => text().nullable()();
  BoolColumn get canPurchase => boolean().withDefault(const Constant(false))();
  BoolColumn get canExpense => boolean().withDefault(const Constant(false))();
  BoolColumn get canCancelInvoice => boolean().withDefault(const Constant(false))();
  BoolColumn get canInventoryOps => boolean().withDefault(const Constant(false))();
  BoolColumn get canOverride14dReturn => boolean().withDefault(const Constant(false))();
  BoolColumn get canReturnSetPart => boolean().withDefault(const Constant(false))();
  BoolColumn get canTransferCashbox => boolean().withDefault(const Constant(false))();
  BoolColumn get canPayout => boolean().withDefault(const Constant(false))();
  BoolColumn get canMarkTransportDone => boolean().withDefault(const Constant(false))();
  BoolColumn get canSellAboveStock => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalInvoiceSettings extends Table {
  TextColumn get id => text()();
  TextColumn get branchId => text().nullable()();
  TextColumn get paperSize => text().withDefault(const Constant('a4'))();
  TextColumn get storeName => text().nullable()();
  TextColumn get headerText => text().nullable()();
  TextColumn get footerText => text().nullable()();
  BoolColumn get showPreviousBalance => boolean().withDefault(const Constant(true))();
  BoolColumn get showOverdueInstallments => boolean().withDefault(const Constant(true))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalCustomers extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get name => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get notes => text().nullable()();
  BoolColumn get isContractor => boolean().withDefault(const Constant(false))();
  IntColumn get creditLimitPiasters => integer().withDefault(const Constant(0))();
  IntColumn get balancePiasters => integer().withDefault(const Constant(0))();
  BoolColumn get isArchivedHidden => boolean().withDefault(const Constant(false))();
  DateTimeColumn get lastActivityAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSuppliers extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get name => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get notes => text().nullable()();
  IntColumn get balancePiasters => integer().withDefault(const Constant(0))();
  BoolColumn get isArchivedHidden => boolean().withDefault(const Constant(false))();
  DateTimeColumn get lastActivityAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalPlumbers extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get name => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get notes => text().nullable()();
  IntColumn get balancePiasters => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalDrivers extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get name => text().nullable()();
  TextColumn get phone => text().nullable()();
  IntColumn get balancePiasters => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalProductSetComponents extends Table {
  TextColumn get setProductId => text()();
  TextColumn get componentProductId => text()();
  IntColumn get quantityThousandths => integer().withDefault(const Constant(1000))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {setProductId, componentProductId};
}

class LocalBranchStock extends Table {
  TextColumn get branchId => text()();
  TextColumn get productId => text()();
  IntColumn get serverQuantityThousandths => integer().withDefault(const Constant(0))();
  IntColumn get serverReservedQtyThousandths => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {branchId, productId};
}

class LocalBranchStockCosts extends Table {
  TextColumn get branchId => text()();
  TextColumn get productId => text()();
  IntColumn get wacPiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {branchId, productId};
}

class LocalProductCosts extends Table {
  TextColumn get productId => text()();
  IntColumn get defaultPurchasePricePiasters => integer().withDefault(const Constant(0))();
  TextColumn get defaultSupplierId => text().nullable()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {productId};
}

class LocalPriceHistory extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text()();
  TextColumn get priceType => text()();
  IntColumn get oldPricePiasters => integer().withDefault(const Constant(0))();
  IntColumn get newPricePiasters => integer().withDefault(const Constant(0))();
  TextColumn get changedBy => text().nullable()();
  DateTimeColumn get changedAt => dateTime().nullable()();
  TextColumn get source => text()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}
