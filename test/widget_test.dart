import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:matchaboy/sqlite.dart';
import 'package:matchaboy/main.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  testWidgets('cashier can complete a stock-checked sale', (tester) async {
    final store = _FakeCashierStore();
    await tester.pumpWidget(MatchaBoyApp(store: store));
    await tester.pumpAndSettle();

    expect(find.text('Selamat datang 👋'), findsOneWidget);
    await tester.tap(find.text('Kasir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-product-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan transaksi'));
    await tester.pumpAndSettle();

    expect(store.sales, hasLength(1));
    expect(store.products.single.stock, 1);
  });
}

class _FakeCashierStore implements CashierStore {
  final List<Product> products = [
    const Product(id: 1, name: 'Matcha Latte', price: 18000, stock: 2),
  ];
  final List<Sale> sales = [];
  int _nextSaleId = 1;
  String? _pin;

  @override
  Future<void> initialise() async {}

  @override
  Future<List<Product>> getProducts() async => List.unmodifiable(products);

  @override
  Future<List<Sale>> getTodaySales() async => List.unmodifiable(sales);

  @override
  Future<List<Sale>> getSalesForMonth(DateTime month) async =>
      List.unmodifiable(sales);

  @override
  Future<SalesSummary> getSummary(DateTime start, DateTime end) async {
    final matching = sales.where((sale) {
      final date = sale.createdAt;
      return !date.isBefore(DateTime(start.year, start.month, start.day)) &&
          !date.isAfter(DateTime(end.year, end.month, end.day, 23, 59, 59));
    });
    final list = matching.toList();
    return SalesSummary(
      total: list.fold(0, (sum, sale) => sum + sale.total),
      count: list.length,
    );
  }

  @override
  Future<void> saveProduct({
    int? id,
    required String name,
    required int price,
    required int stock,
  }) async {
    if (id == null) {
      products.add(
        Product(
          id: products.length + 1,
          name: name,
          price: price,
          stock: stock,
        ),
      );
      return;
    }
    final index = products.indexWhere((product) => product.id == id);
    products[index] = Product(id: id, name: name, price: price, stock: stock);
  }

  @override
  Future<void> deleteProduct(int id) async {
    products.removeWhere((product) => product.id == id);
  }

  @override
  Future<void> createSale(Map<int, int> quantities) async {
    final lines = <SaleLine>[];
    var total = 0;
    for (final entry in quantities.entries) {
      final index = products.indexWhere((product) => product.id == entry.key);
      final product = products[index];
      if (product.stock < entry.value)
        throw StateError('Stok tidak mencukupi.');
      lines.add(
        SaleLine(
          name: product.name,
          quantity: entry.value,
          price: product.price,
        ),
      );
      total += entry.value * product.price;
      products[index] = Product(
        id: product.id,
        name: product.name,
        price: product.price,
        stock: product.stock - entry.value,
      );
    }
    sales.add(
      Sale(
        id: _nextSaleId++,
        createdAt: DateTime.now(),
        total: total,
        lines: lines,
      ),
    );
  }

  @override
  Future<void> closeDay(DateTime day) async {}

  @override
  Future<bool> hasPin() async => _pin != null;

  @override
  Future<void> setPin(String pin) async {
    _pin = pin;
  }

  @override
  Future<bool> verifyPin(String pin) async => _pin == pin;
}
