part of '../phase1_db.dart';

// Synced sales, quotation, delivery, return, payment and Set-conversion tables
// (Part 2 §3.1-§3.3). Quantities are integer thousandths; money is piasters.

class LocalQuotations extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get quoteNumber => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get customerId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('open'))();
  DateTimeColumn get validUntil => dateTime().nullable()();
  IntColumn get validityDays => integer().withDefault(const Constant(14))();
  TextColumn get walkInName => text().nullable()();
  TextColumn get walkInPhone => text().nullable()();
  BoolColumn get isContractorPrice => boolean().withDefault(const Constant(false))();
  IntColumn get discountPiasters => integer().withDefault(const Constant(0))();
  IntColumn get discountPercentBasisPoints => integer().withDefault(const Constant(0))();
  IntColumn get totalPiasters => integer().withDefault(const Constant(0))();
  TextColumn get convertedInvoiceId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalQuotationItems extends Table {
  TextColumn get id => text()();
  TextColumn get quotationId => text()();
  TextColumn get productId => text().nullable()();
  IntColumn get quantityThousandths => integer().withDefault(const Constant(1000))();
  IntColumn get unitPricePiasters => integer().withDefault(const Constant(0))();
  IntColumn get discountPiasters => integer().withDefault(const Constant(0))();
  IntColumn get discountPercentBasisPoints => integer().withDefault(const Constant(0))();
  IntColumn get lineTotalPiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalQuotationServices extends Table {
  TextColumn get id => text()();
  TextColumn get quotationId => text()();
  TextColumn get serviceType => text()();
  TextColumn get plumberId => text().nullable()();
  TextColumn get driverId => text().nullable()();
  TextColumn get transportStatus => text().withDefault(const Constant('none'))();
  DateTimeColumn get transportDoneAt => dateTime().nullable()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  TextColumn get commissionType => text().withDefault(const Constant('none'))();
  IntColumn get commissionFixedPiasters => integer().withDefault(const Constant(0))();
  IntColumn get commissionPercentBasisPoints => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSalesInvoiceServices extends Table {
  TextColumn get id => text()();
  TextColumn get invoiceId => text()();
  TextColumn get serviceType => text()();
  TextColumn get plumberId => text().nullable()();
  TextColumn get driverId => text().nullable()();
  TextColumn get transportStatus => text().withDefault(const Constant('none'))();
  DateTimeColumn get transportDoneAt => dateTime().nullable()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  TextColumn get commissionType => text().withDefault(const Constant('none'))();
  IntColumn get commissionFixedPiasters => integer().withDefault(const Constant(0))();
  IntColumn get commissionPercentBasisPoints => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSalesInvoiceAdjustments extends Table {
  TextColumn get id => text()();
  TextColumn get invoiceId => text()();
  TextColumn get deliveryId => text().nullable()();
  TextColumn get adjustmentType => text()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSalesInvoiceLineSetComponents extends Table {
  TextColumn get id => text()();
  TextColumn get invoiceItemId => text()();
  TextColumn get componentProductId => text()();
  IntColumn get quantityThousandths => integer().withDefault(const Constant(1000))();
  IntColumn get allocatedSharePiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSalesInvoiceLineSetComponentCosts extends Table {
  TextColumn get componentId => text()();
  IntColumn get allocatedSaleCostPiasters => integer().withDefault(const Constant(0))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {componentId};
}

class LocalSalesInvoiceItemCosts extends Table {
  TextColumn get invoiceItemId => text()();
  IntColumn get costPiastersAtSale => integer().withDefault(const Constant(0))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {invoiceItemId};
}

class LocalDeliveries extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get invoiceId => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  DateTimeColumn get deliveryDate => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
  BoolColumn get isTimeUnverified => boolean().withDefault(const Constant(false))();
  DateTimeColumn get clientCreatedAt => dateTime().nullable()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalDeliveryItems extends Table {
  TextColumn get id => text()();
  TextColumn get deliveryId => text()();
  TextColumn get invoiceItemId => text().nullable()();
  TextColumn get productId => text().nullable()();
  IntColumn get quantityThousandths => integer().withDefault(const Constant(0))();
  IntColumn get unitPricePiasters => integer().withDefault(const Constant(0))();
  IntColumn get discountPercentBasisPoints => integer().withDefault(const Constant(0))();
  IntColumn get lineDiscountPiasters => integer().withDefault(const Constant(0))();
  IntColumn get allocatedInvoiceDiscountPiasters => integer().withDefault(const Constant(0))();
  IntColumn get netLineTotalPiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSalesPayments extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get receiptNumber => text().nullable()();
  TextColumn get invoiceId => text().nullable()();
  TextColumn get customerId => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get paymentMethod => text().nullable()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  TextColumn get direction => text().withDefault(const Constant('inflow'))();
  BoolColumn get isDeposit => boolean().withDefault(const Constant(false))();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  DateTimeColumn get clientCreatedAt => dateTime().nullable()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalPaymentAllocations extends Table {
  TextColumn get id => text()();
  TextColumn get paymentId => text()();
  TextColumn get invoiceId => text().nullable()();
  TextColumn get installmentId => text().nullable()();
  // No local FK to opening balances: that table is Owner-only (C12/C17).
  TextColumn get openingBalanceId => text().nullable()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalInstallmentSchedules extends Table {
  TextColumn get id => text()();
  TextColumn get invoiceId => text().nullable()();
  // No local FK to opening balances (Owner-only table).
  TextColumn get openingBalanceId => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get customerId => text().nullable()();
  BoolColumn get isOpening => boolean().withDefault(const Constant(false))();
  IntColumn get installmentNo => integer().withDefault(const Constant(1))();
  DateTimeColumn get dueDate => dateTime().nullable()();
  IntColumn get amountPiasters => integer().withDefault(const Constant(0))();
  IntColumn get paidPiasters => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSalesReturns extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get returnNumber => text().nullable()();
  TextColumn get originalInvoiceId => text().nullable()();
  TextColumn get receivingBranchId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get reason => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get returnedSetMode => text().nullable()();
  TextColumn get keptCommissionBearer => text().nullable()();
  TextColumn get keptCommissionReason => text().nullable()();
  TextColumn get refundPaymentMethod => text().withDefault(const Constant('cash'))();
  IntColumn get totalReturnPiasters => integer().withDefault(const Constant(0))();
  IntColumn get deliveryRefundedPiasters => integer().withDefault(const Constant(0))();
  IntColumn get commissionKeptPiasters => integer().withDefault(const Constant(0))();
  IntColumn get commissionReversedPiasters => integer().withDefault(const Constant(0))();
  IntColumn get debtReducedPiasters => integer().withDefault(const Constant(0))();
  IntColumn get cashRefundPiasters => integer().withDefault(const Constant(0))();
  DateTimeColumn get clientCreatedAt => dateTime().nullable()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSalesReturnItems extends Table {
  TextColumn get id => text()();
  TextColumn get returnId => text()();
  TextColumn get originalItemId => text().nullable()();
  TextColumn get productId => text().nullable()();
  TextColumn get deliveryItemId => text().nullable()();
  IntColumn get quantityThousandths => integer().withDefault(const Constant(0))();
  IntColumn get unitRefundPiasters => integer().withDefault(const Constant(0))();
  IntColumn get netUnitRefundPiasters => integer().withDefault(const Constant(0))();
  TextColumn get componentProductId => text().nullable()();
  IntColumn get allocatedSharePiasters => integer().nullable()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSalesReturnItemCosts extends Table {
  TextColumn get returnItemId => text()();
  IntColumn get restoredCostPiasters => integer().withDefault(const Constant(0))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {returnItemId};
}

class LocalSetConversions extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().nullable()();
  TextColumn get conversionNumber => text().nullable()();
  TextColumn get branchId => text().nullable()();
  TextColumn get direction => text()();
  TextColumn get setProductId => text().nullable()();
  IntColumn get quantityThousandths => integer().withDefault(const Constant(1000))();
  TextColumn get shiftId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get reversedBy => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversalReason => text().nullable()();
  BoolColumn get isTimeUnverified => boolean().withDefault(const Constant(false))();
  DateTimeColumn get clientCreatedAt => dateTime().nullable()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSetConversionItems extends Table {
  TextColumn get id => text()();
  TextColumn get conversionId => text()();
  TextColumn get productId => text().nullable()();
  TextColumn get role => text()();
  IntColumn get quantityThousandths => integer().withDefault(const Constant(1000))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSetConversionItemCosts extends Table {
  TextColumn get conversionItemId => text()();
  IntColumn get allocatedCostPiasters => integer().withDefault(const Constant(0))();
  IntColumn get wacAfterPiasters => integer().withDefault(const Constant(0))();
  IntColumn get variance5102Piasters => integer().withDefault(const Constant(0))();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {conversionItemId};
}
