import '../../../core/utils/discount_calc.dart';
import 'pos_checkout_service.dart';

/// Sale-in-progress state kept outside [PosPage] so switching between shell
/// sections (Sales -> Products -> Sales) does not lose the cart.
///
/// Lives for the app session only; it is not persisted to disk.
class PosCartController {
  Map<String, int> _quantities = {};
  Map<String, String> _lineDiscountTexts = {};
  Map<String, DiscountMode> _lineDiscountModes = {};
  String _invoiceDiscountText = '';
  DiscountMode _invoiceDiscountMode = DiscountMode.cash;
  String _paidText = '';
  String? _customerId;
  String _paymentMethod = 'cash';
  PosSaleServices _services = const PosSaleServices();

  Map<String, int> get quantities => Map.unmodifiable(_quantities);
  Map<String, String> get lineDiscountTexts =>
      Map.unmodifiable(_lineDiscountTexts);
  Map<String, DiscountMode> get lineDiscountModes =>
      Map.unmodifiable(_lineDiscountModes);
  String get invoiceDiscountText => _invoiceDiscountText;
  DiscountMode get invoiceDiscountMode => _invoiceDiscountMode;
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
    Map<String, DiscountMode> lineDiscountModes = const {},
    DiscountMode invoiceDiscountMode = DiscountMode.cash,
  }) {
    _quantities = {...quantities};
    _lineDiscountTexts = {...lineDiscountTexts};
    _lineDiscountModes = {...lineDiscountModes};
    _invoiceDiscountText = invoiceDiscountText;
    _invoiceDiscountMode = invoiceDiscountMode;
    _paidText = paidText;
    _customerId = customerId;
    _paymentMethod = paymentMethod;
    _services = services;
  }

  void clear() {
    _quantities = {};
    _lineDiscountTexts = {};
    _lineDiscountModes = {};
    _invoiceDiscountText = '';
    _invoiceDiscountMode = DiscountMode.cash;
    _paidText = '';
    _services = const PosSaleServices();
  }
}
