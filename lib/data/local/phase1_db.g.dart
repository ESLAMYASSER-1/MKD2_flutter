// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'phase1_db.dart';

// ignore_for_file: type=lint
class $LocalProductsTable extends LocalProducts
    with TableInfo<$LocalProductsTable, LocalProduct> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalProductsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
    'code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _categoryMeta = const VerificationMeta(
    'category',
  );
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
    'category',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('عام'),
  );
  static const VerificationMeta _sellingPricePiastersMeta =
      const VerificationMeta('sellingPricePiasters');
  @override
  late final GeneratedColumn<int> sellingPricePiasters = GeneratedColumn<int>(
    'selling_price_piasters',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stockQtyThousandthsMeta =
      const VerificationMeta('stockQtyThousandths');
  @override
  late final GeneratedColumn<int> stockQtyThousandths = GeneratedColumn<int>(
    'stock_qty_thousandths',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    code,
    name,
    category,
    sellingPricePiasters,
    stockQtyThousandths,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_products';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalProduct> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('code')) {
      context.handle(
        _codeMeta,
        code.isAcceptableOrUnknown(data['code']!, _codeMeta),
      );
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('category')) {
      context.handle(
        _categoryMeta,
        category.isAcceptableOrUnknown(data['category']!, _categoryMeta),
      );
    }
    if (data.containsKey('selling_price_piasters')) {
      context.handle(
        _sellingPricePiastersMeta,
        sellingPricePiasters.isAcceptableOrUnknown(
          data['selling_price_piasters']!,
          _sellingPricePiastersMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sellingPricePiastersMeta);
    }
    if (data.containsKey('stock_qty_thousandths')) {
      context.handle(
        _stockQtyThousandthsMeta,
        stockQtyThousandths.isAcceptableOrUnknown(
          data['stock_qty_thousandths']!,
          _stockQtyThousandthsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalProduct map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalProduct(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      code: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}code'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      category: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category'],
      )!,
      sellingPricePiasters: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}selling_price_piasters'],
      )!,
      stockQtyThousandths: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}stock_qty_thousandths'],
      )!,
    );
  }

  @override
  $LocalProductsTable createAlias(String alias) {
    return $LocalProductsTable(attachedDatabase, alias);
  }
}

