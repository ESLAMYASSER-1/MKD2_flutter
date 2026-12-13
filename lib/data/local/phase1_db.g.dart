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
    eventType,
    payloadJson,
    status,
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
  final String eventType;
  final String payloadJson;
  final String status;
  final int retryCount;
  final String? lastError;
  final DateTime createdAt;
  const SyncOutboxData({
    required this.id,
    required this.clientTxUuid,
    required this.eventType,
    required this.payloadJson,
    required this.status,
    required this.retryCount,
    this.lastError,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['client_tx_uuid'] = Variable<String>(clientTxUuid);
    map['event_type'] = Variable<String>(eventType);
    map['payload_json'] = Variable<String>(payloadJson);
    map['status'] = Variable<String>(status);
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
      eventType: Value(eventType),
      payloadJson: Value(payloadJson),
      status: Value(status),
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
      eventType: serializer.fromJson<String>(json['eventType']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      status: serializer.fromJson<String>(json['status']),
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
      'eventType': serializer.toJson<String>(eventType),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'status': serializer.toJson<String>(status),
      'retryCount': serializer.toJson<int>(retryCount),
      'lastError': serializer.toJson<String?>(lastError),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  SyncOutboxData copyWith({
    String? id,
    String? clientTxUuid,
    String? eventType,
    String? payloadJson,
    String? status,
    int? retryCount,
    Value<String?> lastError = const Value.absent(),
    DateTime? createdAt,
  }) => SyncOutboxData(
    id: id ?? this.id,
    clientTxUuid: clientTxUuid ?? this.clientTxUuid,
    eventType: eventType ?? this.eventType,
    payloadJson: payloadJson ?? this.payloadJson,
    status: status ?? this.status,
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
      eventType: data.eventType.present ? data.eventType.value : this.eventType,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      status: data.status.present ? data.status.value : this.status,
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
          ..write('eventType: $eventType, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('status: $status, ')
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
    eventType,
    payloadJson,
    status,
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
          other.eventType == this.eventType &&
          other.payloadJson == this.payloadJson &&
          other.status == this.status &&
          other.retryCount == this.retryCount &&
          other.lastError == this.lastError &&
          other.createdAt == this.createdAt);
}

class SyncOutboxCompanion extends UpdateCompanion<SyncOutboxData> {
  final Value<String> id;
  final Value<String> clientTxUuid;
  final Value<String> eventType;
  final Value<String> payloadJson;
  final Value<String> status;
  final Value<int> retryCount;
  final Value<String?> lastError;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const SyncOutboxCompanion({
    this.id = const Value.absent(),
    this.clientTxUuid = const Value.absent(),
    this.eventType = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.status = const Value.absent(),
    this.retryCount = const Value.absent(),
    this.lastError = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncOutboxCompanion.insert({
    required String id,
    required String clientTxUuid,
    required String eventType,
    required String payloadJson,
    this.status = const Value.absent(),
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
    Expression<String>? eventType,
    Expression<String>? payloadJson,
    Expression<String>? status,
    Expression<int>? retryCount,
    Expression<String>? lastError,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (clientTxUuid != null) 'client_tx_uuid': clientTxUuid,
      if (eventType != null) 'event_type': eventType,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (status != null) 'status': status,
      if (retryCount != null) 'retry_count': retryCount,
      if (lastError != null) 'last_error': lastError,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncOutboxCompanion copyWith({
    Value<String>? id,
    Value<String>? clientTxUuid,
    Value<String>? eventType,
    Value<String>? payloadJson,
    Value<String>? status,
    Value<int>? retryCount,
    Value<String?>? lastError,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return SyncOutboxCompanion(
      id: id ?? this.id,
      clientTxUuid: clientTxUuid ?? this.clientTxUuid,
      eventType: eventType ?? this.eventType,
      payloadJson: payloadJson ?? this.payloadJson,
      status: status ?? this.status,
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
    if (eventType.present) {
      map['event_type'] = Variable<String>(eventType.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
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
          ..write('eventType: $eventType, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('status: $status, ')
          ..write('retryCount: $retryCount, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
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
  required String eventType,
  required String payloadJson,
  Value<String> status,
  Value<int> retryCount,
  Value<String?> lastError,
  required DateTime createdAt,
  Value<int> rowid,
});
typedef $$SyncOutboxTableUpdateCompanionBuilder = SyncOutboxCompanion Function({
  Value<String> id,
  Value<String> clientTxUuid,
  Value<String> eventType,
  Value<String> payloadJson,
  Value<String> status,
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

  GeneratedColumn<String> get eventType =>
      $composableBuilder(column: $table.eventType, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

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
                Value<String> eventType = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> retryCount = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncOutboxCompanion(
                id: id,
                clientTxUuid: clientTxUuid,
                eventType: eventType,
                payloadJson: payloadJson,
                status: status,
                retryCount: retryCount,
                lastError: lastError,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String clientTxUuid,
                required String eventType,
                required String payloadJson,
                Value<String> status = const Value.absent(),
                Value<int> retryCount = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => SyncOutboxCompanion.insert(
                id: id,
                clientTxUuid: clientTxUuid,
                eventType: eventType,
                payloadJson: payloadJson,
                status: status,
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
}
