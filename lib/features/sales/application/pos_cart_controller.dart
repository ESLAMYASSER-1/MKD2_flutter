import 'pos_checkout_service.dart';

/// Sale-in-progress state kept outside [PosPage] so switching between shell
/// sections (Sales -> Products -> Sales) does not lose the cart.
///
/// Lives for the app session only; it is not persisted to disk.
class PosCartController {
  Map<String, int> _quantities = {};
  Map<String, String> _lineDiscountTexts = {};
  String _invoiceDiscountText = '';
  String _paidText = '';
  String? _customerId;
  String _paymentMethod = 'cash';
  PosSaleServices _services = const PosSaleServices();

  Map<String, int> get quantities => Map.unmodifiable(_quantities);
  Map<String, String> get lineDiscountTexts =>
      Map.unmodifiable(_lineDiscountTexts);
  String get invoiceDiscountText => _invoiceDiscountText;
  String get paidText => _paidText;
  String? get customerId => _customerId;
  String get paymentMethod => _paymentMethod;
  PosSaleServices get services => _services;

  bool get isEmpty => _quantities.isEmpty;

  int get totalQuantityThousandths =>
      _quantities.values.fold(0, (sum, qty) => sum + qty);

  void save({
    required Map<String, int> quantities,
    required Map<String, String> lineDiscountTexts,
    required String invoiceDiscountText,
    required String paidText,
    required String? customerId,
    required String paymentMethod,
    required PosSaleServices services,
  }) {
    _quantities = {...quantities};
    _lineDiscountTexts = {...lineDiscountTexts};
    _invoiceDiscountText = invoiceDiscountText;
    _paidText = paidText;
    _customerId = customerId;
    _paymentMethod = paymentMethod;
    _services = services;
  }

  void clear() {
    _quantities = {};
    _lineDiscountTexts = {};
    _invoiceDiscountText = '';
    _paidText = '';
    _services = const PosSaleServices();
  }
}