class LocalProduct extends DataClass implements Insertable<LocalProduct> {
  final String id;
  final String code;
  final String name;
  final String category;
  final int sellingPricePiasters;
  final int stockQtyThousandths;
  const LocalProduct({
    required this.id,
    required this.code,
    required this.name,
    required this.category,
    required this.sellingPricePiasters,
    required this.stockQtyThousandths,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['code'] = Variable<String>(code);
    map['name'] = Variable<String>(name);
    map['category'] = Variable<String>(category);
    map['selling_price_piasters'] = Variable<int>(sellingPricePiasters);
    map['stock_qty_thousandths'] = Variable<int>(stockQtyThousandths);
    return map;
  }

  LocalProductsCompanion toCompanion(bool nullToAbsent) {
    return LocalProductsCompanion(
      id: Value(id),
      code: Value(code),
      name: Value(name),
      category: Value(category),
      sellingPricePiasters: Value(sellingPricePiasters),
      stockQtyThousandths: Value(stockQtyThousandths),
    );
  }

  factory LocalProduct.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalProduct(
      id: serializer.fromJson<String>(json['id']),
      code: serializer.fromJson<String>(json['code']),
      name: serializer.fromJson<String>(json['name']),
      category: serializer.fromJson<String>(json['category']),
      sellingPricePiasters: serializer.fromJson<int>(
        json['sellingPricePiasters'],
      ),
      stockQtyThousandths: serializer.fromJson<int>(
        json['stockQtyThousandths'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'code': serializer.toJson<String>(code),
      'name': serializer.toJson<String>(name),
      'category': serializer.toJson<String>(category),
      'sellingPricePiasters': serializer.toJson<int>(sellingPricePiasters),
      'stockQtyThousandths': serializer.toJson<int>(stockQtyThousandths),
    };
  }

  LocalProduct copyWith({
    String? id,
    String? code,
    String? name,
    String? category,
    int? sellingPricePiasters,
    int? stockQtyThousandths,
  }) => LocalProduct(
    id: id ?? this.id,
    code: code ?? this.code,
    name: name ?? this.name,
    category: category ?? this.category,
    sellingPricePiasters: sellingPricePiasters ?? this.sellingPricePiasters,
    stockQtyThousandths: stockQtyThousandths ?? this.stockQtyThousandths,
  );
  LocalProduct copyWithCompanion(LocalProductsCompanion data) {
    return LocalProduct(
      id: data.id.present ? data.id.value : this.id,
      code: data.code.present ? data.code.value : this.code,
      name: data.name.present ? data.name.value : this.name,
      category: data.category.present ? data.category.value : this.category,
      sellingPricePiasters: data.sellingPricePiasters.present
          ? data.sellingPricePiasters.value
          : this.sellingPricePiasters,
      stockQtyThousandths: data.stockQtyThousandths.present
          ? data.stockQtyThousandths.value
          : this.stockQtyThousandths,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalProduct(')
          ..write('id: $id, ')
          ..write('code: $code, ')
          ..write('name: $name, ')
          ..write('category: $category, ')
          ..write('sellingPricePiasters: $sellingPricePiasters, ')
          ..write('stockQtyThousandths: $stockQtyThousandths')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    code,
    name,
    category,
    sellingPricePiasters,
    stockQtyThousandths,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalProduct &&
          other.id == this.id &&
          other.code == this.code &&
          other.name == this.name &&
          other.category == this.category &&
          other.sellingPricePiasters == this.sellingPricePiasters &&
          other.stockQtyThousandths == this.stockQtyThousandths);
}

class LocalProductsCompanion extends UpdateCompanion<LocalProduct> {
  final Value<String> id;
  final Value<String> code;
  final Value<String> name;
  final Value<String> category;
  final Value<int> sellingPricePiasters;
  final Value<int> stockQtyThousandths;
  final Value<int> rowid;
  const LocalProductsCompanion({
    this.id = const Value.absent(),
    this.code = const Value.absent(),
    this.name = const Value.absent(),
    this.category = const Value.absent(),
    this.sellingPricePiasters = const Value.absent(),
    this.stockQtyThousandths = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalProductsCompanion.insert({
    required String id,
    required String code,
    required String name,
    this.category = const Value.absent(),
    required int sellingPricePiasters,
    this.stockQtyThousandths = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       code = Value(code),
       name = Value(name),
       sellingPricePiasters = Value(sellingPricePiasters);
  static Insertable<LocalProduct> custom({
    Expression<String>? id,
    Expression<String>? code,
    Expression<String>? name,
    Expression<String>? category,
    Expression<int>? sellingPricePiasters,
    Expression<int>? stockQtyThousandths,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (code != null) 'code': code,
      if (name != null) 'name': name,
      if (category != null) 'category': category,
      if (sellingPricePiasters != null)
        'selling_price_piasters': sellingPricePiasters,
      if (stockQtyThousandths != null)
        'stock_qty_thousandths': stockQtyThousandths,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalProductsCompanion copyWith({
    Value<String>? id,
    Value<String>? code,
    Value<String>? name,
    Value<String>? category,
    Value<int>? sellingPricePiasters,
    Value<int>? stockQtyThousandths,
    Value<int>? rowid,
  }) {
    return LocalProductsCompanion(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      category: category ?? this.category,
      sellingPricePiasters: sellingPricePiasters ?? this.sellingPricePiasters,
      stockQtyThousandths: stockQtyThousandths ?? this.stockQtyThousandths,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (sellingPricePiasters.present) {
      map['selling_price_piasters'] = Variable<int>(sellingPricePiasters.value);
    }
    if (stockQtyThousandths.present) {
      map['stock_qty_thousandths'] = Variable<int>(stockQtyThousandths.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalProductsCompanion(')
          ..write('id: $id, ')
          ..write('code: $code, ')
          ..write('name: $name, ')
          ..write('category: $category, ')
          ..write('sellingPricePiasters: $sellingPricePiasters, ')
          ..write('stockQtyThousandths: $stockQtyThousandths, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalSalesInvoicesTable extends LocalSalesInvoices
    with TableInfo<$LocalSalesInvoicesTable, LocalSalesInvoice> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalSalesInvoicesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _clientTxUuidMeta = const VerificationMeta(
    'clientTxUuid',
  );
  @override
  late final GeneratedColumn<String> clientTxUuid = GeneratedColumn<String>(
    'client_tx_uuid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _invoiceNumberMeta = const VerificationMeta(
    'invoiceNumber',
  );
  @override
  late final GeneratedColumn<String> invoiceNumber = GeneratedColumn<String>(
    'invoice_number',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _totalPiastersMeta = const VerificationMeta(
    'totalPiasters',
  );
  @override
  late final GeneratedColumn<int> totalPiasters = GeneratedColumn<int>(
    'total_piasters',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _paidPiastersMeta = const VerificationMeta(
    'paidPiasters',
  );
  @override
  late final GeneratedColumn<int> paidPiasters = GeneratedColumn<int>(
    'paid_piasters',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta(
    'syncStatus',
  );
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _clientCreatedAtMeta = const VerificationMeta(
    'clientCreatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> clientCreatedAt =
      GeneratedColumn<DateTime>(
        'client_created_at',
        aliasedName,
        false,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: true,
      );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    clientTxUuid,
    invoiceNumber,
    branchId,
    totalPiasters,
    paidPiasters,
    syncStatus,
    clientCreatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_sales_invoices';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalSalesInvoice> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('client_tx_uuid')) {
      context.handle(
        _clientTxUuidMeta,
        clientTxUuid.isAcceptableOrUnknown(
          data['client_tx_uuid']!,
          _clientTxUuidMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientTxUuidMeta);
    }
    if (data.containsKey('invoice_number')) {
      context.handle(
        _invoiceNumberMeta,
        invoiceNumber.isAcceptableOrUnknown(
          data['invoice_number']!,
          _invoiceNumberMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_invoiceNumberMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('total_piasters')) {
      context.handle(
        _totalPiastersMeta,
        totalPiasters.isAcceptableOrUnknown(
          data['total_piasters']!,
          _totalPiastersMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_totalPiastersMeta);
    }
    if (data.containsKey('paid_piasters')) {
      context.handle(
        _paidPiastersMeta,
        paidPiasters.isAcceptableOrUnknown(
          data['paid_piasters']!,
          _paidPiastersMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_paidPiastersMeta);
    }
    if (data.containsKey('sync_status')) {
      context.handle(
        _syncStatusMeta,
        syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta),
      );
    }
    if (data.containsKey('client_created_at')) {
      context.handle(
        _clientCreatedAtMeta,
        clientCreatedAt.isAcceptableOrUnknown(
          data['client_created_at']!,
          _clientCreatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientCreatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalSalesInvoice map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalSalesInvoice(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      clientTxUuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_tx_uuid'],
      )!,
      invoiceNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}invoice_number'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      totalPiasters: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_piasters'],
      )!,
      paidPiasters: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}paid_piasters'],
      )!,
      syncStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_status'],
      )!,
      clientCreatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}client_created_at'],
      )!,
    );
  }

  @override
  $LocalSalesInvoicesTable createAlias(String alias) {
    return $LocalSalesInvoicesTable(attachedDatabase, alias);
  }
}

class LocalSalesInvoice extends DataClass
    implements Insertable<LocalSalesInvoice> {
  final String id;
  final String clientTxUuid;
  final String invoiceNumber;
  final String branchId;
  final int totalPiasters;
  final int paidPiasters;
  final String syncStatus;
  final DateTime clientCreatedAt;
  const LocalSalesInvoice({
    required this.id,
    required this.clientTxUuid,
    required this.invoiceNumber,
    required this.branchId,
    required this.totalPiasters,
    required this.paidPiasters,
    required this.syncStatus,
    required this.clientCreatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['client_tx_uuid'] = Variable<String>(clientTxUuid);
    map['invoice_number'] = Variable<String>(invoiceNumber);
    map['branch_id'] = Variable<String>(branchId);
    map['total_piasters'] = Variable<int>(totalPiasters);
    map['paid_piasters'] = Variable<int>(paidPiasters);
    map['sync_status'] = Variable<String>(syncStatus);
    map['client_created_at'] = Variable<DateTime>(clientCreatedAt);
    return map;
  }

  LocalSalesInvoicesCompanion toCompanion(bool nullToAbsent) {
    return LocalSalesInvoicesCompanion(
      id: Value(id),
      clientTxUuid: Value(clientTxUuid),
      invoiceNumber: Value(invoiceNumber),
      branchId: Value(branchId),
      totalPiasters: Value(totalPiasters),
      paidPiasters: Value(paidPiasters),
      syncStatus: Value(syncStatus),
      clientCreatedAt: Value(clientCreatedAt),
    );
  }

  factory LocalSalesInvoice.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalSalesInvoice(
      id: serializer.fromJson<String>(json['id']),
      clientTxUuid: serializer.fromJson<String>(json['clientTxUuid']),
      invoiceNumber: serializer.fromJson<String>(json['invoiceNumber']),
      branchId: serializer.fromJson<String>(json['branchId']),
      totalPiasters: serializer.fromJson<int>(json['totalPiasters']),
      paidPiasters: serializer.fromJson<int>(json['paidPiasters']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      clientCreatedAt: serializer.fromJson<DateTime>(json['clientCreatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'clientTxUuid': serializer.toJson<String>(clientTxUuid),
      'invoiceNumber': serializer.toJson<String>(invoiceNumber),
      'branchId': serializer.toJson<String>(branchId),
      'totalPiasters': serializer.toJson<int>(totalPiasters),
      'paidPiasters': serializer.toJson<int>(paidPiasters),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'clientCreatedAt': serializer.toJson<DateTime>(clientCreatedAt),
    };
  }

  LocalSalesInvoice copyWith({
    String? id,
    String? clientTxUuid,
    String? invoiceNumber,
    String? branchId,
    int? totalPiasters,
    int? paidPiasters,
    String? syncStatus,
    DateTime? clientCreatedAt,
  }) => LocalSalesInvoice(
    id: id ?? this.id,
    clientTxUuid: clientTxUuid ?? this.clientTxUuid,
    invoiceNumber: invoiceNumber ?? this.invoiceNumber,
    branchId: branchId ?? this.branchId,
    totalPiasters: totalPiasters ?? this.totalPiasters,
    paidPiasters: paidPiasters ?? this.paidPiasters,
    syncStatus: syncStatus ?? this.syncStatus,
    clientCreatedAt: clientCreatedAt ?? this.clientCreatedAt,
  );
  LocalSalesInvoice copyWithCompanion(LocalSalesInvoicesCompanion data) {
    return LocalSalesInvoice(
      id: data.id.present ? data.id.value : this.id,
      clientTxUuid: data.clientTxUuid.present
          ? data.clientTxUuid.value
          : this.clientTxUuid,
      invoiceNumber: data.invoiceNumber.present
          ? data.invoiceNumber.value
          : this.invoiceNumber,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      totalPiasters: data.totalPiasters.present
          ? data.totalPiasters.value
          : this.totalPiasters,
      paidPiasters: data.paidPiasters.present
          ? data.paidPiasters.value
          : this.paidPiasters,
      syncStatus: data.syncStatus.present
          ? data.syncStatus.value
          : this.syncStatus,
      clientCreatedAt: data.clientCreatedAt.present
          ? data.clientCreatedAt.value
          : this.clientCreatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalSalesInvoice(')
          ..write('id: $id, ')
          ..write('clientTxUuid: $clientTxUuid, ')
          ..write('invoiceNumber: $invoiceNumber, ')
          ..write('branchId: $branchId, ')
          ..write('totalPiasters: $totalPiasters, ')
          ..write('paidPiasters: $paidPiasters, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('clientCreatedAt: $clientCreatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    clientTxUuid,
    invoiceNumber,
    branchId,
    totalPiasters,
    paidPiasters,
    syncStatus,
    clientCreatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalSalesInvoice &&
          other.id == this.id &&
          other.clientTxUuid == this.clientTxUuid &&
          other.invoiceNumber == this.invoiceNumber &&
          other.branchId == this.branchId &&
          other.totalPiasters == this.totalPiasters &&
          other.paidPiasters == this.paidPiasters &&
          other.syncStatus == this.syncStatus &&
          other.clientCreatedAt == this.clientCreatedAt);
}

class LocalSalesInvoicesCompanion extends UpdateCompanion<LocalSalesInvoice> {
  final Value<String> id;
  final Value<String> clientTxUuid;
  final Value<String> invoiceNumber;
  final Value<String> branchId;
  final Value<int> totalPiasters;
  final Value<int> paidPiasters;
  final Value<String> syncStatus;
  final Value<DateTime> clientCreatedAt;
  final Value<int> rowid;
  const LocalSalesInvoicesCompanion({
    this.id = const Value.absent(),
    this.clientTxUuid = const Value.absent(),
    this.invoiceNumber = const Value.absent(),
    this.branchId = const Value.absent(),
    this.totalPiasters = const Value.absent(),
    this.paidPiasters = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.clientCreatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalSalesInvoicesCompanion.insert({
    required String id,
    required String clientTxUuid,
    required String invoiceNumber,
    required String branchId,
    required int totalPiasters,
    required int paidPiasters,
    this.syncStatus = const Value.absent(),
    required DateTime clientCreatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       clientTxUuid = Value(clientTxUuid),
       invoiceNumber = Value(invoiceNumber),
       branchId = Value(branchId),
       totalPiasters = Value(totalPiasters),
       paidPiasters = Value(paidPiasters),
       clientCreatedAt = Value(clientCreatedAt);
  static Insertable<LocalSalesInvoice> custom({
    Expression<String>? id,
    Expression<String>? clientTxUuid,
    Expression<String>? invoiceNumber,
    Expression<String>? branchId,
    Expression<int>? totalPiasters,
    Expression<int>? paidPiasters,
    Expression<String>? syncStatus,
    Expression<DateTime>? clientCreatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (clientTxUuid != null) 'client_tx_uuid': clientTxUuid,
      if (invoiceNumber != null) 'invoice_number': invoiceNumber,
      if (branchId != null) 'branch_id': branchId,
      if (totalPiasters != null) 'total_piasters': totalPiasters,
      if (paidPiasters != null) 'paid_piasters': paidPiasters,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (clientCreatedAt != null) 'client_created_at': clientCreatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalSalesInvoicesCompanion copyWith({
    Value<String>? id,
    Value<String>? clientTxUuid,
    Value<String>? invoiceNumber,
    Value<String>? branchId,
    Value<int>? totalPiasters,
    Value<int>? paidPiasters,
    Value<String>? syncStatus,
    Value<DateTime>? clientCreatedAt,
    Value<int>? rowid,
  }) {
    return LocalSalesInvoicesCompanion(
      id: id ?? this.id,
      clientTxUuid: clientTxUuid ?? this.clientTxUuid,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
      branchId: branchId ?? this.branchId,
      totalPiasters: totalPiasters ?? this.totalPiasters,
      paidPiasters: paidPiasters ?? this.paidPiasters,
      syncStatus: syncStatus ?? this.syncStatus,
      clientCreatedAt: clientCreatedAt ?? this.clientCreatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (clientTxUuid.present) {
      map['client_tx_uuid'] = Variable<String>(clientTxUuid.value);
    }
    if (invoiceNumber.present) {
      map['invoice_number'] = Variable<String>(invoiceNumber.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (totalPiasters.present) {
      map['total_piasters'] = Variable<int>(totalPiasters.value);
    }
    if (paidPiasters.present) {
      map['paid_piasters'] = Variable<int>(paidPiasters.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (clientCreatedAt.present) {
      map['client_created_at'] = Variable<DateTime>(clientCreatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalSalesInvoicesCompanion(')
          ..write('id: $id, ')
          ..write('clientTxUuid: $clientTxUuid, ')
          ..write('invoiceNumber: $invoiceNumber, ')
          ..write('branchId: $branchId, ')
          ..write('totalPiasters: $totalPiasters, ')
          ..write('paidPiasters: $paidPiasters, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('clientCreatedAt: $clientCreatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalSalesInvoiceItemsTable extends LocalSalesInvoiceItems
    with TableInfo<$LocalSalesInvoiceItemsTable, LocalSalesInvoiceItem> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalSalesInvoiceItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _invoiceIdMeta = const VerificationMeta(
    'invoiceId',
  );
  @override
  late final GeneratedColumn<String> invoiceId = GeneratedColumn<String>(
    'invoice_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES local_sales_invoices (id)',
    ),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _qtyThousandthsMeta = const VerificationMeta(
    'qtyThousandths',
  );
  @override
  late final GeneratedColumn<int> qtyThousandths = GeneratedColumn<int>(
    'qty_thousandths',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _unitPricePiastersMeta = const VerificationMeta(
    'unitPricePiasters',
  );
  @override
  late final GeneratedColumn<int> unitPricePiasters = GeneratedColumn<int>(
    'unit_price_piasters',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lineTotalPiastersMeta = const VerificationMeta(
    'lineTotalPiasters',
  );
  @override
  late final GeneratedColumn<int> lineTotalPiasters = GeneratedColumn<int>(
    'line_total_piasters',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    invoiceId,
    productId,
    qtyThousandths,
    unitPricePiasters,
    lineTotalPiasters,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_sales_invoice_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalSalesInvoiceItem> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('invoice_id')) {
      context.handle(
        _invoiceIdMeta,
        invoiceId.isAcceptableOrUnknown(data['invoice_id']!, _invoiceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_invoiceIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('qty_thousandths')) {
      context.handle(
        _qtyThousandthsMeta,
        qtyThousandths.isAcceptableOrUnknown(
          data['qty_thousandths']!,
          _qtyThousandthsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_qtyThousandthsMeta);
    }
    if (data.containsKey('unit_price_piasters')) {
      context.handle(
        _unitPricePiastersMeta,
        unitPricePiasters.isAcceptableOrUnknown(
          data['unit_price_piasters']!,
          _unitPricePiastersMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_unitPricePiastersMeta);
    }
    if (data.containsKey('line_total_piasters')) {
      context.handle(
        _lineTotalPiastersMeta,
        lineTotalPiasters.isAcceptableOrUnknown(
          data['line_total_piasters']!,
          _lineTotalPiastersMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lineTotalPiastersMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalSalesInvoiceItem map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalSalesInvoiceItem(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      invoiceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}invoice_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_id'],
      )!,
      qtyThousandths: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}qty_thousandths'],
      )!,
      unitPricePiasters: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unit_price_piasters'],
      )!,
      lineTotalPiasters: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}line_total_piasters'],
      )!,
    );
  }

  @override
  $LocalSalesInvoiceItemsTable createAlias(String alias) {
    return $LocalSalesInvoiceItemsTable(attachedDatabase, alias);
  }
}

class LocalSalesInvoiceItem extends DataClass
    implements Insertable<LocalSalesInvoiceItem> {
  final String id;
  final String invoiceId;
  final String productId;
  final int qtyThousandths;
  final int unitPricePiasters;
  final int lineTotalPiasters;
  const LocalSalesInvoiceItem({
    required this.id,
    required this.invoiceId,
    required this.productId,
    required this.qtyThousandths,
    required this.unitPricePiasters,
    required this.lineTotalPiasters,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['invoice_id'] = Variable<String>(invoiceId);
    map['product_id'] = Variable<String>(productId);
    map['qty_thousandths'] = Variable<int>(qtyThousandths);
    map['unit_price_piasters'] = Variable<int>(unitPricePiasters);
    map['line_total_piasters'] = Variable<int>(lineTotalPiasters);
    return map;
  }

  LocalSalesInvoiceItemsCompanion toCompanion(bool nullToAbsent) {
    return LocalSalesInvoiceItemsCompanion(
      id: Value(id),
      invoiceId: Value(invoiceId),
      productId: Value(productId),
      qtyThousandths: Value(qtyThousandths),
      unitPricePiasters: Value(unitPricePiasters),
      lineTotalPiasters: Value(lineTotalPiasters),
    );
  }

  factory LocalSalesInvoiceItem.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalSalesInvoiceItem(
      id: serializer.fromJson<String>(json['id']),
      invoiceId: serializer.fromJson<String>(json['invoiceId']),
      productId: serializer.fromJson<String>(json['productId']),
      qtyThousandths: serializer.fromJson<int>(json['qtyThousandths']),
      unitPricePiasters: serializer.fromJson<int>(json['unitPricePiasters']),
      lineTotalPiasters: serializer.fromJson<int>(json['lineTotalPiasters']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'invoiceId': serializer.toJson<String>(invoiceId),
      'productId': serializer.toJson<String>(productId),
      'qtyThousandths': serializer.toJson<int>(qtyThousandths),
      'unitPricePiasters': serializer.toJson<int>(unitPricePiasters),
      'lineTotalPiasters': serializer.toJson<int>(lineTotalPiasters),
    };
  }

  LocalSalesInvoiceItem copyWith({
    String? id,
    String? invoiceId,
    String? productId,
    int? qtyThousandths,
    int? unitPricePiasters,
    int? lineTotalPiasters,
  }) => LocalSalesInvoiceItem(
    id: id ?? this.id,
    invoiceId: invoiceId ?? this.invoiceId,
    productId: productId ?? this.productId,
    qtyThousandths: qtyThousandths ?? this.qtyThousandths,
    unitPricePiasters: unitPricePiasters ?? this.unitPricePiasters,
    lineTotalPiasters: lineTotalPiasters ?? this.lineTotalPiasters,
  );
  LocalSalesInvoiceItem copyWithCompanion(
    LocalSalesInvoiceItemsCompanion data,
  ) {
    return LocalSalesInvoiceItem(
      id: data.id.present ? data.id.value : this.id,
      invoiceId: data.invoiceId.present ? data.invoiceId.value : this.invoiceId,
      productId: data.productId.present ? data.productId.value : this.productId,
      qtyThousandths: data.qtyThousandths.present
          ? data.qtyThousandths.value
          : this.qtyThousandths,
      unitPricePiasters: data.unitPricePiasters.present
          ? data.unitPricePiasters.value
          : this.unitPricePiasters,
      lineTotalPiasters: data.lineTotalPiasters.present
          ? data.lineTotalPiasters.value
          : this.lineTotalPiasters,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalSalesInvoiceItem(')
          ..write('id: $id, ')
          ..write('invoiceId: $invoiceId, ')
          ..write('productId: $productId, ')
          ..write('qtyThousandths: $qtyThousandths, ')
          ..write('unitPricePiasters: $unitPricePiasters, ')
          ..write('lineTotalPiasters: $lineTotalPiasters')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    invoiceId,
    productId,
    qtyThousandths,
    unitPricePiasters,
    lineTotalPiasters,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalSalesInvoiceItem &&
          other.id == this.id &&
          other.invoiceId == this.invoiceId &&
          other.productId == this.productId &&
          other.qtyThousandths == this.qtyThousandths &&
          other.unitPricePiasters == this.unitPricePiasters &&
          other.lineTotalPiasters == this.lineTotalPiasters);
}

class LocalSalesInvoiceItemsCompanion
    extends UpdateCompanion<LocalSalesInvoiceItem> {
  final Value<String> id;
  final Value<String> invoiceId;
  final Value<String> productId;
  final Value<int> qtyThousandths;
  final Value<int> unitPricePiasters;
  final Value<int> lineTotalPiasters;
  final Value<int> rowid;
  const LocalSalesInvoiceItemsCompanion({
    this.id = const Value.absent(),
    this.invoiceId = const Value.absent(),
    this.productId = const Value.absent(),
    this.qtyThousandths = const Value.absent(),
    this.unitPricePiasters = const Value.absent(),
    this.lineTotalPiasters = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalSalesInvoiceItemsCompanion.insert({
    required String id,
    required String invoiceId,
    required String productId,
    required int qtyThousandths,
    required int unitPricePiasters,
    required int lineTotalPiasters,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       invoiceId = Value(invoiceId),
       productId = Value(productId),
       qtyThousandths = Value(qtyThousandths),
       unitPricePiasters = Value(unitPricePiasters),
       lineTotalPiasters = Value(lineTotalPiasters);
  static Insertable<LocalSalesInvoiceItem> custom({
    Expression<String>? id,
    Expression<String>? invoiceId,
    Expression<String>? productId,
    Expression<int>? qtyThousandths,
    Expression<int>? unitPricePiasters,
    Expression<int>? lineTotalPiasters,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (invoiceId != null) 'invoice_id': invoiceId,
      if (productId != null) 'product_id': productId,
      if (qtyThousandths != null) 'qty_thousandths': qtyThousandths,
      if (unitPricePiasters != null) 'unit_price_piasters': unitPricePiasters,
      if (lineTotalPiasters != null) 'line_total_piasters': lineTotalPiasters,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalSalesInvoiceItemsCompanion copyWith({
    Value<String>? id,
    Value<String>? invoiceId,
    Value<String>? productId,
    Value<int>? qtyThousandths,
    Value<int>? unitPricePiasters,
    Value<int>? lineTotalPiasters,
    Value<int>? rowid,
  }) {
    return LocalSalesInvoiceItemsCompanion(
      id: id ?? this.id,
      invoiceId: invoiceId ?? this.invoiceId,
      productId: productId ?? this.productId,
      qtyThousandths: qtyThousandths ?? this.qtyThousandths,
      unitPricePiasters: unitPricePiasters ?? this.unitPricePiasters,
      lineTotalPiasters: lineTotalPiasters ?? this.lineTotalPiasters,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (invoiceId.present) {
      map['invoice_id'] = Variable<String>(invoiceId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (qtyThousandths.present) {
      map['qty_thousandths'] = Variable<int>(qtyThousandths.value);
    }
    if (unitPricePiasters.present) {
      map['unit_price_piasters'] = Variable<int>(unitPricePiasters.value);
    }
    if (lineTotalPiasters.present) {
      map['line_total_piasters'] = Variable<int>(lineTotalPiasters.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalSalesInvoiceItemsCompanion(')
          ..write('id: $id, ')
          ..write('invoiceId: $invoiceId, ')
          ..write('productId: $productId, ')
          ..write('qtyThousandths: $qtyThousandths, ')
          ..write('unitPricePiasters: $unitPricePiasters, ')
          ..write('lineTotalPiasters: $lineTotalPiasters, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalStockMovementsTable extends LocalStockMovements
    with TableInfo<$LocalStockMovementsTable, LocalStockMovement> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalStockMovementsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _clientTxUuidMeta = const VerificationMeta(
    'clientTxUuid',
  );
  @override
  late final GeneratedColumn<String> clientTxUuid = GeneratedColumn<String>(
    'client_tx_uuid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deltaQtyThousandthsMeta =
      const VerificationMeta('deltaQtyThousandths');
  @override
  late final GeneratedColumn<int> deltaQtyThousandths = GeneratedColumn<int>(
    'delta_qty_thousandths',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _referenceIdMeta = const VerificationMeta(
    'referenceId',
  );
  @override
  late final GeneratedColumn<String> referenceId = GeneratedColumn<String>(
    'reference_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    clientTxUuid,
    branchId,
    productId,
    deltaQtyThousandths,
    referenceId,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_stock_movements';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalStockMovement> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('client_tx_uuid')) {
      context.handle(
        _clientTxUuidMeta,
        clientTxUuid.isAcceptableOrUnknown(
          data['client_tx_uuid']!,
          _clientTxUuidMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientTxUuidMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('delta_qty_thousandths')) {
      context.handle(
        _deltaQtyThousandthsMeta,
        deltaQtyThousandths.isAcceptableOrUnknown(
          data['delta_qty_thousandths']!,
          _deltaQtyThousandthsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_deltaQtyThousandthsMeta);
    }
    if (data.containsKey('reference_id')) {
      context.handle(
        _referenceIdMeta,
        referenceId.isAcceptableOrUnknown(
          data['reference_id']!,
          _referenceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_referenceIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalStockMovement map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalStockMovement(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      clientTxUuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_tx_uuid'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_id'],
      )!,
      deltaQtyThousandths: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}delta_qty_thousandths'],
      )!,
      referenceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reference_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $LocalStockMovementsTable createAlias(String alias) {
    return $LocalStockMovementsTable(attachedDatabase, alias);
  }
}

class LocalStockMovement extends DataClass
    implements Insertable<LocalStockMovement> {
  final String id;
  final String clientTxUuid;
  final String branchId;
  final String productId;
  final int deltaQtyThousandths;
  final String referenceId;
  final DateTime createdAt;
  const LocalStockMovement({
    required this.id,
    required this.clientTxUuid,
    required this.branchId,
    required this.productId,
    required this.deltaQtyThousandths,
    required this.referenceId,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['client_tx_uuid'] = Variable<String>(clientTxUuid);
    map['branch_id'] = Variable<String>(branchId);
    map['product_id'] = Variable<String>(productId);
    map['delta_qty_thousandths'] = Variable<int>(deltaQtyThousandths);
    map['reference_id'] = Variable<String>(referenceId);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  LocalStockMovementsCompanion toCompanion(bool nullToAbsent) {
    return LocalStockMovementsCompanion(
      id: Value(id),
      clientTxUuid: Value(clientTxUuid),
      branchId: Value(branchId),
      productId: Value(productId),
      deltaQtyThousandths: Value(deltaQtyThousandths),
      referenceId: Value(referenceId),
      createdAt: Value(createdAt),
    );
  }

  factory LocalStockMovement.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalStockMovement(
      id: serializer.fromJson<String>(json['id']),
      clientTxUuid: serializer.fromJson<String>(json['clientTxUuid']),
      branchId: serializer.fromJson<String>(json['branchId']),
      productId: serializer.fromJson<String>(json['productId']),
      deltaQtyThousandths: serializer.fromJson<int>(
        json['deltaQtyThousandths'],
      ),
      referenceId: serializer.fromJson<String>(json['referenceId']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'clientTxUuid': serializer.toJson<String>(clientTxUuid),
      'branchId': serializer.toJson<String>(branchId),
      'productId': serializer.toJson<String>(productId),
      'deltaQtyThousandths': serializer.toJson<int>(deltaQtyThousandths),
      'referenceId': serializer.toJson<String>(referenceId),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  LocalStockMovement copyWith({
    String? id,
    String? clientTxUuid,
    String? branchId,
    String? productId,
    int? deltaQtyThousandths,
    String? referenceId,
    DateTime? createdAt,
  }) => LocalStockMovement(
    id: id ?? this.id,
    clientTxUuid: clientTxUuid ?? this.clientTxUuid,
    branchId: branchId ?? this.branchId,
    productId: productId ?? this.productId,
    deltaQtyThousandths: deltaQtyThousandths ?? this.deltaQtyThousandths,
    referenceId: referenceId ?? this.referenceId,
    createdAt: createdAt ?? this.createdAt,
  );
  LocalStockMovement copyWithCompanion(LocalStockMovementsCompanion data) {
    return LocalStockMovement(
      id: data.id.present ? data.id.value : this.id,
      clientTxUuid: data.clientTxUuid.present
          ? data.clientTxUuid.value
          : this.clientTxUuid,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      productId: data.productId.present ? data.productId.value : this.productId,
      deltaQtyThousandths: data.deltaQtyThousandths.present
          ? data.deltaQtyThousandths.value
          : this.deltaQtyThousandths,
      referenceId: data.referenceId.present
          ? data.referenceId.value
          : this.referenceId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalStockMovement(')
          ..write('id: $id, ')
          ..write('clientTxUuid: $clientTxUuid, ')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('deltaQtyThousandths: $deltaQtyThousandths, ')
          ..write('referenceId: $referenceId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    clientTxUuid,
    branchId,
    productId,
    deltaQtyThousandths,
    referenceId,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalStockMovement &&
          other.id == this.id &&
          other.clientTxUuid == this.clientTxUuid &&
          other.branchId == this.branchId &&
          other.productId == this.productId &&
          other.deltaQtyThousandths == this.deltaQtyThousandths &&
          other.referenceId == this.referenceId &&
          other.createdAt == this.createdAt);
}

class LocalStockMovementsCompanion extends UpdateCompanion<LocalStockMovement> {
  final Value<String> id;
  final Value<String> clientTxUuid;
  final Value<String> branchId;
  final Value<String> productId;
  final Value<int> deltaQtyThousandths;
  final Value<String> referenceId;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const LocalStockMovementsCompanion({
    this.id = const Value.absent(),
    this.clientTxUuid = const Value.absent(),
    this.branchId = const Value.absent(),
    this.productId = const Value.absent(),
    this.deltaQtyThousandths = const Value.absent(),
    this.referenceId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalStockMovementsCompanion.insert({
    required String id,
    required String clientTxUuid,
    required String branchId,
    required String productId,
    required int deltaQtyThousandths,
    required String referenceId,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       clientTxUuid = Value(clientTxUuid),
       branchId = Value(branchId),
       productId = Value(productId),
       deltaQtyThousandths = Value(deltaQtyThousandths),
       referenceId = Value(referenceId),
       createdAt = Value(createdAt);
  static Insertable<LocalStockMovement> custom({
    Expression<String>? id,
    Expression<String>? clientTxUuid,
    Expression<String>? branchId,
    Expression<String>? productId,
    Expression<int>? deltaQtyThousandths,
    Expression<String>? referenceId,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (clientTxUuid != null) 'client_tx_uuid': clientTxUuid,
      if (branchId != null) 'branch_id': branchId,
      if (productId != null) 'product_id': productId,
      if (deltaQtyThousandths != null)
        'delta_qty_thousandths': deltaQtyThousandths,
      if (referenceId != null) 'reference_id': referenceId,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalStockMovementsCompanion copyWith({
    Value<String>? id,
    Value<String>? clientTxUuid,
    Value<String>? branchId,
    Value<String>? productId,
    Value<int>? deltaQtyThousandths,
    Value<String>? referenceId,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return LocalStockMovementsCompanion(
      id: id ?? this.id,
      clientTxUuid: clientTxUuid ?? this.clientTxUuid,
      branchId: branchId ?? this.branchId,
      productId: productId ?? this.productId,
      deltaQtyThousandths: deltaQtyThousandths ?? this.deltaQtyThousandths,
      referenceId: referenceId ?? this.referenceId,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (clientTxUuid.present) {
      map['client_tx_uuid'] = Variable<String>(clientTxUuid.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (deltaQtyThousandths.present) {
      map['delta_qty_thousandths'] = Variable<int>(deltaQtyThousandths.value);
    }
    if (referenceId.present) {
      map['reference_id'] = Variable<String>(referenceId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalStockMovementsCompanion(')
          ..write('id: $id, ')
          ..write('clientTxUuid: $clientTxUuid, ')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('deltaQtyThousandths: $deltaQtyThousandths, ')
          ..write('referenceId: $referenceId, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncOutboxTable extends SyncOutbox
    with TableInfo<$SyncOutboxTable, SyncOutboxData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncOutboxTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _clientTxUuidMeta = const VerificationMeta(
    'clientTxUuid',
  );
  @override
  late final GeneratedColumn<String> clientTxUuid = GeneratedColumn<String>(
    'client_tx_uuid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _dependsOnTxUuidMeta = const VerificationMeta(
    'dependsOnTxUuid',
  );
  @override
  late final GeneratedColumn<String> dependsOnTxUuid = GeneratedColumn<String>(
    'depends_on_tx_uuid',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _eventTypeMeta = const VerificationMeta(
    'eventType',
  );
  @override
  late final GeneratedColumn<String> eventType = GeneratedColumn<String>(
    'event_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _committedServerSyncSeqMeta =
      const VerificationMeta('committedServerSyncSeq');
  @override
  late final GeneratedColumn<int> committedServerSyncSeq = GeneratedColumn<int>(
    'committed_server_sync_seq',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _syncedAppliedInPullMeta =
      const VerificationMeta('syncedAppliedInPull');
  @override
  late final GeneratedColumn<bool> syncedAppliedInPull = GeneratedColumn<bool>(
    'synced_applied_in_pull',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("synced_applied_in_pull" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _goodsPhysicallyMovedMeta =
      const VerificationMeta('goodsPhysicallyMoved');
  @override
  late final GeneratedColumn<bool> goodsPhysicallyMoved = GeneratedColumn<bool>(
    'goods_physically_moved',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("goods_physically_moved" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _retryCountMeta = const VerificationMeta(
    'retryCount',
  );
  @override
  late final GeneratedColumn<int> retryCount = GeneratedColumn<int>(
    'retry_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    clientTxUuid,
    dependsOnTxUuid,
    eventType,
    payloadJson,
    status,
    committedServerSyncSeq,
    syncedAppliedInPull,
    goodsPhysicallyMoved,
    retryCount,
    lastError,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_outbox';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncOutboxData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('client_tx_uuid')) {
      context.handle(
        _clientTxUuidMeta,
        clientTxUuid.isAcceptableOrUnknown(
          data['client_tx_uuid']!,
          _clientTxUuidMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientTxUuidMeta);
    }
    if (data.containsKey('depends_on_tx_uuid')) {
      context.handle(
        _dependsOnTxUuidMeta,
        dependsOnTxUuid.isAcceptableOrUnknown(
          data['depends_on_tx_uuid']!,
          _dependsOnTxUuidMeta,
        ),
      );
    }
    if (data.containsKey('event_type')) {
      context.handle(
        _eventTypeMeta,
        eventType.isAcceptableOrUnknown(data['event_type']!, _eventTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_eventTypeMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('committed_server_sync_seq')) {
      context.handle(
        _committedServerSyncSeqMeta,
        committedServerSyncSeq.isAcceptableOrUnknown(
          data['committed_server_sync_seq']!,
          _committedServerSyncSeqMeta,
        ),
      );
    }
    if (data.containsKey('synced_applied_in_pull')) {
      context.handle(
        _syncedAppliedInPullMeta,
        syncedAppliedInPull.isAcceptableOrUnknown(
          data['synced_applied_in_pull']!,
          _syncedAppliedInPullMeta,
        ),
      );
    }
    if (data.containsKey('goods_physically_moved')) {
      context.handle(
        _goodsPhysicallyMovedMeta,
        goodsPhysicallyMoved.isAcceptableOrUnknown(
          data['goods_physically_moved']!,
          _goodsPhysicallyMovedMeta,
        ),
      );
    }
    if (data.containsKey('retry_count')) {
      context.handle(
        _retryCountMeta,
        retryCount.isAcceptableOrUnknown(data['retry_count']!, _retryCountMeta),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SyncOutboxData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncOutboxData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      clientTxUuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_tx_uuid'],
      )!,
      dependsOnTxUuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}depends_on_tx_uuid'],
      ),
      eventType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_type'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      committedServerSyncSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}committed_server_sync_seq'],
      ),
      syncedAppliedInPull: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}synced_applied_in_pull'],
      )!,
      goodsPhysicallyMoved: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}goods_physically_moved'],
      )!,
      retryCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}retry_count'],
      )!,
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SyncOutboxTable createAlias(String alias) {
    return $SyncOutboxTable(attachedDatabase, alias);
  }
}

class SyncOutboxData extends DataClass implements Insertable<SyncOutboxData> {
  final String id;
  final String clientTxUuid;
  final String? dependsOnTxUuid;
  final String eventType;
  final String payloadJson;
  final String status;
  final int? committedServerSyncSeq;
  final bool syncedAppliedInPull;
  final bool goodsPhysicallyMoved;
  final int retryCount;
  final String? lastError;
  final DateTime createdAt;
  const SyncOutboxData({
    required this.id,
    required this.clientTxUuid,
    this.dependsOnTxUuid,
    required this.eventType,
    required this.payloadJson,
    required this.status,
    this.committedServerSyncSeq,
    required this.syncedAppliedInPull,
    required this.goodsPhysicallyMoved,
    required this.retryCount,
    this.lastError,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['client_tx_uuid'] = Variable<String>(clientTxUuid);
    if (!nullToAbsent || dependsOnTxUuid != null) {
      map['depends_on_tx_uuid'] = Variable<String>(dependsOnTxUuid);
    }
    map['event_type'] = Variable<String>(eventType);
    map['payload_json'] = Variable<String>(payloadJson);
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || committedServerSyncSeq != null) {
      map['committed_server_sync_seq'] = Variable<int>(committedServerSyncSeq);
    }
    map['synced_applied_in_pull'] = Variable<bool>(syncedAppliedInPull);
    map['goods_physically_moved'] = Variable<bool>(goodsPhysicallyMoved);
    map['retry_count'] = Variable<int>(retryCount);
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  SyncOutboxCompanion toCompanion(bool nullToAbsent) {
    return SyncOutboxCompanion(
      id: Value(id),
      clientTxUuid: Value(clientTxUuid),
      dependsOnTxUuid: dependsOnTxUuid == null && nullToAbsent
          ? const Value.absent()
          : Value(dependsOnTxUuid),
      eventType: Value(eventType),
      payloadJson: Value(payloadJson),
      status: Value(status),
      committedServerSyncSeq: committedServerSyncSeq == null && nullToAbsent
          ? const Value.absent()
          : Value(committedServerSyncSeq),
      syncedAppliedInPull: Value(syncedAppliedInPull),
      goodsPhysicallyMoved: Value(goodsPhysicallyMoved),
      retryCount: Value(retryCount),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
      createdAt: Value(createdAt),
    );
  }

  factory SyncOutboxData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncOutboxData(
      id: serializer.fromJson<String>(json['id']),
      clientTxUuid: serializer.fromJson<String>(json['clientTxUuid']),
      dependsOnTxUuid: serializer.fromJson<String?>(json['dependsOnTxUuid']),
      eventType: serializer.fromJson<String>(json['eventType']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      status: serializer.fromJson<String>(json['status']),
      committedServerSyncSeq: serializer.fromJson<int?>(
        json['committedServerSyncSeq'],
      ),
      syncedAppliedInPull: serializer.fromJson<bool>(
        json['syncedAppliedInPull'],
      ),
      goodsPhysicallyMoved: serializer.fromJson<bool>(
        json['goodsPhysicallyMoved'],
      ),
      retryCount: serializer.fromJson<int>(json['retryCount']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'clientTxUuid': serializer.toJson<String>(clientTxUuid),
      'dependsOnTxUuid': serializer.toJson<String?>(dependsOnTxUuid),
      'eventType': serializer.toJson<String>(eventType),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'status': serializer.toJson<String>(status),
      'committedServerSyncSeq': serializer.toJson<int?>(committedServerSyncSeq),
      'syncedAppliedInPull': serializer.toJson<bool>(syncedAppliedInPull),
      'goodsPhysicallyMoved': serializer.toJson<bool>(goodsPhysicallyMoved),
      'retryCount': serializer.toJson<int>(retryCount),
      'lastError': serializer.toJson<String?>(lastError),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  SyncOutboxData copyWith({
    String? id,
    String? clientTxUuid,
    Value<String?> dependsOnTxUuid = const Value.absent(),
    String? eventType,
    String? payloadJson,
    String? status,
    Value<int?> committedServerSyncSeq = const Value.absent(),
    bool? syncedAppliedInPull,
    bool? goodsPhysicallyMoved,
    int? retryCount,
    Value<String?> lastError = const Value.absent(),
    DateTime? createdAt,
  }) => SyncOutboxData(
    id: id ?? this.id,
    clientTxUuid: clientTxUuid ?? this.clientTxUuid,
    dependsOnTxUuid: dependsOnTxUuid.present
        ? dependsOnTxUuid.value
        : this.dependsOnTxUuid,
    eventType: eventType ?? this.eventType,
    payloadJson: payloadJson ?? this.payloadJson,
    status: status ?? this.status,
    committedServerSyncSeq: committedServerSyncSeq.present
        ? committedServerSyncSeq.value
        : this.committedServerSyncSeq,
    syncedAppliedInPull: syncedAppliedInPull ?? this.syncedAppliedInPull,
    goodsPhysicallyMoved: goodsPhysicallyMoved ?? this.goodsPhysicallyMoved,
    retryCount: retryCount ?? this.retryCount,
    lastError: lastError.present ? lastError.value : this.lastError,
    createdAt: createdAt ?? this.createdAt,
  );
  SyncOutboxData copyWithCompanion(SyncOutboxCompanion data) {
    return SyncOutboxData(
      id: data.id.present ? data.id.value : this.id,
      clientTxUuid: data.clientTxUuid.present
          ? data.clientTxUuid.value
          : this.clientTxUuid,
      dependsOnTxUuid: data.dependsOnTxUuid.present
          ? data.dependsOnTxUuid.value
          : this.dependsOnTxUuid,
      eventType: data.eventType.present ? data.eventType.value : this.eventType,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      status: data.status.present ? data.status.value : this.status,
      committedServerSyncSeq: data.committedServerSyncSeq.present
          ? data.committedServerSyncSeq.value
          : this.committedServerSyncSeq,
      syncedAppliedInPull: data.syncedAppliedInPull.present
          ? data.syncedAppliedInPull.value
          : this.syncedAppliedInPull,
      goodsPhysicallyMoved: data.goodsPhysicallyMoved.present
          ? data.goodsPhysicallyMoved.value
          : this.goodsPhysicallyMoved,
      retryCount: data.retryCount.present
          ? data.retryCount.value
          : this.retryCount,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncOutboxData(')
          ..write('id: $id, ')
          ..write('clientTxUuid: $clientTxUuid, ')
          ..write('dependsOnTxUuid: $dependsOnTxUuid, ')
          ..write('eventType: $eventType, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('status: $status, ')
          ..write('committedServerSyncSeq: $committedServerSyncSeq, ')
          ..write('syncedAppliedInPull: $syncedAppliedInPull, ')
          ..write('goodsPhysicallyMoved: $goodsPhysicallyMoved, ')
          ..write('retryCount: $retryCount, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    clientTxUuid,
    dependsOnTxUuid,
    eventType,
    payloadJson,
    status,
    committedServerSyncSeq,
    syncedAppliedInPull,
    goodsPhysicallyMoved,
    retryCount,
    lastError,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncOutboxData &&
          other.id == this.id &&
          other.clientTxUuid == this.clientTxUuid &&
          other.dependsOnTxUuid == this.dependsOnTxUuid &&
          other.eventType == this.eventType &&
          other.payloadJson == this.payloadJson &&
          other.status == this.status &&
          other.committedServerSyncSeq == this.committedServerSyncSeq &&
          other.syncedAppliedInPull == this.syncedAppliedInPull &&
          other.goodsPhysicallyMoved == this.goodsPhysicallyMoved &&
          other.retryCount == this.retryCount &&
          other.lastError == this.lastError &&
          other.createdAt == this.createdAt);
}

class SyncOutboxCompanion extends UpdateCompanion<SyncOutboxData> {
  final Value<String> id;
  final Value<String> clientTxUuid;
  final Value<String?> dependsOnTxUuid;
  final Value<String> eventType;
  final Value<String> payloadJson;
  final Value<String> status;
  final Value<int?> committedServerSyncSeq;
  final Value<bool> syncedAppliedInPull;
  final Value<bool> goodsPhysicallyMoved;
  final Value<int> retryCount;
  final Value<String?> lastError;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const SyncOutboxCompanion({
    this.id = const Value.absent(),
    this.clientTxUuid = const Value.absent(),
    this.dependsOnTxUuid = const Value.absent(),
    this.eventType = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.status = const Value.absent(),
    this.committedServerSyncSeq = const Value.absent(),
    this.syncedAppliedInPull = const Value.absent(),
    this.goodsPhysicallyMoved = const Value.absent(),
    this.retryCount = const Value.absent(),
    this.lastError = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncOutboxCompanion.insert({
    required String id,
    required String clientTxUuid,
    this.dependsOnTxUuid = const Value.absent(),
    required String eventType,
    required String payloadJson,
    this.status = const Value.absent(),
    this.committedServerSyncSeq = const Value.absent(),
    this.syncedAppliedInPull = const Value.absent(),
    this.goodsPhysicallyMoved = const Value.absent(),
    this.retryCount = const Value.absent(),
    this.lastError = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       clientTxUuid = Value(clientTxUuid),
       eventType = Value(eventType),
       payloadJson = Value(payloadJson),
       createdAt = Value(createdAt);
  static Insertable<SyncOutboxData> custom({
    Expression<String>? id,
    Expression<String>? clientTxUuid,
    Expression<String>? dependsOnTxUuid,
    Expression<String>? eventType,
    Expression<String>? payloadJson,
    Expression<String>? status,
    Expression<int>? committedServerSyncSeq,
    Expression<bool>? syncedAppliedInPull,
    Expression<bool>? goodsPhysicallyMoved,
    Expression<int>? retryCount,
    Expression<String>? lastError,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (clientTxUuid != null) 'client_tx_uuid': clientTxUuid,
      if (dependsOnTxUuid != null) 'depends_on_tx_uuid': dependsOnTxUuid,
      if (eventType != null) 'event_type': eventType,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (status != null) 'status': status,
      if (committedServerSyncSeq != null)
        'committed_server_sync_seq': committedServerSyncSeq,
      if (syncedAppliedInPull != null)
        'synced_applied_in_pull': syncedAppliedInPull,
      if (goodsPhysicallyMoved != null)
        'goods_physically_moved': goodsPhysicallyMoved,
      if (retryCount != null) 'retry_count': retryCount,
      if (lastError != null) 'last_error': lastError,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncOutboxCompanion copyWith({
    Value<String>? id,
    Value<String>? clientTxUuid,
    Value<String?>? dependsOnTxUuid,
    Value<String>? eventType,
    Value<String>? payloadJson,
    Value<String>? status,
    Value<int?>? committedServerSyncSeq,
    Value<bool>? syncedAppliedInPull,
    Value<bool>? goodsPhysicallyMoved,
    Value<int>? retryCount,
    Value<String?>? lastError,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return SyncOutboxCompanion(
      id: id ?? this.id,
      clientTxUuid: clientTxUuid ?? this.clientTxUuid,
      dependsOnTxUuid: dependsOnTxUuid ?? this.dependsOnTxUuid,
      eventType: eventType ?? this.eventType,
      payloadJson: payloadJson ?? this.payloadJson,
      status: status ?? this.status,
      committedServerSyncSeq:
          committedServerSyncSeq ?? this.committedServerSyncSeq,
      syncedAppliedInPull: syncedAppliedInPull ?? this.syncedAppliedInPull,
      goodsPhysicallyMoved: goodsPhysicallyMoved ?? this.goodsPhysicallyMoved,
      retryCount: retryCount ?? this.retryCount,
      lastError: lastError ?? this.lastError,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (clientTxUuid.present) {
      map['client_tx_uuid'] = Variable<String>(clientTxUuid.value);
    }
    if (dependsOnTxUuid.present) {
      map['depends_on_tx_uuid'] = Variable<String>(dependsOnTxUuid.value);
    }
    if (eventType.present) {
      map['event_type'] = Variable<String>(eventType.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (committedServerSyncSeq.present) {
      map['committed_server_sync_seq'] = Variable<int>(
        committedServerSyncSeq.value,
      );
    }
    if (syncedAppliedInPull.present) {
      map['synced_applied_in_pull'] = Variable<bool>(syncedAppliedInPull.value);
    }
    if (goodsPhysicallyMoved.present) {
      map['goods_physically_moved'] = Variable<bool>(
        goodsPhysicallyMoved.value,
      );
    }
    if (retryCount.present) {
      map['retry_count'] = Variable<int>(retryCount.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncOutboxCompanion(')
          ..write('id: $id, ')
          ..write('clientTxUuid: $clientTxUuid, ')
          ..write('dependsOnTxUuid: $dependsOnTxUuid, ')
          ..write('eventType: $eventType, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('status: $status, ')
          ..write('committedServerSyncSeq: $committedServerSyncSeq, ')
          ..write('syncedAppliedInPull: $syncedAppliedInPull, ')
          ..write('goodsPhysicallyMoved: $goodsPhysicallyMoved, ')
          ..write('retryCount: $retryCount, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalSecurityStatesTable extends LocalSecurityStates
    with TableInfo<$LocalSecurityStatesTable, LocalSecurityState> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalSecurityStatesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('singleton'),
  );
  static const VerificationMeta _lastKnownUtcAtMeta = const VerificationMeta(
    'lastKnownUtcAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastKnownUtcAt =
      GeneratedColumn<DateTime>(
        'last_known_utc_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _monotonicCheckpointUtcAtMeta =
      const VerificationMeta('monotonicCheckpointUtcAt');
  @override
  late final GeneratedColumn<DateTime> monotonicCheckpointUtcAt =
      GeneratedColumn<DateTime>(
        'monotonic_checkpoint_utc_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _isTimeUnverifiedModeMeta =
      const VerificationMeta('isTimeUnverifiedMode');
  @override
  late final GeneratedColumn<bool> isTimeUnverifiedMode = GeneratedColumn<bool>(
    'is_time_unverified_mode',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_time_unverified_mode" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _unverifiedAppUsageMsMeta =
      const VerificationMeta('unverifiedAppUsageMs');
  @override
  late final GeneratedColumn<int> unverifiedAppUsageMs = GeneratedColumn<int>(
    'unverified_app_usage_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastOnlineVerifiedAtMeta =
      const VerificationMeta('lastOnlineVerifiedAt');
  @override
  late final GeneratedColumn<DateTime> lastOnlineVerifiedAt =
      GeneratedColumn<DateTime>(
        'last_online_verified_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _workstationCodeMeta = const VerificationMeta(
    'workstationCode',
  );
  @override
  late final GeneratedColumn<String> workstationCode = GeneratedColumn<String>(
    'workstation_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _localSchemaVersionMeta =
      const VerificationMeta('localSchemaVersion');
  @override
  late final GeneratedColumn<int> localSchemaVersion = GeneratedColumn<int>(
    'local_schema_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(2),
  );
  static const VerificationMeta _lastBackupAtMeta = const VerificationMeta(
    'lastBackupAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastBackupAt = GeneratedColumn<DateTime>(
    'last_backup_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    lastKnownUtcAt,
    monotonicCheckpointUtcAt,
    isTimeUnverifiedMode,
    unverifiedAppUsageMs,
    lastOnlineVerifiedAt,
    workstationCode,
    localSchemaVersion,
    lastBackupAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_security_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalSecurityState> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('last_known_utc_at')) {
      context.handle(
        _lastKnownUtcAtMeta,
        lastKnownUtcAt.isAcceptableOrUnknown(
          data['last_known_utc_at']!,
          _lastKnownUtcAtMeta,
        ),
      );
    }
    if (data.containsKey('monotonic_checkpoint_utc_at')) {
      context.handle(
        _monotonicCheckpointUtcAtMeta,
        monotonicCheckpointUtcAt.isAcceptableOrUnknown(
          data['monotonic_checkpoint_utc_at']!,
          _monotonicCheckpointUtcAtMeta,
        ),
      );
    }
    if (data.containsKey('is_time_unverified_mode')) {
      context.handle(
        _isTimeUnverifiedModeMeta,
        isTimeUnverifiedMode.isAcceptableOrUnknown(
          data['is_time_unverified_mode']!,
          _isTimeUnverifiedModeMeta,
        ),
      );
    }
    if (data.containsKey('unverified_app_usage_ms')) {
      context.handle(
        _unverifiedAppUsageMsMeta,
        unverifiedAppUsageMs.isAcceptableOrUnknown(
          data['unverified_app_usage_ms']!,
          _unverifiedAppUsageMsMeta,
        ),
      );
    }
    if (data.containsKey('last_online_verified_at')) {
      context.handle(
        _lastOnlineVerifiedAtMeta,
        lastOnlineVerifiedAt.isAcceptableOrUnknown(
          data['last_online_verified_at']!,
          _lastOnlineVerifiedAtMeta,
        ),
      );
    }
    if (data.containsKey('workstation_code')) {
      context.handle(
        _workstationCodeMeta,
        workstationCode.isAcceptableOrUnknown(
          data['workstation_code']!,
          _workstationCodeMeta,
        ),
      );
    }
    if (data.containsKey('local_schema_version')) {
      context.handle(
        _localSchemaVersionMeta,
        localSchemaVersion.isAcceptableOrUnknown(
          data['local_schema_version']!,
          _localSchemaVersionMeta,
        ),
      );
    }
    if (data.containsKey('last_backup_at')) {
      context.handle(
        _lastBackupAtMeta,
        lastBackupAt.isAcceptableOrUnknown(
          data['last_backup_at']!,
          _lastBackupAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalSecurityState map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalSecurityState(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      lastKnownUtcAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_known_utc_at'],
      ),
      monotonicCheckpointUtcAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}monotonic_checkpoint_utc_at'],
      ),
      isTimeUnverifiedMode: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_time_unverified_mode'],
      )!,
      unverifiedAppUsageMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unverified_app_usage_ms'],
      )!,
      lastOnlineVerifiedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_online_verified_at'],
      ),
      workstationCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}workstation_code'],
      ),
      localSchemaVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}local_schema_version'],
      )!,
      lastBackupAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_backup_at'],
      ),
    );
  }

  @override
  $LocalSecurityStatesTable createAlias(String alias) {
    return $LocalSecurityStatesTable(attachedDatabase, alias);
  }
}

class LocalSecurityState extends DataClass
    implements Insertable<LocalSecurityState> {
  final String id;
  final DateTime? lastKnownUtcAt;
  final DateTime? monotonicCheckpointUtcAt;
  final bool isTimeUnverifiedMode;
  final int unverifiedAppUsageMs;
  final DateTime? lastOnlineVerifiedAt;
  final String? workstationCode;
  final int localSchemaVersion;
  final DateTime? lastBackupAt;
  const LocalSecurityState({
    required this.id,
    this.lastKnownUtcAt,
    this.monotonicCheckpointUtcAt,
    required this.isTimeUnverifiedMode,
    required this.unverifiedAppUsageMs,
    this.lastOnlineVerifiedAt,
    this.workstationCode,
    required this.localSchemaVersion,
    this.lastBackupAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || lastKnownUtcAt != null) {
      map['last_known_utc_at'] = Variable<DateTime>(lastKnownUtcAt);
    }
    if (!nullToAbsent || monotonicCheckpointUtcAt != null) {
      map['monotonic_checkpoint_utc_at'] = Variable<DateTime>(
        monotonicCheckpointUtcAt,
      );
    }
    map['is_time_unverified_mode'] = Variable<bool>(isTimeUnverifiedMode);
    map['unverified_app_usage_ms'] = Variable<int>(unverifiedAppUsageMs);
    if (!nullToAbsent || lastOnlineVerifiedAt != null) {
      map['last_online_verified_at'] = Variable<DateTime>(lastOnlineVerifiedAt);
    }
    if (!nullToAbsent || workstationCode != null) {
      map['workstation_code'] = Variable<String>(workstationCode);
    }
    map['local_schema_version'] = Variable<int>(localSchemaVersion);
    if (!nullToAbsent || lastBackupAt != null) {
      map['last_backup_at'] = Variable<DateTime>(lastBackupAt);
    }
    return map;
  }

  LocalSecurityStatesCompanion toCompanion(bool nullToAbsent) {
    return LocalSecurityStatesCompanion(
      id: Value(id),
      lastKnownUtcAt: lastKnownUtcAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastKnownUtcAt),
      monotonicCheckpointUtcAt: monotonicCheckpointUtcAt == null && nullToAbsent
          ? const Value.absent()
          : Value(monotonicCheckpointUtcAt),
      isTimeUnverifiedMode: Value(isTimeUnverifiedMode),
      unverifiedAppUsageMs: Value(unverifiedAppUsageMs),
      lastOnlineVerifiedAt: lastOnlineVerifiedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastOnlineVerifiedAt),
      workstationCode: workstationCode == null && nullToAbsent
          ? const Value.absent()
          : Value(workstationCode),
      localSchemaVersion: Value(localSchemaVersion),
      lastBackupAt: lastBackupAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastBackupAt),
    );
  }

  factory LocalSecurityState.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalSecurityState(
      id: serializer.fromJson<String>(json['id']),
      lastKnownUtcAt: serializer.fromJson<DateTime?>(json['lastKnownUtcAt']),
      monotonicCheckpointUtcAt: serializer.fromJson<DateTime?>(
        json['monotonicCheckpointUtcAt'],
      ),
      isTimeUnverifiedMode: serializer.fromJson<bool>(
        json['isTimeUnverifiedMode'],
      ),
      unverifiedAppUsageMs: serializer.fromJson<int>(
        json['unverifiedAppUsageMs'],
      ),
      lastOnlineVerifiedAt: serializer.fromJson<DateTime?>(
        json['lastOnlineVerifiedAt'],
      ),
      workstationCode: serializer.fromJson<String?>(json['workstationCode']),
      localSchemaVersion: serializer.fromJson<int>(json['localSchemaVersion']),
      lastBackupAt: serializer.fromJson<DateTime?>(json['lastBackupAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'lastKnownUtcAt': serializer.toJson<DateTime?>(lastKnownUtcAt),
      'monotonicCheckpointUtcAt': serializer.toJson<DateTime?>(
        monotonicCheckpointUtcAt,
      ),
      'isTimeUnverifiedMode': serializer.toJson<bool>(isTimeUnverifiedMode),
      'unverifiedAppUsageMs': serializer.toJson<int>(unverifiedAppUsageMs),
      'lastOnlineVerifiedAt': serializer.toJson<DateTime?>(
        lastOnlineVerifiedAt,
      ),
      'workstationCode': serializer.toJson<String?>(workstationCode),
      'localSchemaVersion': serializer.toJson<int>(localSchemaVersion),
      'lastBackupAt': serializer.toJson<DateTime?>(lastBackupAt),
    };
  }

  LocalSecurityState copyWith({
    String? id,
    Value<DateTime?> lastKnownUtcAt = const Value.absent(),
    Value<DateTime?> monotonicCheckpointUtcAt = const Value.absent(),
    bool? isTimeUnverifiedMode,
    int? unverifiedAppUsageMs,
    Value<DateTime?> lastOnlineVerifiedAt = const Value.absent(),
    Value<String?> workstationCode = const Value.absent(),
    int? localSchemaVersion,
    Value<DateTime?> lastBackupAt = const Value.absent(),
  }) => LocalSecurityState(
    id: id ?? this.id,
    lastKnownUtcAt: lastKnownUtcAt.present
        ? lastKnownUtcAt.value
        : this.lastKnownUtcAt,
    monotonicCheckpointUtcAt: monotonicCheckpointUtcAt.present
        ? monotonicCheckpointUtcAt.value
        : this.monotonicCheckpointUtcAt,
    isTimeUnverifiedMode: isTimeUnverifiedMode ?? this.isTimeUnverifiedMode,
    unverifiedAppUsageMs: unverifiedAppUsageMs ?? this.unverifiedAppUsageMs,
    lastOnlineVerifiedAt: lastOnlineVerifiedAt.present
        ? lastOnlineVerifiedAt.value
        : this.lastOnlineVerifiedAt,
    workstationCode: workstationCode.present
        ? workstationCode.value
        : this.workstationCode,
    localSchemaVersion: localSchemaVersion ?? this.localSchemaVersion,
    lastBackupAt: lastBackupAt.present ? lastBackupAt.value : this.lastBackupAt,
  );
  LocalSecurityState copyWithCompanion(LocalSecurityStatesCompanion data) {
    return LocalSecurityState(
      id: data.id.present ? data.id.value : this.id,
      lastKnownUtcAt: data.lastKnownUtcAt.present
          ? data.lastKnownUtcAt.value
          : this.lastKnownUtcAt,
      monotonicCheckpointUtcAt: data.monotonicCheckpointUtcAt.present
          ? data.monotonicCheckpointUtcAt.value
          : this.monotonicCheckpointUtcAt,
      isTimeUnverifiedMode: data.isTimeUnverifiedMode.present
          ? data.isTimeUnverifiedMode.value
          : this.isTimeUnverifiedMode,
      unverifiedAppUsageMs: data.unverifiedAppUsageMs.present
          ? data.unverifiedAppUsageMs.value
          : this.unverifiedAppUsageMs,
      lastOnlineVerifiedAt: data.lastOnlineVerifiedAt.present
          ? data.lastOnlineVerifiedAt.value
          : this.lastOnlineVerifiedAt,
      workstationCode: data.workstationCode.present
          ? data.workstationCode.value
          : this.workstationCode,
      localSchemaVersion: data.localSchemaVersion.present
          ? data.localSchemaVersion.value
          : this.localSchemaVersion,
      lastBackupAt: data.lastBackupAt.present
          ? data.lastBackupAt.value
          : this.lastBackupAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalSecurityState(')
          ..write('id: $id, ')
          ..write('lastKnownUtcAt: $lastKnownUtcAt, ')
          ..write('monotonicCheckpointUtcAt: $monotonicCheckpointUtcAt, ')
          ..write('isTimeUnverifiedMode: $isTimeUnverifiedMode, ')
          ..write('unverifiedAppUsageMs: $unverifiedAppUsageMs, ')
          ..write('lastOnlineVerifiedAt: $lastOnlineVerifiedAt, ')
          ..write('workstationCode: $workstationCode, ')
          ..write('localSchemaVersion: $localSchemaVersion, ')
          ..write('lastBackupAt: $lastBackupAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    lastKnownUtcAt,
    monotonicCheckpointUtcAt,
    isTimeUnverifiedMode,
    unverifiedAppUsageMs,
    lastOnlineVerifiedAt,
    workstationCode,
    localSchemaVersion,
    lastBackupAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalSecurityState &&
          other.id == this.id &&
          other.lastKnownUtcAt == this.lastKnownUtcAt &&
          other.monotonicCheckpointUtcAt == this.monotonicCheckpointUtcAt &&
          other.isTimeUnverifiedMode == this.isTimeUnverifiedMode &&
          other.unverifiedAppUsageMs == this.unverifiedAppUsageMs &&
          other.lastOnlineVerifiedAt == this.lastOnlineVerifiedAt &&
          other.workstationCode == this.workstationCode &&
          other.localSchemaVersion == this.localSchemaVersion &&
          other.lastBackupAt == this.lastBackupAt);
}

class LocalSecurityStatesCompanion extends UpdateCompanion<LocalSecurityState> {
  final Value<String> id;
  final Value<DateTime?> lastKnownUtcAt;
  final Value<DateTime?> monotonicCheckpointUtcAt;
  final Value<bool> isTimeUnverifiedMode;
  final Value<int> unverifiedAppUsageMs;
  final Value<DateTime?> lastOnlineVerifiedAt;
  final Value<String?> workstationCode;
  final Value<int> localSchemaVersion;
  final Value<DateTime?> lastBackupAt;
  final Value<int> rowid;
  const LocalSecurityStatesCompanion({
    this.id = const Value.absent(),
    this.lastKnownUtcAt = const Value.absent(),
    this.monotonicCheckpointUtcAt = const Value.absent(),
    this.isTimeUnverifiedMode = const Value.absent(),
    this.unverifiedAppUsageMs = const Value.absent(),
    this.lastOnlineVerifiedAt = const Value.absent(),
    this.workstationCode = const Value.absent(),
    this.localSchemaVersion = const Value.absent(),
    this.lastBackupAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalSecurityStatesCompanion.insert({
    this.id = const Value.absent(),
    this.lastKnownUtcAt = const Value.absent(),
    this.monotonicCheckpointUtcAt = const Value.absent(),
    this.isTimeUnverifiedMode = const Value.absent(),
    this.unverifiedAppUsageMs = const Value.absent(),
    this.lastOnlineVerifiedAt = const Value.absent(),
    this.workstationCode = const Value.absent(),
    this.localSchemaVersion = const Value.absent(),
    this.lastBackupAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  static Insertable<LocalSecurityState> custom({
    Expression<String>? id,
    Expression<DateTime>? lastKnownUtcAt,
    Expression<DateTime>? monotonicCheckpointUtcAt,
    Expression<bool>? isTimeUnverifiedMode,
    Expression<int>? unverifiedAppUsageMs,
    Expression<DateTime>? lastOnlineVerifiedAt,
    Expression<String>? workstationCode,
    Expression<int>? localSchemaVersion,
    Expression<DateTime>? lastBackupAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (lastKnownUtcAt != null) 'last_known_utc_at': lastKnownUtcAt,
      if (monotonicCheckpointUtcAt != null)
        'monotonic_checkpoint_utc_at': monotonicCheckpointUtcAt,
      if (isTimeUnverifiedMode != null)
        'is_time_unverified_mode': isTimeUnverifiedMode,
      if (unverifiedAppUsageMs != null)
        'unverified_app_usage_ms': unverifiedAppUsageMs,
      if (lastOnlineVerifiedAt != null)
        'last_online_verified_at': lastOnlineVerifiedAt,
      if (workstationCode != null) 'workstation_code': workstationCode,
      if (localSchemaVersion != null)
        'local_schema_version': localSchemaVersion,
      if (lastBackupAt != null) 'last_backup_at': lastBackupAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalSecurityStatesCompanion copyWith({
    Value<String>? id,
    Value<DateTime?>? lastKnownUtcAt,
    Value<DateTime?>? monotonicCheckpointUtcAt,
    Value<bool>? isTimeUnverifiedMode,
    Value<int>? unverifiedAppUsageMs,
    Value<DateTime?>? lastOnlineVerifiedAt,
    Value<String?>? workstationCode,
    Value<int>? localSchemaVersion,
    Value<DateTime?>? lastBackupAt,
    Value<int>? rowid,
  }) {
    return LocalSecurityStatesCompanion(
      id: id ?? this.id,
      lastKnownUtcAt: lastKnownUtcAt ?? this.lastKnownUtcAt,
      monotonicCheckpointUtcAt:
          monotonicCheckpointUtcAt ?? this.monotonicCheckpointUtcAt,
      isTimeUnverifiedMode: isTimeUnverifiedMode ?? this.isTimeUnverifiedMode,
      unverifiedAppUsageMs: unverifiedAppUsageMs ?? this.unverifiedAppUsageMs,
      lastOnlineVerifiedAt: lastOnlineVerifiedAt ?? this.lastOnlineVerifiedAt,
      workstationCode: workstationCode ?? this.workstationCode,
      localSchemaVersion: localSchemaVersion ?? this.localSchemaVersion,
      lastBackupAt: lastBackupAt ?? this.lastBackupAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (lastKnownUtcAt.present) {
      map['last_known_utc_at'] = Variable<DateTime>(lastKnownUtcAt.value);
    }
    if (monotonicCheckpointUtcAt.present) {
      map['monotonic_checkpoint_utc_at'] = Variable<DateTime>(
        monotonicCheckpointUtcAt.value,
      );
    }
    if (isTimeUnverifiedMode.present) {
      map['is_time_unverified_mode'] = Variable<bool>(
        isTimeUnverifiedMode.value,
      );
    }
    if (unverifiedAppUsageMs.present) {
      map['unverified_app_usage_ms'] = Variable<int>(
        unverifiedAppUsageMs.value,
      );
    }
    if (lastOnlineVerifiedAt.present) {
      map['last_online_verified_at'] = Variable<DateTime>(
        lastOnlineVerifiedAt.value,
      );
    }
    if (workstationCode.present) {
      map['workstation_code'] = Variable<String>(workstationCode.value);
    }
    if (localSchemaVersion.present) {
      map['local_schema_version'] = Variable<int>(localSchemaVersion.value);
    }
    if (lastBackupAt.present) {
      map['last_backup_at'] = Variable<DateTime>(lastBackupAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalSecurityStatesCompanion(')
          ..write('id: $id, ')
          ..write('lastKnownUtcAt: $lastKnownUtcAt, ')
          ..write('monotonicCheckpointUtcAt: $monotonicCheckpointUtcAt, ')
          ..write('isTimeUnverifiedMode: $isTimeUnverifiedMode, ')
          ..write('unverifiedAppUsageMs: $unverifiedAppUsageMs, ')
          ..write('lastOnlineVerifiedAt: $lastOnlineVerifiedAt, ')
          ..write('workstationCode: $workstationCode, ')
          ..write('localSchemaVersion: $localSchemaVersion, ')
          ..write('lastBackupAt: $lastBackupAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncCursorsTable extends SyncCursors
    with TableInfo<$SyncCursorsTable, SyncCursor> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncCursorsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _tableNameMeta = const VerificationMeta(
    'tableName',
  );
  @override
  late final GeneratedColumn<String> tableName = GeneratedColumn<String>(
    'table_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastSyncSeqMeta = const VerificationMeta(
    'lastSyncSeq',
  );
  @override
  late final GeneratedColumn<int> lastSyncSeq = GeneratedColumn<int>(
    'last_sync_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastSyncedAtMeta = const VerificationMeta(
    'lastSyncedAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastSyncedAt = GeneratedColumn<DateTime>(
    'last_synced_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastDailyCountAuditAtMeta =
      const VerificationMeta('lastDailyCountAuditAt');
  @override
  late final GeneratedColumn<DateTime> lastDailyCountAuditAt =
      GeneratedColumn<DateTime>(
        'last_daily_count_audit_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [
    tableName,
    lastSyncSeq,
    lastSyncedAt,
    lastDailyCountAuditAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_cursors';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncCursor> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('table_name')) {
      context.handle(
        _tableNameMeta,
        tableName.isAcceptableOrUnknown(data['table_name']!, _tableNameMeta),
      );
    } else if (isInserting) {
      context.missing(_tableNameMeta);
    }
    if (data.containsKey('last_sync_seq')) {
      context.handle(
        _lastSyncSeqMeta,
        lastSyncSeq.isAcceptableOrUnknown(
          data['last_sync_seq']!,
          _lastSyncSeqMeta,
        ),
      );
    }
    if (data.containsKey('last_synced_at')) {
      context.handle(
        _lastSyncedAtMeta,
        lastSyncedAt.isAcceptableOrUnknown(
          data['last_synced_at']!,
          _lastSyncedAtMeta,
        ),
      );
    }
    if (data.containsKey('last_daily_count_audit_at')) {
      context.handle(
        _lastDailyCountAuditAtMeta,
        lastDailyCountAuditAt.isAcceptableOrUnknown(
          data['last_daily_count_audit_at']!,
          _lastDailyCountAuditAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {tableName};
  @override
  SyncCursor map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncCursor(
      tableName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}table_name'],
      )!,
      lastSyncSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_sync_seq'],
      )!,
      lastSyncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_synced_at'],
      ),
      lastDailyCountAuditAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_daily_count_audit_at'],
      ),
    );
  }

  @override
  $SyncCursorsTable createAlias(String alias) {
    return $SyncCursorsTable(attachedDatabase, alias);
  }
}

class SyncCursor extends DataClass implements Insertable<SyncCursor> {
  final String tableName;
  final int lastSyncSeq;
  final DateTime? lastSyncedAt;
  final DateTime? lastDailyCountAuditAt;
  const SyncCursor({
    required this.tableName,
    required this.lastSyncSeq,
    this.lastSyncedAt,
    this.lastDailyCountAuditAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['table_name'] = Variable<String>(tableName);
    map['last_sync_seq'] = Variable<int>(lastSyncSeq);
    if (!nullToAbsent || lastSyncedAt != null) {
      map['last_synced_at'] = Variable<DateTime>(lastSyncedAt);
    }
    if (!nullToAbsent || lastDailyCountAuditAt != null) {
      map['last_daily_count_audit_at'] = Variable<DateTime>(
        lastDailyCountAuditAt,
      );
    }
    return map;
  }

  SyncCursorsCompanion toCompanion(bool nullToAbsent) {
    return SyncCursorsCompanion(
      tableName: Value(tableName),
      lastSyncSeq: Value(lastSyncSeq),
      lastSyncedAt: lastSyncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastSyncedAt),
      lastDailyCountAuditAt: lastDailyCountAuditAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastDailyCountAuditAt),
    );
  }

  factory SyncCursor.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncCursor(
      tableName: serializer.fromJson<String>(json['tableName']),
      lastSyncSeq: serializer.fromJson<int>(json['lastSyncSeq']),
      lastSyncedAt: serializer.fromJson<DateTime?>(json['lastSyncedAt']),
      lastDailyCountAuditAt: serializer.fromJson<DateTime?>(
        json['lastDailyCountAuditAt'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'tableName': serializer.toJson<String>(tableName),
      'lastSyncSeq': serializer.toJson<int>(lastSyncSeq),
      'lastSyncedAt': serializer.toJson<DateTime?>(lastSyncedAt),
      'lastDailyCountAuditAt': serializer.toJson<DateTime?>(
        lastDailyCountAuditAt,
      ),
    };
  }

  SyncCursor copyWith({
    String? tableName,
    int? lastSyncSeq,
    Value<DateTime?> lastSyncedAt = const Value.absent(),
    Value<DateTime?> lastDailyCountAuditAt = const Value.absent(),
  }) => SyncCursor(
    tableName: tableName ?? this.tableName,
    lastSyncSeq: lastSyncSeq ?? this.lastSyncSeq,
    lastSyncedAt: lastSyncedAt.present ? lastSyncedAt.value : this.lastSyncedAt,
    lastDailyCountAuditAt: lastDailyCountAuditAt.present
        ? lastDailyCountAuditAt.value
        : this.lastDailyCountAuditAt,
  );
  SyncCursor copyWithCompanion(SyncCursorsCompanion data) {
    return SyncCursor(
      tableName: data.tableName.present ? data.tableName.value : this.tableName,
      lastSyncSeq: data.lastSyncSeq.present
          ? data.lastSyncSeq.value
          : this.lastSyncSeq,
      lastSyncedAt: data.lastSyncedAt.present
          ? data.lastSyncedAt.value
          : this.lastSyncedAt,
      lastDailyCountAuditAt: data.lastDailyCountAuditAt.present
          ? data.lastDailyCountAuditAt.value
          : this.lastDailyCountAuditAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncCursor(')
          ..write('tableName: $tableName, ')
          ..write('lastSyncSeq: $lastSyncSeq, ')
          ..write('lastSyncedAt: $lastSyncedAt, ')
          ..write('lastDailyCountAuditAt: $lastDailyCountAuditAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(tableName, lastSyncSeq, lastSyncedAt, lastDailyCountAuditAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncCursor &&
          other.tableName == this.tableName &&
          other.lastSyncSeq == this.lastSyncSeq &&
          other.lastSyncedAt == this.lastSyncedAt &&
          other.lastDailyCountAuditAt == this.lastDailyCountAuditAt);
}

class SyncCursorsCompanion extends UpdateCompanion<SyncCursor> {
  final Value<String> tableName;
  final Value<int> lastSyncSeq;
  final Value<DateTime?> lastSyncedAt;
  final Value<DateTime?> lastDailyCountAuditAt;
  final Value<int> rowid;
  const SyncCursorsCompanion({
    this.tableName = const Value.absent(),
    this.lastSyncSeq = const Value.absent(),
    this.lastSyncedAt = const Value.absent(),
    this.lastDailyCountAuditAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncCursorsCompanion.insert({
    required String tableName,
    this.lastSyncSeq = const Value.absent(),
    this.lastSyncedAt = const Value.absent(),
    this.lastDailyCountAuditAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : tableName = Value(tableName);
  static Insertable<SyncCursor> custom({
    Expression<String>? tableName,
    Expression<int>? lastSyncSeq,
    Expression<DateTime>? lastSyncedAt,
    Expression<DateTime>? lastDailyCountAuditAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (tableName != null) 'table_name': tableName,
      if (lastSyncSeq != null) 'last_sync_seq': lastSyncSeq,
      if (lastSyncedAt != null) 'last_synced_at': lastSyncedAt,
      if (lastDailyCountAuditAt != null)
        'last_daily_count_audit_at': lastDailyCountAuditAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncCursorsCompanion copyWith({
    Value<String>? tableName,
    Value<int>? lastSyncSeq,
    Value<DateTime?>? lastSyncedAt,
    Value<DateTime?>? lastDailyCountAuditAt,
    Value<int>? rowid,
  }) {
    return SyncCursorsCompanion(
      tableName: tableName ?? this.tableName,
      lastSyncSeq: lastSyncSeq ?? this.lastSyncSeq,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastDailyCountAuditAt:
          lastDailyCountAuditAt ?? this.lastDailyCountAuditAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (tableName.present) {
      map['table_name'] = Variable<String>(tableName.value);
    }
    if (lastSyncSeq.present) {
      map['last_sync_seq'] = Variable<int>(lastSyncSeq.value);
    }
    if (lastSyncedAt.present) {
      map['last_synced_at'] = Variable<DateTime>(lastSyncedAt.value);
    }
    if (lastDailyCountAuditAt.present) {
      map['last_daily_count_audit_at'] = Variable<DateTime>(
        lastDailyCountAuditAt.value,
      );
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncCursorsCompanion(')
          ..write('tableName: $tableName, ')
          ..write('lastSyncSeq: $lastSyncSeq, ')
          ..write('lastSyncedAt: $lastSyncedAt, ')
          ..write('lastDailyCountAuditAt: $lastDailyCountAuditAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalStockDeltasTable extends LocalStockDeltas
    with TableInfo<$LocalStockDeltasTable, LocalStockDelta> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalStockDeltasTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _txUuidMeta = const VerificationMeta('txUuid');
  @override
  late final GeneratedColumn<String> txUuid = GeneratedColumn<String>(
    'tx_uuid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _qtyDeltaThousandthsMeta =
      const VerificationMeta('qtyDeltaThousandths');
  @override
  late final GeneratedColumn<int> qtyDeltaThousandths = GeneratedColumn<int>(
    'qty_delta_thousandths',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _reservedDeltaThousandthsMeta =
      const VerificationMeta('reservedDeltaThousandths');
  @override
  late final GeneratedColumn<int> reservedDeltaThousandths =
      GeneratedColumn<int>(
        'reserved_delta_thousandths',
        aliasedName,
        false,
        type: DriftSqlType.int,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _confirmedMeta = const VerificationMeta(
    'confirmed',
  );
  @override
  late final GeneratedColumn<bool> confirmed = GeneratedColumn<bool>(
    'confirmed',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("confirmed" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    txUuid,
    branchId,
    productId,
    qtyDeltaThousandths,
    reservedDeltaThousandths,
    confirmed,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_stock_deltas';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalStockDelta> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('tx_uuid')) {
      context.handle(
        _txUuidMeta,
        txUuid.isAcceptableOrUnknown(data['tx_uuid']!, _txUuidMeta),
      );
    } else if (isInserting) {
      context.missing(_txUuidMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('qty_delta_thousandths')) {
      context.handle(
        _qtyDeltaThousandthsMeta,
        qtyDeltaThousandths.isAcceptableOrUnknown(
          data['qty_delta_thousandths']!,
          _qtyDeltaThousandthsMeta,
        ),
      );
    }
    if (data.containsKey('reserved_delta_thousandths')) {
      context.handle(
        _reservedDeltaThousandthsMeta,
        reservedDeltaThousandths.isAcceptableOrUnknown(
          data['reserved_delta_thousandths']!,
          _reservedDeltaThousandthsMeta,
        ),
      );
    }
    if (data.containsKey('confirmed')) {
      context.handle(
        _confirmedMeta,
        confirmed.isAcceptableOrUnknown(data['confirmed']!, _confirmedMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {txUuid, branchId, productId};
  @override
  LocalStockDelta map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalStockDelta(
      txUuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tx_uuid'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_id'],
      )!,
      qtyDeltaThousandths: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}qty_delta_thousandths'],
      )!,
      reservedDeltaThousandths: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reserved_delta_thousandths'],
      )!,
      confirmed: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}confirmed'],
      )!,
    );
  }

  @override
  $LocalStockDeltasTable createAlias(String alias) {
    return $LocalStockDeltasTable(attachedDatabase, alias);
  }
}

class LocalStockDelta extends DataClass implements Insertable<LocalStockDelta> {
  final String txUuid;
  final String branchId;
  final String productId;
  final int qtyDeltaThousandths;
  final int reservedDeltaThousandths;
  final bool confirmed;
  const LocalStockDelta({
    required this.txUuid,
    required this.branchId,
    required this.productId,
    required this.qtyDeltaThousandths,
    required this.reservedDeltaThousandths,
    required this.confirmed,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['tx_uuid'] = Variable<String>(txUuid);
    map['branch_id'] = Variable<String>(branchId);
    map['product_id'] = Variable<String>(productId);
    map['qty_delta_thousandths'] = Variable<int>(qtyDeltaThousandths);
    map['reserved_delta_thousandths'] = Variable<int>(reservedDeltaThousandths);
    map['confirmed'] = Variable<bool>(confirmed);
    return map;
  }

  LocalStockDeltasCompanion toCompanion(bool nullToAbsent) {
    return LocalStockDeltasCompanion(
      txUuid: Value(txUuid),
      branchId: Value(branchId),
      productId: Value(productId),
      qtyDeltaThousandths: Value(qtyDeltaThousandths),
      reservedDeltaThousandths: Value(reservedDeltaThousandths),
      confirmed: Value(confirmed),
    );
  }

  factory LocalStockDelta.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalStockDelta(
      txUuid: serializer.fromJson<String>(json['txUuid']),
      branchId: serializer.fromJson<String>(json['branchId']),
      productId: serializer.fromJson<String>(json['productId']),
      qtyDeltaThousandths: serializer.fromJson<int>(
        json['qtyDeltaThousandths'],
      ),
      reservedDeltaThousandths: serializer.fromJson<int>(
        json['reservedDeltaThousandths'],
      ),
      confirmed: serializer.fromJson<bool>(json['confirmed']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'txUuid': serializer.toJson<String>(txUuid),
      'branchId': serializer.toJson<String>(branchId),
      'productId': serializer.toJson<String>(productId),
      'qtyDeltaThousandths': serializer.toJson<int>(qtyDeltaThousandths),
      'reservedDeltaThousandths': serializer.toJson<int>(
        reservedDeltaThousandths,
      ),
      'confirmed': serializer.toJson<bool>(confirmed),
    };
  }

  LocalStockDelta copyWith({
    String? txUuid,
    String? branchId,
    String? productId,
    int? qtyDeltaThousandths,
    int? reservedDeltaThousandths,
    bool? confirmed,
  }) => LocalStockDelta(
    txUuid: txUuid ?? this.txUuid,
    branchId: branchId ?? this.branchId,
    productId: productId ?? this.productId,
    qtyDeltaThousandths: qtyDeltaThousandths ?? this.qtyDeltaThousandths,
    reservedDeltaThousandths:
        reservedDeltaThousandths ?? this.reservedDeltaThousandths,
    confirmed: confirmed ?? this.confirmed,
  );
  LocalStockDelta copyWithCompanion(LocalStockDeltasCompanion data) {
    return LocalStockDelta(
      txUuid: data.txUuid.present ? data.txUuid.value : this.txUuid,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      productId: data.productId.present ? data.productId.value : this.productId,
      qtyDeltaThousandths: data.qtyDeltaThousandths.present
          ? data.qtyDeltaThousandths.value
          : this.qtyDeltaThousandths,
      reservedDeltaThousandths: data.reservedDeltaThousandths.present
          ? data.reservedDeltaThousandths.value
          : this.reservedDeltaThousandths,
      confirmed: data.confirmed.present ? data.confirmed.value : this.confirmed,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalStockDelta(')
          ..write('txUuid: $txUuid, ')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('qtyDeltaThousandths: $qtyDeltaThousandths, ')
          ..write('reservedDeltaThousandths: $reservedDeltaThousandths, ')
          ..write('confirmed: $confirmed')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    txUuid,
    branchId,
    productId,
    qtyDeltaThousandths,
    reservedDeltaThousandths,
    confirmed,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalStockDelta &&
          other.txUuid == this.txUuid &&
          other.branchId == this.branchId &&
          other.productId == this.productId &&
          other.qtyDeltaThousandths == this.qtyDeltaThousandths &&
          other.reservedDeltaThousandths == this.reservedDeltaThousandths &&
          other.confirmed == this.confirmed);
}

class LocalStockDeltasCompanion extends UpdateCompanion<LocalStockDelta> {
  final Value<String> txUuid;
  final Value<String> branchId;
  final Value<String> productId;
  final Value<int> qtyDeltaThousandths;
  final Value<int> reservedDeltaThousandths;
  final Value<bool> confirmed;
  final Value<int> rowid;
  const LocalStockDeltasCompanion({
    this.txUuid = const Value.absent(),
    this.branchId = const Value.absent(),
    this.productId = const Value.absent(),
    this.qtyDeltaThousandths = const Value.absent(),
    this.reservedDeltaThousandths = const Value.absent(),
    this.confirmed = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalStockDeltasCompanion.insert({
    required String txUuid,
    required String branchId,
    required String productId,
    this.qtyDeltaThousandths = const Value.absent(),
    this.reservedDeltaThousandths = const Value.absent(),
    this.confirmed = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : txUuid = Value(txUuid),
       branchId = Value(branchId),
       productId = Value(productId);
  static Insertable<LocalStockDelta> custom({
    Expression<String>? txUuid,
    Expression<String>? branchId,
    Expression<String>? productId,
    Expression<int>? qtyDeltaThousandths,
    Expression<int>? reservedDeltaThousandths,
    Expression<bool>? confirmed,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (txUuid != null) 'tx_uuid': txUuid,
      if (branchId != null) 'branch_id': branchId,
      if (productId != null) 'product_id': productId,
      if (qtyDeltaThousandths != null)
        'qty_delta_thousandths': qtyDeltaThousandths,
      if (reservedDeltaThousandths != null)
        'reserved_delta_thousandths': reservedDeltaThousandths,
      if (confirmed != null) 'confirmed': confirmed,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalStockDeltasCompanion copyWith({
    Value<String>? txUuid,
    Value<String>? branchId,
    Value<String>? productId,
    Value<int>? qtyDeltaThousandths,
    Value<int>? reservedDeltaThousandths,
    Value<bool>? confirmed,
    Value<int>? rowid,
  }) {
    return LocalStockDeltasCompanion(
      txUuid: txUuid ?? this.txUuid,
      branchId: branchId ?? this.branchId,
      productId: productId ?? this.productId,
      qtyDeltaThousandths: qtyDeltaThousandths ?? this.qtyDeltaThousandths,
      reservedDeltaThousandths:
          reservedDeltaThousandths ?? this.reservedDeltaThousandths,
      confirmed: confirmed ?? this.confirmed,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (txUuid.present) {
      map['tx_uuid'] = Variable<String>(txUuid.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (qtyDeltaThousandths.present) {
      map['qty_delta_thousandths'] = Variable<int>(qtyDeltaThousandths.value);
    }
    if (reservedDeltaThousandths.present) {
      map['reserved_delta_thousandths'] = Variable<int>(
        reservedDeltaThousandths.value,
      );
    }
    if (confirmed.present) {
      map['confirmed'] = Variable<bool>(confirmed.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalStockDeltasCompanion(')
          ..write('txUuid: $txUuid, ')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('qtyDeltaThousandths: $qtyDeltaThousandths, ')
          ..write('reservedDeltaThousandths: $reservedDeltaThousandths, ')
          ..write('confirmed: $confirmed, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$Phase1Database extends GeneratedDatabase {
  _$Phase1Database(QueryExecutor e) : super(e);
  $Phase1DatabaseManager get managers => $Phase1DatabaseManager(this);
  late final $LocalProductsTable localProducts = $LocalProductsTable(this);
  late final $LocalSalesInvoicesTable localSalesInvoices =
      $LocalSalesInvoicesTable(this);
  late final $LocalSalesInvoiceItemsTable localSalesInvoiceItems =
      $LocalSalesInvoiceItemsTable(this);
  late final $LocalStockMovementsTable localStockMovements =
      $LocalStockMovementsTable(this);
  late final $SyncOutboxTable syncOutbox = $SyncOutboxTable(this);
  late final $LocalSecurityStatesTable localSecurityStates =
      $LocalSecurityStatesTable(this);
  late final $SyncCursorsTable syncCursors = $SyncCursorsTable(this);
  late final $LocalStockDeltasTable localStockDeltas = $LocalStockDeltasTable(
    this,
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    localProducts,
    localSalesInvoices,
    localSalesInvoiceItems,
    localStockMovements,
    syncOutbox,
    localSecurityStates,
    syncCursors,
    localStockDeltas,
  ];
}

typedef $$LocalProductsTableCreateCompanionBuilder =
    LocalProductsCompanion Function({
      required String id,
      required String code,
      required String name,
      Value<String> category,
      required int sellingPricePiasters,
      Value<int> stockQtyThousandths,
      Value<int> rowid,
    });
typedef $$LocalProductsTableUpdateCompanionBuilder =
    LocalProductsCompanion Function({
      Value<String> id,
      Value<String> code,
      Value<String> name,
      Value<String> category,
      Value<int> sellingPricePiasters,
      Value<int> stockQtyThousandths,
      Value<int> rowid,
    });

class $$LocalProductsTableFilterComposer
    extends Composer<_$Phase1Database, $LocalProductsTable> {
  $$LocalProductsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sellingPricePiasters => $composableBuilder(
    column: $table.sellingPricePiasters,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get stockQtyThousandths => $composableBuilder(
    column: $table.stockQtyThousandths,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalProductsTableOrderingComposer
    extends Composer<_$Phase1Database, $LocalProductsTable> {
  $$LocalProductsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sellingPricePiasters => $composableBuilder(
    column: $table.sellingPricePiasters,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get stockQtyThousandths => $composableBuilder(
    column: $table.stockQtyThousandths,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalProductsTableAnnotationComposer
    extends Composer<_$Phase1Database, $LocalProductsTable> {
  $$LocalProductsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumn<int> get sellingPricePiasters => $composableBuilder(
    column: $table.sellingPricePiasters,
    builder: (column) => column,
  );

  GeneratedColumn<int> get stockQtyThousandths => $composableBuilder(
    column: $table.stockQtyThousandths,
    builder: (column) => column,
  );
}

class $$LocalProductsTableTableManager
    extends
        RootTableManager<
          _$Phase1Database,
          $LocalProductsTable,
          LocalProduct,
          $$LocalProductsTableFilterComposer,
          $$LocalProductsTableOrderingComposer,
          $$LocalProductsTableAnnotationComposer,
          $$LocalProductsTableCreateCompanionBuilder,
          $$LocalProductsTableUpdateCompanionBuilder,
          (
            LocalProduct,
            BaseReferences<_$Phase1Database, $LocalProductsTable, LocalProduct>,
          ),
          LocalProduct,
          PrefetchHooks Function()
        > {
  $$LocalProductsTableTableManager(
    _$Phase1Database db,
    $LocalProductsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalProductsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalProductsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalProductsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> code = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> category = const Value.absent(),
                Value<int> sellingPricePiasters = const Value.absent(),
                Value<int> stockQtyThousandths = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalProductsCompanion(
                id: id,
                code: code,
                name: name,
                category: category,
                sellingPricePiasters: sellingPricePiasters,
                stockQtyThousandths: stockQtyThousandths,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String code,
                required String name,
                Value<String> category = const Value.absent(),
                required int sellingPricePiasters,
                Value<int> stockQtyThousandths = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalProductsCompanion.insert(
                id: id,
                code: code,
                name: name,
                category: category,
                sellingPricePiasters: sellingPricePiasters,
                stockQtyThousandths: stockQtyThousandths,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalProductsTable, LocalProduct>(table),
                  BaseReferences<
                    _$Phase1Database,
                    $LocalProductsTable,
                    LocalProduct
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalProductsTableProcessedTableManager =
    ProcessedTableManager<
      _$Phase1Database,
      $LocalProductsTable,
      LocalProduct,
      $$LocalProductsTableFilterComposer,
      $$LocalProductsTableOrderingComposer,
      $$LocalProductsTableAnnotationComposer,
      $$LocalProductsTableCreateCompanionBuilder,
      $$LocalProductsTableUpdateCompanionBuilder,
      (
        LocalProduct,
        BaseReferences<_$Phase1Database, $LocalProductsTable, LocalProduct>,
      ),
      LocalProduct,
      PrefetchHooks Function()
    >;
typedef $$LocalSalesInvoicesTableCreateCompanionBuilder =
    LocalSalesInvoicesCompanion Function({
      required String id,
      required String clientTxUuid,
      required String invoiceNumber,
      required String branchId,
      required int totalPiasters,
      required int paidPiasters,
      Value<String> syncStatus,
      required DateTime clientCreatedAt,
      Value<int> rowid,
    });
typedef $$LocalSalesInvoicesTableUpdateCompanionBuilder =
    LocalSalesInvoicesCompanion Function({
      Value<String> id,
      Value<String> clientTxUuid,
      Value<String> invoiceNumber,
      Value<String> branchId,
      Value<int> totalPiasters,
      Value<int> paidPiasters,
      Value<String> syncStatus,
      Value<DateTime> clientCreatedAt,
      Value<int> rowid,
    });

final class $$LocalSalesInvoicesTableReferences
    extends
        BaseReferences<
          _$Phase1Database,
          $LocalSalesInvoicesTable,
          LocalSalesInvoice
        > {
  $$LocalSalesInvoicesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static MultiTypedResultKey<
    $LocalSalesInvoiceItemsTable,
    List<LocalSalesInvoiceItem>
  >
  _localSalesInvoiceItemsRefsTable(_$Phase1Database db) =>
      MultiTypedResultKey.fromTable(
        db.localSalesInvoiceItems,
        aliasName:
            'local_sales_invoices__id__local_sales_invoice_items__invoice_id',
      );

  $$LocalSalesInvoiceItemsTableProcessedTableManager
  get localSalesInvoiceItemsRefs {
    final manager = $$LocalSalesInvoiceItemsTableTableManager(
      $_db,
      $_db.localSalesInvoiceItems,
    ).filter((f) => f.invoiceId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _localSalesInvoiceItemsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$LocalSalesInvoicesTableFilterComposer
    extends Composer<_$Phase1Database, $LocalSalesInvoicesTable> {
  $$LocalSalesInvoicesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientTxUuid => $composableBuilder(
    column: $table.clientTxUuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get invoiceNumber => $composableBuilder(
    column: $table.invoiceNumber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalPiasters => $composableBuilder(
    column: $table.totalPiasters,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get paidPiasters => $composableBuilder(
    column: $table.paidPiasters,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get clientCreatedAt => $composableBuilder(
    column: $table.clientCreatedAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> localSalesInvoiceItemsRefs(
    Expression<bool> Function($$LocalSalesInvoiceItemsTableFilterComposer f) f,
  ) {
    final $$LocalSalesInvoiceItemsTableFilterComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.localSalesInvoiceItems,
          getReferencedColumn: (t) => t.invoiceId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$LocalSalesInvoiceItemsTableFilterComposer(
                $db: $db,
                $table: $db.localSalesInvoiceItems,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$LocalSalesInvoicesTableOrderingComposer
    extends Composer<_$Phase1Database, $LocalSalesInvoicesTable> {
  $$LocalSalesInvoicesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientTxUuid => $composableBuilder(
    column: $table.clientTxUuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get invoiceNumber => $composableBuilder(
    column: $table.invoiceNumber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalPiasters => $composableBuilder(
    column: $table.totalPiasters,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get paidPiasters => $composableBuilder(
    column: $table.paidPiasters,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get clientCreatedAt => $composableBuilder(
    column: $table.clientCreatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalSalesInvoicesTableAnnotationComposer
    extends Composer<_$Phase1Database, $LocalSalesInvoicesTable> {
  $$LocalSalesInvoicesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get clientTxUuid => $composableBuilder(
    column: $table.clientTxUuid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get invoiceNumber => $composableBuilder(
    column: $table.invoiceNumber,
    builder: (column) => column,
  );

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<int> get totalPiasters => $composableBuilder(
    column: $table.totalPiasters,
    builder: (column) => column,
  );

  GeneratedColumn<int> get paidPiasters => $composableBuilder(
    column: $table.paidPiasters,
    builder: (column) => column,
  );

  GeneratedColumn<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get clientCreatedAt => $composableBuilder(
    column: $table.clientCreatedAt,
    builder: (column) => column,
  );

  Expression<T> localSalesInvoiceItemsRefs<T extends Object>(
    Expression<T> Function($$LocalSalesInvoiceItemsTableAnnotationComposer a) f,
  ) {
    final $$LocalSalesInvoiceItemsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.localSalesInvoiceItems,
          getReferencedColumn: (t) => t.invoiceId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$LocalSalesInvoiceItemsTableAnnotationComposer(
                $db: $db,
                $table: $db.localSalesInvoiceItems,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$LocalSalesInvoicesTableTableManager
    extends
        RootTableManager<
          _$Phase1Database,
          $LocalSalesInvoicesTable,
          LocalSalesInvoice,
          $$LocalSalesInvoicesTableFilterComposer,
          $$LocalSalesInvoicesTableOrderingComposer,
          $$LocalSalesInvoicesTableAnnotationComposer,
          $$LocalSalesInvoicesTableCreateCompanionBuilder,
          $$LocalSalesInvoicesTableUpdateCompanionBuilder,
          (LocalSalesInvoice, $$LocalSalesInvoicesTableReferences),
          LocalSalesInvoice,
          PrefetchHooks Function({bool localSalesInvoiceItemsRefs})
        > {
  $$LocalSalesInvoicesTableTableManager(
    _$Phase1Database db,
    $LocalSalesInvoicesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalSalesInvoicesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalSalesInvoicesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalSalesInvoicesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> clientTxUuid = const Value.absent(),
                Value<String> invoiceNumber = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<int> totalPiasters = const Value.absent(),
                Value<int> paidPiasters = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<DateTime> clientCreatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalSalesInvoicesCompanion(
                id: id,
                clientTxUuid: clientTxUuid,
                invoiceNumber: invoiceNumber,
                branchId: branchId,
                totalPiasters: totalPiasters,
                paidPiasters: paidPiasters,
                syncStatus: syncStatus,
                clientCreatedAt: clientCreatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String clientTxUuid,
                required String invoiceNumber,
                required String branchId,
                required int totalPiasters,
                required int paidPiasters,
                Value<String> syncStatus = const Value.absent(),
                required DateTime clientCreatedAt,
                Value<int> rowid = const Value.absent(),
              }) => LocalSalesInvoicesCompanion.insert(
                id: id,
                clientTxUuid: clientTxUuid,
                invoiceNumber: invoiceNumber,
                branchId: branchId,
                totalPiasters: totalPiasters,
                paidPiasters: paidPiasters,
                syncStatus: syncStatus,
                clientCreatedAt: clientCreatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalSalesInvoicesTable, LocalSalesInvoice>(
                    table,
                  ),
                  $$LocalSalesInvoicesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({localSalesInvoiceItemsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (localSalesInvoiceItemsRefs) db.localSalesInvoiceItems,
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (localSalesInvoiceItemsRefs)
                    await $_getPrefetchedDataByColumns<
                      LocalSalesInvoice,
                      $LocalSalesInvoicesTable,
                      LocalSalesInvoiceItem,
                      $LocalSalesInvoiceItemsTable
                    >(
                      currentTable: table,
                      referencedTable: $$LocalSalesInvoicesTableReferences
                          ._localSalesInvoiceItemsRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$LocalSalesInvoicesTableReferences(
                            db,
                            table,
                            p0,
                          ).localSalesInvoiceItemsRefs,
                      currentColumn: 'id',
                      referencedColumn: 'invoice_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$LocalSalesInvoicesTableProcessedTableManager =
    ProcessedTableManager<
      _$Phase1Database,
      $LocalSalesInvoicesTable,
      LocalSalesInvoice,
      $$LocalSalesInvoicesTableFilterComposer,
      $$LocalSalesInvoicesTableOrderingComposer,
      $$LocalSalesInvoicesTableAnnotationComposer,
      $$LocalSalesInvoicesTableCreateCompanionBuilder,
      $$LocalSalesInvoicesTableUpdateCompanionBuilder,
      (LocalSalesInvoice, $$LocalSalesInvoicesTableReferences),
      LocalSalesInvoice,
      PrefetchHooks Function({bool localSalesInvoiceItemsRefs})
    >;
typedef $$LocalSalesInvoiceItemsTableCreateCompanionBuilder =
    LocalSalesInvoiceItemsCompanion Function({
      required String id,
      required String invoiceId,
      required String productId,
      required int qtyThousandths,
      required int unitPricePiasters,
      required int lineTotalPiasters,
      Value<int> rowid,
    });
typedef $$LocalSalesInvoiceItemsTableUpdateCompanionBuilder =
    LocalSalesInvoiceItemsCompanion Function({
      Value<String> id,
      Value<String> invoiceId,
      Value<String> productId,
      Value<int> qtyThousandths,
      Value<int> unitPricePiasters,
      Value<int> lineTotalPiasters,
      Value<int> rowid,
    });

final class $$LocalSalesInvoiceItemsTableReferences
    extends
        BaseReferences<
          _$Phase1Database,
          $LocalSalesInvoiceItemsTable,
          LocalSalesInvoiceItem
        > {
  $$LocalSalesInvoiceItemsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $LocalSalesInvoicesTable _invoiceIdTable(_$Phase1Database db) =>
      db.localSalesInvoices.createAlias(
        'local_sales_invoice_items__invoice_id__local_sales_invoices__id',
      );

  $$LocalSalesInvoicesTableProcessedTableManager get invoiceId {
    final $_column = $_itemColumn<String>('invoice_id')!;

    final manager = $$LocalSalesInvoicesTableTableManager(
      $_db,
      $_db.localSalesInvoices,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_invoiceIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$LocalSalesInvoiceItemsTableFilterComposer
    extends Composer<_$Phase1Database, $LocalSalesInvoiceItemsTable> {
  $$LocalSalesInvoiceItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get qtyThousandths => $composableBuilder(
    column: $table.qtyThousandths,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unitPricePiasters => $composableBuilder(
    column: $table.unitPricePiasters,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lineTotalPiasters => $composableBuilder(
    column: $table.lineTotalPiasters,
    builder: (column) => ColumnFilters(column),
  );

  $$LocalSalesInvoicesTableFilterComposer get invoiceId {
    final $$LocalSalesInvoicesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.invoiceId,
      referencedTable: $db.localSalesInvoices,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LocalSalesInvoicesTableFilterComposer(
            $db: $db,
            $table: $db.localSalesInvoices,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$LocalSalesInvoiceItemsTableOrderingComposer
    extends Composer<_$Phase1Database, $LocalSalesInvoiceItemsTable> {
  $$LocalSalesInvoiceItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get qtyThousandths => $composableBuilder(
    column: $table.qtyThousandths,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unitPricePiasters => $composableBuilder(
    column: $table.unitPricePiasters,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lineTotalPiasters => $composableBuilder(
    column: $table.lineTotalPiasters,
    builder: (column) => ColumnOrderings(column),
  );

  $$LocalSalesInvoicesTableOrderingComposer get invoiceId {
    final $$LocalSalesInvoicesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.invoiceId,
      referencedTable: $db.localSalesInvoices,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LocalSalesInvoicesTableOrderingComposer(
            $db: $db,
            $table: $db.localSalesInvoices,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$LocalSalesInvoiceItemsTableAnnotationComposer
    extends Composer<_$Phase1Database, $LocalSalesInvoiceItemsTable> {
  $$LocalSalesInvoiceItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<int> get qtyThousandths => $composableBuilder(
    column: $table.qtyThousandths,
    builder: (column) => column,
  );

  GeneratedColumn<int> get unitPricePiasters => $composableBuilder(
    column: $table.unitPricePiasters,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lineTotalPiasters => $composableBuilder(
    column: $table.lineTotalPiasters,
    builder: (column) => column,
  );

  $$LocalSalesInvoicesTableAnnotationComposer get invoiceId {
    final $$LocalSalesInvoicesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.invoiceId,
          referencedTable: $db.localSalesInvoices,
          getReferencedColumn: (t) => t.id,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$LocalSalesInvoicesTableAnnotationComposer(
                $db: $db,
                $table: $db.localSalesInvoices,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return composer;
  }
}

class $$LocalSalesInvoiceItemsTableTableManager
    extends
        RootTableManager<
          _$Phase1Database,
          $LocalSalesInvoiceItemsTable,
          LocalSalesInvoiceItem,
          $$LocalSalesInvoiceItemsTableFilterComposer,
          $$LocalSalesInvoiceItemsTableOrderingComposer,
          $$LocalSalesInvoiceItemsTableAnnotationComposer,
          $$LocalSalesInvoiceItemsTableCreateCompanionBuilder,
          $$LocalSalesInvoiceItemsTableUpdateCompanionBuilder,
          (LocalSalesInvoiceItem, $$LocalSalesInvoiceItemsTableReferences),
          LocalSalesInvoiceItem,
          PrefetchHooks Function({bool invoiceId})
        > {
  $$LocalSalesInvoiceItemsTableTableManager(
    _$Phase1Database db,
    $LocalSalesInvoiceItemsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalSalesInvoiceItemsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$LocalSalesInvoiceItemsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$LocalSalesInvoiceItemsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> invoiceId = const Value.absent(),
                Value<String> productId = const Value.absent(),
                Value<int> qtyThousandths = const Value.absent(),
                Value<int> unitPricePiasters = const Value.absent(),
                Value<int> lineTotalPiasters = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalSalesInvoiceItemsCompanion(
                id: id,
                invoiceId: invoiceId,
                productId: productId,
                qtyThousandths: qtyThousandths,
                unitPricePiasters: unitPricePiasters,
                lineTotalPiasters: lineTotalPiasters,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String invoiceId,
                required String productId,
                required int qtyThousandths,
                required int unitPricePiasters,
                required int lineTotalPiasters,
                Value<int> rowid = const Value.absent(),
              }) => LocalSalesInvoiceItemsCompanion.insert(
                id: id,
                invoiceId: invoiceId,
                productId: productId,
                qtyThousandths: qtyThousandths,
                unitPricePiasters: unitPricePiasters,
                lineTotalPiasters: lineTotalPiasters,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $LocalSalesInvoiceItemsTable,
                    LocalSalesInvoiceItem
                  >(table),
                  $$LocalSalesInvoiceItemsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({invoiceId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (invoiceId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.invoiceId,
                        referencedTable: $$LocalSalesInvoiceItemsTableReferences
                            ._invoiceIdTable(db),
                        referencedColumn:
                            $$LocalSalesInvoiceItemsTableReferences
                                ._invoiceIdTable(db)
                                .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$LocalSalesInvoiceItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$Phase1Database,
      $LocalSalesInvoiceItemsTable,
      LocalSalesInvoiceItem,
      $$LocalSalesInvoiceItemsTableFilterComposer,
      $$LocalSalesInvoiceItemsTableOrderingComposer,
      $$LocalSalesInvoiceItemsTableAnnotationComposer,
      $$LocalSalesInvoiceItemsTableCreateCompanionBuilder,
      $$LocalSalesInvoiceItemsTableUpdateCompanionBuilder,
      (LocalSalesInvoiceItem, $$LocalSalesInvoiceItemsTableReferences),
      LocalSalesInvoiceItem,
      PrefetchHooks Function({bool invoiceId})
    >;
typedef $$LocalStockMovementsTableCreateCompanionBuilder =
    LocalStockMovementsCompanion Function({
      required String id,
      required String clientTxUuid,
      required String branchId,
      required String productId,
      required int deltaQtyThousandths,
      required String referenceId,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$LocalStockMovementsTableUpdateCompanionBuilder =
    LocalStockMovementsCompanion Function({
      Value<String> id,
      Value<String> clientTxUuid,
      Value<String> branchId,
      Value<String> productId,
      Value<int> deltaQtyThousandths,
      Value<String> referenceId,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$LocalStockMovementsTableFilterComposer
    extends Composer<_$Phase1Database, $LocalStockMovementsTable> {
  $$LocalStockMovementsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientTxUuid => $composableBuilder(
    column: $table.clientTxUuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deltaQtyThousandths => $composableBuilder(
    column: $table.deltaQtyThousandths,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get referenceId => $composableBuilder(
    column: $table.referenceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalStockMovementsTableOrderingComposer
    extends Composer<_$Phase1Database, $LocalStockMovementsTable> {
  $$LocalStockMovementsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientTxUuid => $composableBuilder(
    column: $table.clientTxUuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deltaQtyThousandths => $composableBuilder(
    column: $table.deltaQtyThousandths,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get referenceId => $composableBuilder(
    column: $table.referenceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalStockMovementsTableAnnotationComposer
    extends Composer<_$Phase1Database, $LocalStockMovementsTable> {
  $$LocalStockMovementsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get clientTxUuid => $composableBuilder(
    column: $table.clientTxUuid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<int> get deltaQtyThousandths => $composableBuilder(
    column: $table.deltaQtyThousandths,
    builder: (column) => column,
  );

  GeneratedColumn<String> get referenceId => $composableBuilder(
    column: $table.referenceId,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$LocalStockMovementsTableTableManager
    extends
        RootTableManager<
          _$Phase1Database,
          $LocalStockMovementsTable,
          LocalStockMovement,
          $$LocalStockMovementsTableFilterComposer,
          $$LocalStockMovementsTableOrderingComposer,
          $$LocalStockMovementsTableAnnotationComposer,
          $$LocalStockMovementsTableCreateCompanionBuilder,
          $$LocalStockMovementsTableUpdateCompanionBuilder,
          (
            LocalStockMovement,
            BaseReferences<
              _$Phase1Database,
              $LocalStockMovementsTable,
              LocalStockMovement
            >,
          ),
          LocalStockMovement,
          PrefetchHooks Function()
        > {
  $$LocalStockMovementsTableTableManager(
    _$Phase1Database db,
    $LocalStockMovementsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalStockMovementsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalStockMovementsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$LocalStockMovementsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> clientTxUuid = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> productId = const Value.absent(),
                Value<int> deltaQtyThousandths = const Value.absent(),
                Value<String> referenceId = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalStockMovementsCompanion(
                id: id,
                clientTxUuid: clientTxUuid,
                branchId: branchId,
                productId: productId,
                deltaQtyThousandths: deltaQtyThousandths,
                referenceId: referenceId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String clientTxUuid,
                required String branchId,
                required String productId,
                required int deltaQtyThousandths,
                required String referenceId,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => LocalStockMovementsCompanion.insert(
                id: id,
                clientTxUuid: clientTxUuid,
                branchId: branchId,
                productId: productId,
                deltaQtyThousandths: deltaQtyThousandths,
                referenceId: referenceId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalStockMovementsTable, LocalStockMovement>(
                    table,
                  ),
                  BaseReferences<
                    _$Phase1Database,
                    $LocalStockMovementsTable,
                    LocalStockMovement
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalStockMovementsTableProcessedTableManager =
    ProcessedTableManager<
      _$Phase1Database,
      $LocalStockMovementsTable,
      LocalStockMovement,
      $$LocalStockMovementsTableFilterComposer,
      $$LocalStockMovementsTableOrderingComposer,
      $$LocalStockMovementsTableAnnotationComposer,
      $$LocalStockMovementsTableCreateCompanionBuilder,
      $$LocalStockMovementsTableUpdateCompanionBuilder,
      (
        LocalStockMovement,
        BaseReferences<
          _$Phase1Database,
          $LocalStockMovementsTable,
          LocalStockMovement
        >,
      ),
      LocalStockMovement,
      PrefetchHooks Function()
    >;
typedef $$SyncOutboxTableCreateCompanionBuilder = SyncOutboxCompanion Function({
  required String id,
  required String clientTxUuid,
  Value<String?> dependsOnTxUuid,
  required String eventType,
  required String payloadJson,
  Value<String> status,
  Value<int?> committedServerSyncSeq,
  Value<bool> syncedAppliedInPull,
  Value<bool> goodsPhysicallyMoved,
  Value<int> retryCount,
  Value<String?> lastError,
  required DateTime createdAt,
  Value<int> rowid,
});
typedef $$SyncOutboxTableUpdateCompanionBuilder = SyncOutboxCompanion Function({
  Value<String> id,
  Value<String> clientTxUuid,
  Value<String?> dependsOnTxUuid,
  Value<String> eventType,
  Value<String> payloadJson,
  Value<String> status,
  Value<int?> committedServerSyncSeq,
  Value<bool> syncedAppliedInPull,
  Value<bool> goodsPhysicallyMoved,
  Value<int> retryCount,
  Value<String?> lastError,
  Value<DateTime> createdAt,
  Value<int> rowid,
});

class $$SyncOutboxTableFilterComposer
    extends Composer<_$Phase1Database, $SyncOutboxTable> {
  $$SyncOutboxTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientTxUuid => $composableBuilder(
    column: $table.clientTxUuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dependsOnTxUuid => $composableBuilder(
    column: $table.dependsOnTxUuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get eventType => $composableBuilder(
    column: $table.eventType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get committedServerSyncSeq => $composableBuilder(
    column: $table.committedServerSyncSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get syncedAppliedInPull => $composableBuilder(
    column: $table.syncedAppliedInPull,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get goodsPhysicallyMoved => $composableBuilder(
    column: $table.goodsPhysicallyMoved,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncOutboxTableOrderingComposer
    extends Composer<_$Phase1Database, $SyncOutboxTable> {
  $$SyncOutboxTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientTxUuid => $composableBuilder(
    column: $table.clientTxUuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dependsOnTxUuid => $composableBuilder(
    column: $table.dependsOnTxUuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get eventType => $composableBuilder(
    column: $table.eventType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get committedServerSyncSeq => $composableBuilder(
    column: $table.committedServerSyncSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get syncedAppliedInPull => $composableBuilder(
    column: $table.syncedAppliedInPull,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get goodsPhysicallyMoved => $composableBuilder(
    column: $table.goodsPhysicallyMoved,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncOutboxTableAnnotationComposer
    extends Composer<_$Phase1Database, $SyncOutboxTable> {
  $$SyncOutboxTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get clientTxUuid => $composableBuilder(
    column: $table.clientTxUuid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get dependsOnTxUuid => $composableBuilder(
    column: $table.dependsOnTxUuid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get eventType =>
      $composableBuilder(column: $table.eventType, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get committedServerSyncSeq => $composableBuilder(
    column: $table.committedServerSyncSeq,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get syncedAppliedInPull => $composableBuilder(
    column: $table.syncedAppliedInPull,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get goodsPhysicallyMoved => $composableBuilder(
    column: $table.goodsPhysicallyMoved,
    builder: (column) => column,
  );

  GeneratedColumn<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$SyncOutboxTableTableManager
    extends
        RootTableManager<
          _$Phase1Database,
          $SyncOutboxTable,
          SyncOutboxData,
          $$SyncOutboxTableFilterComposer,
          $$SyncOutboxTableOrderingComposer,
          $$SyncOutboxTableAnnotationComposer,
          $$SyncOutboxTableCreateCompanionBuilder,
          $$SyncOutboxTableUpdateCompanionBuilder,
          (
            SyncOutboxData,
            BaseReferences<_$Phase1Database, $SyncOutboxTable, SyncOutboxData>,
          ),
          SyncOutboxData,
          PrefetchHooks Function()
        > {
  $$SyncOutboxTableTableManager(_$Phase1Database db, $SyncOutboxTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncOutboxTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncOutboxTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncOutboxTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> clientTxUuid = const Value.absent(),
                Value<String?> dependsOnTxUuid = const Value.absent(),
                Value<String> eventType = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int?> committedServerSyncSeq = const Value.absent(),
                Value<bool> syncedAppliedInPull = const Value.absent(),
                Value<bool> goodsPhysicallyMoved = const Value.absent(),
                Value<int> retryCount = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncOutboxCompanion(
                id: id,
                clientTxUuid: clientTxUuid,
                dependsOnTxUuid: dependsOnTxUuid,
                eventType: eventType,
                payloadJson: payloadJson,
                status: status,
                committedServerSyncSeq: committedServerSyncSeq,
                syncedAppliedInPull: syncedAppliedInPull,
                goodsPhysicallyMoved: goodsPhysicallyMoved,
                retryCount: retryCount,
                lastError: lastError,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String clientTxUuid,
                Value<String?> dependsOnTxUuid = const Value.absent(),
                required String eventType,
                required String payloadJson,
                Value<String> status = const Value.absent(),
                Value<int?> committedServerSyncSeq = const Value.absent(),
                Value<bool> syncedAppliedInPull = const Value.absent(),
                Value<bool> goodsPhysicallyMoved = const Value.absent(),
                Value<int> retryCount = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => SyncOutboxCompanion.insert(
                id: id,
                clientTxUuid: clientTxUuid,
                dependsOnTxUuid: dependsOnTxUuid,
                eventType: eventType,
                payloadJson: payloadJson,
                status: status,
                committedServerSyncSeq: committedServerSyncSeq,
                syncedAppliedInPull: syncedAppliedInPull,
                goodsPhysicallyMoved: goodsPhysicallyMoved,
                retryCount: retryCount,
                lastError: lastError,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncOutboxTable, SyncOutboxData>(table),
                  BaseReferences<
                    _$Phase1Database,
                    $SyncOutboxTable,
                    SyncOutboxData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncOutboxTableProcessedTableManager =
    ProcessedTableManager<
      _$Phase1Database,
      $SyncOutboxTable,
      SyncOutboxData,
      $$SyncOutboxTableFilterComposer,
      $$SyncOutboxTableOrderingComposer,
      $$SyncOutboxTableAnnotationComposer,
      $$SyncOutboxTableCreateCompanionBuilder,
      $$SyncOutboxTableUpdateCompanionBuilder,
      (
        SyncOutboxData,
        BaseReferences<_$Phase1Database, $SyncOutboxTable, SyncOutboxData>,
      ),
      SyncOutboxData,
      PrefetchHooks Function()
    >;
typedef $$LocalSecurityStatesTableCreateCompanionBuilder =
    LocalSecurityStatesCompanion Function({
      Value<String> id,
      Value<DateTime?> lastKnownUtcAt,
      Value<DateTime?> monotonicCheckpointUtcAt,
      Value<bool> isTimeUnverifiedMode,
      Value<int> unverifiedAppUsageMs,
      Value<DateTime?> lastOnlineVerifiedAt,
      Value<String?> workstationCode,
      Value<int> localSchemaVersion,
      Value<DateTime?> lastBackupAt,
      Value<int> rowid,
    });
typedef $$LocalSecurityStatesTableUpdateCompanionBuilder =
    LocalSecurityStatesCompanion Function({
      Value<String> id,
      Value<DateTime?> lastKnownUtcAt,
      Value<DateTime?> monotonicCheckpointUtcAt,
      Value<bool> isTimeUnverifiedMode,
      Value<int> unverifiedAppUsageMs,
      Value<DateTime?> lastOnlineVerifiedAt,
      Value<String?> workstationCode,
      Value<int> localSchemaVersion,
      Value<DateTime?> lastBackupAt,
      Value<int> rowid,
    });

class $$LocalSecurityStatesTableFilterComposer
    extends Composer<_$Phase1Database, $LocalSecurityStatesTable> {
  $$LocalSecurityStatesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastKnownUtcAt => $composableBuilder(
    column: $table.lastKnownUtcAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get monotonicCheckpointUtcAt => $composableBuilder(
    column: $table.monotonicCheckpointUtcAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isTimeUnverifiedMode => $composableBuilder(
    column: $table.isTimeUnverifiedMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unverifiedAppUsageMs => $composableBuilder(
    column: $table.unverifiedAppUsageMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastOnlineVerifiedAt => $composableBuilder(
    column: $table.lastOnlineVerifiedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get workstationCode => $composableBuilder(
    column: $table.workstationCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get localSchemaVersion => $composableBuilder(
    column: $table.localSchemaVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastBackupAt => $composableBuilder(
    column: $table.lastBackupAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalSecurityStatesTableOrderingComposer
    extends Composer<_$Phase1Database, $LocalSecurityStatesTable> {
  $$LocalSecurityStatesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastKnownUtcAt => $composableBuilder(
    column: $table.lastKnownUtcAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get monotonicCheckpointUtcAt => $composableBuilder(
    column: $table.monotonicCheckpointUtcAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isTimeUnverifiedMode => $composableBuilder(
    column: $table.isTimeUnverifiedMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unverifiedAppUsageMs => $composableBuilder(
    column: $table.unverifiedAppUsageMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastOnlineVerifiedAt => $composableBuilder(
    column: $table.lastOnlineVerifiedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get workstationCode => $composableBuilder(
    column: $table.workstationCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get localSchemaVersion => $composableBuilder(
    column: $table.localSchemaVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastBackupAt => $composableBuilder(
    column: $table.lastBackupAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalSecurityStatesTableAnnotationComposer
    extends Composer<_$Phase1Database, $LocalSecurityStatesTable> {
  $$LocalSecurityStatesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<DateTime> get lastKnownUtcAt => $composableBuilder(
    column: $table.lastKnownUtcAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get monotonicCheckpointUtcAt => $composableBuilder(
    column: $table.monotonicCheckpointUtcAt,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isTimeUnverifiedMode => $composableBuilder(
    column: $table.isTimeUnverifiedMode,
    builder: (column) => column,
  );

  GeneratedColumn<int> get unverifiedAppUsageMs => $composableBuilder(
    column: $table.unverifiedAppUsageMs,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastOnlineVerifiedAt => $composableBuilder(
    column: $table.lastOnlineVerifiedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get workstationCode => $composableBuilder(
    column: $table.workstationCode,
    builder: (column) => column,
  );

  GeneratedColumn<int> get localSchemaVersion => $composableBuilder(
    column: $table.localSchemaVersion,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastBackupAt => $composableBuilder(
    column: $table.lastBackupAt,
    builder: (column) => column,
  );
}

class $$LocalSecurityStatesTableTableManager
    extends
        RootTableManager<
          _$Phase1Database,
          $LocalSecurityStatesTable,
          LocalSecurityState,
          $$LocalSecurityStatesTableFilterComposer,
          $$LocalSecurityStatesTableOrderingComposer,
          $$LocalSecurityStatesTableAnnotationComposer,
          $$LocalSecurityStatesTableCreateCompanionBuilder,
          $$LocalSecurityStatesTableUpdateCompanionBuilder,
          (
            LocalSecurityState,
            BaseReferences<
              _$Phase1Database,
              $LocalSecurityStatesTable,
              LocalSecurityState
            >,
          ),
          LocalSecurityState,
          PrefetchHooks Function()
        > {
  $$LocalSecurityStatesTableTableManager(
    _$Phase1Database db,
    $LocalSecurityStatesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalSecurityStatesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalSecurityStatesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$LocalSecurityStatesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<DateTime?> lastKnownUtcAt = const Value.absent(),
                Value<DateTime?> monotonicCheckpointUtcAt =
                    const Value.absent(),
                Value<bool> isTimeUnverifiedMode = const Value.absent(),
                Value<int> unverifiedAppUsageMs = const Value.absent(),
                Value<DateTime?> lastOnlineVerifiedAt = const Value.absent(),
                Value<String?> workstationCode = const Value.absent(),
                Value<int> localSchemaVersion = const Value.absent(),
                Value<DateTime?> lastBackupAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalSecurityStatesCompanion(
                id: id,
                lastKnownUtcAt: lastKnownUtcAt,
                monotonicCheckpointUtcAt: monotonicCheckpointUtcAt,
                isTimeUnverifiedMode: isTimeUnverifiedMode,
                unverifiedAppUsageMs: unverifiedAppUsageMs,
                lastOnlineVerifiedAt: lastOnlineVerifiedAt,
                workstationCode: workstationCode,
                localSchemaVersion: localSchemaVersion,
                lastBackupAt: lastBackupAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<DateTime?> lastKnownUtcAt = const Value.absent(),
                Value<DateTime?> monotonicCheckpointUtcAt =
                    const Value.absent(),
                Value<bool> isTimeUnverifiedMode = const Value.absent(),
                Value<int> unverifiedAppUsageMs = const Value.absent(),
                Value<DateTime?> lastOnlineVerifiedAt = const Value.absent(),
                Value<String?> workstationCode = const Value.absent(),
                Value<int> localSchemaVersion = const Value.absent(),
                Value<DateTime?> lastBackupAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalSecurityStatesCompanion.insert(
                id: id,
                lastKnownUtcAt: lastKnownUtcAt,
                monotonicCheckpointUtcAt: monotonicCheckpointUtcAt,
                isTimeUnverifiedMode: isTimeUnverifiedMode,
                unverifiedAppUsageMs: unverifiedAppUsageMs,
                lastOnlineVerifiedAt: lastOnlineVerifiedAt,
                workstationCode: workstationCode,
                localSchemaVersion: localSchemaVersion,
                lastBackupAt: lastBackupAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalSecurityStatesTable, LocalSecurityState>(
                    table,
                  ),
                  BaseReferences<
                    _$Phase1Database,
                    $LocalSecurityStatesTable,
                    LocalSecurityState
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalSecurityStatesTableProcessedTableManager =
    ProcessedTableManager<
      _$Phase1Database,
      $LocalSecurityStatesTable,
      LocalSecurityState,
      $$LocalSecurityStatesTableFilterComposer,
      $$LocalSecurityStatesTableOrderingComposer,
      $$LocalSecurityStatesTableAnnotationComposer,
      $$LocalSecurityStatesTableCreateCompanionBuilder,
      $$LocalSecurityStatesTableUpdateCompanionBuilder,
      (
        LocalSecurityState,
        BaseReferences<
          _$Phase1Database,
          $LocalSecurityStatesTable,
          LocalSecurityState
        >,
      ),
      LocalSecurityState,
      PrefetchHooks Function()
    >;
typedef $$SyncCursorsTableCreateCompanionBuilder =
    SyncCursorsCompanion Function({
      required String tableName,
      Value<int> lastSyncSeq,
      Value<DateTime?> lastSyncedAt,
      Value<DateTime?> lastDailyCountAuditAt,
      Value<int> rowid,
    });
typedef $$SyncCursorsTableUpdateCompanionBuilder =
    SyncCursorsCompanion Function({
      Value<String> tableName,
      Value<int> lastSyncSeq,
      Value<DateTime?> lastSyncedAt,
      Value<DateTime?> lastDailyCountAuditAt,
      Value<int> rowid,
    });

class $$SyncCursorsTableFilterComposer
    extends Composer<_$Phase1Database, $SyncCursorsTable> {
  $$SyncCursorsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get tableName => $composableBuilder(
    column: $table.tableName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastSyncSeq => $composableBuilder(
    column: $table.lastSyncSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastDailyCountAuditAt => $composableBuilder(
    column: $table.lastDailyCountAuditAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncCursorsTableOrderingComposer
    extends Composer<_$Phase1Database, $SyncCursorsTable> {
  $$SyncCursorsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get tableName => $composableBuilder(
    column: $table.tableName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastSyncSeq => $composableBuilder(
    column: $table.lastSyncSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastDailyCountAuditAt => $composableBuilder(
    column: $table.lastDailyCountAuditAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncCursorsTableAnnotationComposer
    extends Composer<_$Phase1Database, $SyncCursorsTable> {
  $$SyncCursorsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get tableName =>
      $composableBuilder(column: $table.tableName, builder: (column) => column);

  GeneratedColumn<int> get lastSyncSeq => $composableBuilder(
    column: $table.lastSyncSeq,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastDailyCountAuditAt => $composableBuilder(
    column: $table.lastDailyCountAuditAt,
    builder: (column) => column,
  );
}

class $$SyncCursorsTableTableManager
    extends
        RootTableManager<
          _$Phase1Database,
          $SyncCursorsTable,
          SyncCursor,
          $$SyncCursorsTableFilterComposer,
          $$SyncCursorsTableOrderingComposer,
          $$SyncCursorsTableAnnotationComposer,
          $$SyncCursorsTableCreateCompanionBuilder,
          $$SyncCursorsTableUpdateCompanionBuilder,
          (
            SyncCursor,
            BaseReferences<_$Phase1Database, $SyncCursorsTable, SyncCursor>,
          ),
          SyncCursor,
          PrefetchHooks Function()
        > {
  $$SyncCursorsTableTableManager(_$Phase1Database db, $SyncCursorsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncCursorsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncCursorsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncCursorsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> tableName = const Value.absent(),
                Value<int> lastSyncSeq = const Value.absent(),
                Value<DateTime?> lastSyncedAt = const Value.absent(),
                Value<DateTime?> lastDailyCountAuditAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncCursorsCompanion(
                tableName: tableName,
                lastSyncSeq: lastSyncSeq,
                lastSyncedAt: lastSyncedAt,
                lastDailyCountAuditAt: lastDailyCountAuditAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String tableName,
                Value<int> lastSyncSeq = const Value.absent(),
                Value<DateTime?> lastSyncedAt = const Value.absent(),
                Value<DateTime?> lastDailyCountAuditAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncCursorsCompanion.insert(
                tableName: tableName,
                lastSyncSeq: lastSyncSeq,
                lastSyncedAt: lastSyncedAt,
                lastDailyCountAuditAt: lastDailyCountAuditAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncCursorsTable, SyncCursor>(table),
                  BaseReferences<
                    _$Phase1Database,
                    $SyncCursorsTable,
                    SyncCursor
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncCursorsTableProcessedTableManager =
    ProcessedTableManager<
      _$Phase1Database,
      $SyncCursorsTable,
      SyncCursor,
      $$SyncCursorsTableFilterComposer,
      $$SyncCursorsTableOrderingComposer,
      $$SyncCursorsTableAnnotationComposer,
      $$SyncCursorsTableCreateCompanionBuilder,
      $$SyncCursorsTableUpdateCompanionBuilder,
      (
        SyncCursor,
        BaseReferences<_$Phase1Database, $SyncCursorsTable, SyncCursor>,
      ),
      SyncCursor,
      PrefetchHooks Function()
    >;
typedef $$LocalStockDeltasTableCreateCompanionBuilder =
    LocalStockDeltasCompanion Function({
      required String txUuid,
      required String branchId,
      required String productId,
      Value<int> qtyDeltaThousandths,
      Value<int> reservedDeltaThousandths,
      Value<bool> confirmed,
      Value<int> rowid,
    });
typedef $$LocalStockDeltasTableUpdateCompanionBuilder =
    LocalStockDeltasCompanion Function({
      Value<String> txUuid,
      Value<String> branchId,
      Value<String> productId,
      Value<int> qtyDeltaThousandths,
      Value<int> reservedDeltaThousandths,
      Value<bool> confirmed,
      Value<int> rowid,
    });

class $$LocalStockDeltasTableFilterComposer
    extends Composer<_$Phase1Database, $LocalStockDeltasTable> {
  $$LocalStockDeltasTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get txUuid => $composableBuilder(
    column: $table.txUuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get qtyDeltaThousandths => $composableBuilder(
    column: $table.qtyDeltaThousandths,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get reservedDeltaThousandths => $composableBuilder(
    column: $table.reservedDeltaThousandths,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get confirmed => $composableBuilder(
    column: $table.confirmed,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalStockDeltasTableOrderingComposer
    extends Composer<_$Phase1Database, $LocalStockDeltasTable> {
  $$LocalStockDeltasTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get txUuid => $composableBuilder(
    column: $table.txUuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get qtyDeltaThousandths => $composableBuilder(
    column: $table.qtyDeltaThousandths,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get reservedDeltaThousandths => $composableBuilder(
    column: $table.reservedDeltaThousandths,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get confirmed => $composableBuilder(
    column: $table.confirmed,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalStockDeltasTableAnnotationComposer
    extends Composer<_$Phase1Database, $LocalStockDeltasTable> {
  $$LocalStockDeltasTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get txUuid =>
      $composableBuilder(column: $table.txUuid, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<int> get qtyDeltaThousandths => $composableBuilder(
    column: $table.qtyDeltaThousandths,
    builder: (column) => column,
  );

  GeneratedColumn<int> get reservedDeltaThousandths => $composableBuilder(
    column: $table.reservedDeltaThousandths,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get confirmed =>
      $composableBuilder(column: $table.confirmed, builder: (column) => column);
}

class $$LocalStockDeltasTableTableManager
    extends
        RootTableManager<
          _$Phase1Database,
          $LocalStockDeltasTable,
          LocalStockDelta,
          $$LocalStockDeltasTableFilterComposer,
          $$LocalStockDeltasTableOrderingComposer,
          $$LocalStockDeltasTableAnnotationComposer,
          $$LocalStockDeltasTableCreateCompanionBuilder,
          $$LocalStockDeltasTableUpdateCompanionBuilder,
          (
            LocalStockDelta,
            BaseReferences<
              _$Phase1Database,
              $LocalStockDeltasTable,
              LocalStockDelta
            >,
          ),
          LocalStockDelta,
          PrefetchHooks Function()
        > {
  $$LocalStockDeltasTableTableManager(
    _$Phase1Database db,
    $LocalStockDeltasTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalStockDeltasTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalStockDeltasTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalStockDeltasTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> txUuid = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> productId = const Value.absent(),
                Value<int> qtyDeltaThousandths = const Value.absent(),
                Value<int> reservedDeltaThousandths = const Value.absent(),
                Value<bool> confirmed = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalStockDeltasCompanion(
                txUuid: txUuid,
                branchId: branchId,
                productId: productId,
                qtyDeltaThousandths: qtyDeltaThousandths,
                reservedDeltaThousandths: reservedDeltaThousandths,
                confirmed: confirmed,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String txUuid,
                required String branchId,
                required String productId,
                Value<int> qtyDeltaThousandths = const Value.absent(),
                Value<int> reservedDeltaThousandths = const Value.absent(),
                Value<bool> confirmed = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalStockDeltasCompanion.insert(
                txUuid: txUuid,
                branchId: branchId,
                productId: productId,
                qtyDeltaThousandths: qtyDeltaThousandths,
                reservedDeltaThousandths: reservedDeltaThousandths,
                confirmed: confirmed,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalStockDeltasTable, LocalStockDelta>(table),
                  BaseReferences<
                    _$Phase1Database,
                    $LocalStockDeltasTable,
                    LocalStockDelta
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalStockDeltasTableProcessedTableManager =
    ProcessedTableManager<
      _$Phase1Database,
      $LocalStockDeltasTable,
      LocalStockDelta,
      $$LocalStockDeltasTableFilterComposer,
      $$LocalStockDeltasTableOrderingComposer,
      $$LocalStockDeltasTableAnnotationComposer,
      $$LocalStockDeltasTableCreateCompanionBuilder,
      $$LocalStockDeltasTableUpdateCompanionBuilder,
      (
        LocalStockDelta,
        BaseReferences<
          _$Phase1Database,
          $LocalStockDeltasTable,
          LocalStockDelta
        >,
      ),
      LocalStockDelta,
      PrefetchHooks Function()
    >;

class $Phase1DatabaseManager {
  final _$Phase1Database _db;
  $Phase1DatabaseManager(this._db);
  $$LocalProductsTableTableManager get localProducts =>
      $$LocalProductsTableTableManager(_db, _db.localProducts);
  $$LocalSalesInvoicesTableTableManager get localSalesInvoices =>
      $$LocalSalesInvoicesTableTableManager(_db, _db.localSalesInvoices);
  $$LocalSalesInvoiceItemsTableTableManager get localSalesInvoiceItems =>
      $$LocalSalesInvoiceItemsTableTableManager(
        _db,
        _db.localSalesInvoiceItems,
      );
  $$LocalStockMovementsTableTableManager get localStockMovements =>
      $$LocalStockMovementsTableTableManager(_db, _db.localStockMovements);
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db, _db.syncOutbox);
  $$LocalSecurityStatesTableTableManager get localSecurityStates =>
      $$LocalSecurityStatesTableTableManager(_db, _db.localSecurityStates);
  $$SyncCursorsTableTableManager get syncCursors =>
      $$SyncCursorsTableTableManager(_db, _db.syncCursors);
  $$LocalStockDeltasTableTableManager get localStockDeltas =>
      $$LocalStockDeltasTableTableManager(_db, _db.localStockDeltas);
}
