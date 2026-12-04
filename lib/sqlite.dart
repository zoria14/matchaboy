import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.price,
    required this.stock,
  });

  final int id;
  final String name;
  final int price;
  final int stock;

  factory Product.fromMap(Map<String, Object?> map) => Product(
    id: map['id']! as int,
    name: map['name']! as String,
    price: map['price']! as int,
    stock: map['stock']! as int,
  );
}

class SaleLine {
  const SaleLine({
    required this.name,
    required this.quantity,
    required this.price,
  });

  final String name;
  final int quantity;
  final int price;
  int get subtotal => quantity * price;
}

class Sale {
  const Sale({
    required this.id,
    required this.createdAt,
    required this.total,
    required this.lines,
  });

  final int id;
  final DateTime createdAt;
  final int total;
  final List<SaleLine> lines;
}

class SalesSummary {
  const SalesSummary({required this.total, required this.count});

  final int total;
  final int count;
}

abstract interface class CashierStore {
  Future<void> initialise();
  Future<List<Product>> getProducts();
  Future<List<Sale>> getTodaySales();
  Future<List<Sale>> getSalesForMonth(DateTime month);
  Future<SalesSummary> getSummary(DateTime start, DateTime end);
  Future<void> saveProduct({
    int? id,
    required String name,
    required int price,
    required int stock,
  });
  Future<void> deleteProduct(int id);
  Future<void> createSale(Map<int, int> quantities);
  Future<void> closeDay(DateTime day);
  Future<bool> hasPin();
  Future<void> setPin(String pin);
  Future<bool> verifyPin(String pin);
}

class SqliteCashierStore implements CashierStore {
  SqliteCashierStore({FlutterSecureStorage? secureStorage})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const _pinKey = 'cashier_pin';
  final FlutterSecureStorage _secureStorage;
  Database? _database;

  Future<Database> get _db async {
    final database = _database;
    if (database != null) return database;
    throw StateError('Database belum diinisialisasi.');
  }

  @override
  Future<void> initialise() async {
    if (_database != null) return;
    final databasePath = await getDatabasesPath();
    _database = await openDatabase(
      path.join(databasePath, 'matcha_boy.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE products (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            price INTEGER NOT NULL CHECK(price >= 0),
            stock INTEGER NOT NULL CHECK(stock >= 0)
          )
        ''');
        await db.execute('''
          CREATE TABLE sales (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            created_at TEXT NOT NULL,
            total INTEGER NOT NULL,
            closed INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE sale_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            sale_id INTEGER NOT NULL REFERENCES sales(id) ON DELETE CASCADE,
            product_id INTEGER,
            name TEXT NOT NULL,
            quantity INTEGER NOT NULL,
            price INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE day_closings (
            day TEXT PRIMARY KEY,
            total INTEGER NOT NULL,
            transaction_count INTEGER NOT NULL
          )
        ''');
      },
    );
  }

  @override
  Future<List<Product>> getProducts() async {
    final rows = await (await _db).query(
      'products',
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(Product.fromMap).toList();
  }

  @override
  Future<List<Sale>> getTodaySales() async {
    final today = _dateKey(DateTime.now());
    final rows = await (await _db).query(
      'sales',
      where: 'substr(created_at, 1, 10) = ? AND closed = 0',
      whereArgs: [today],
      orderBy: 'created_at DESC',
    );
    return _loadSales(rows);
  }

  @override
  Future<List<Sale>> getSalesForMonth(DateTime month) async {
    final prefix =
        '${month.year.toString().padLeft(4, '0')}-'
        '${month.month.toString().padLeft(2, '0')}';
    final rows = await (await _db).query(
      'sales',
      where: 'substr(created_at, 1, 7) = ?',
      whereArgs: [prefix],
      orderBy: 'created_at DESC',
    );
    return _loadSales(rows);
  }

  Future<List<Sale>> _loadSales(List<Map<String, Object?>> rows) async {
    final db = await _db;
    final sales = <Sale>[];
    for (final row in rows) {
      final saleId = row['id']! as int;
      final lineRows = await db.query(
        'sale_items',
        where: 'sale_id = ?',
        whereArgs: [saleId],
        orderBy: 'id',
      );
      sales.add(
        Sale(
          id: saleId,
          createdAt: DateTime.parse(row['created_at']! as String),
          total: row['total']! as int,
          lines: lineRows
              .map(
                (line) => SaleLine(
                  name: line['name']! as String,
                  quantity: line['quantity']! as int,
                  price: line['price']! as int,
                ),
              )
              .toList(),
        ),
      );
    }
    return sales;
  }

  @override
  Future<SalesSummary> getSummary(DateTime start, DateTime end) async {
    final result = await (await _db).rawQuery(
      'SELECT '
      'COALESCE((SELECT SUM(total) FROM sales WHERE substr(created_at, 1, 10) BETWEEN ? AND ?), 0) + '
      'COALESCE((SELECT SUM(total) FROM day_closings WHERE day BETWEEN ? AND ?), 0) AS total, '
      'COALESCE((SELECT COUNT(*) FROM sales WHERE substr(created_at, 1, 10) BETWEEN ? AND ?), 0) + '
      'COALESCE((SELECT SUM(transaction_count) FROM day_closings WHERE day BETWEEN ? AND ?), 0) AS count',
      [
        _dateKey(start),
        _dateKey(end),
        _dateKey(start),
        _dateKey(end),
        _dateKey(start),
        _dateKey(end),
        _dateKey(start),
        _dateKey(end),
      ],
    );
    return SalesSummary(
      total: result.first['total']! as int,
      count: result.first['count']! as int,
    );
  }

  @override
  Future<void> saveProduct({
    int? id,
    required String name,
    required int price,
    required int stock,
  }) async {
    final db = await _db;
    final values = {'name': name.trim(), 'price': price, 'stock': stock};
    if (id == null) {
      await db.insert('products', values);
    } else {
      final changed = await db.update(
        'products',
        values,
        where: 'id = ?',
        whereArgs: [id],
      );
      if (changed != 1) throw StateError('Menu tidak ditemukan.');
    }
  }

  @override
  Future<void> deleteProduct(int id) async {
    final changed = await (await _db).delete(
      'products',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (changed != 1) throw StateError('Menu tidak ditemukan.');
  }

  @override
  Future<void> createSale(Map<int, int> quantities) async {
    if (quantities.isEmpty ||
        quantities.values.any((quantity) => quantity <= 0)) {
      throw ArgumentError('Keranjang masih kosong.');
    }
    final db = await _db;
    await db.transaction((transaction) async {
      final dayKey = _dateKey(DateTime.now());
      final closedDays = await transaction.query(
        'day_closings',
        where: 'day = ?',
        whereArgs: [dayKey],
        limit: 1,
      );
      if (closedDays.isNotEmpty) {
        throw StateError('Kasir hari ini sudah ditutup.');
      }

      var total = 0;
      final selectedProducts = <Product>[];
      for (final entry in quantities.entries) {
        final rows = await transaction.query(
          'products',
          where: 'id = ?',
          whereArgs: [entry.key],
          limit: 1,
        );
        if (rows.isEmpty) throw StateError('Menu sudah tidak tersedia.');
        final product = Product.fromMap(rows.first);
        if (product.stock < entry.value) {
          throw StateError('Stok ${product.name} tidak mencukupi.');
        }
        selectedProducts.add(product);
        total += product.price * entry.value;
      }

      final saleId = await transaction.insert('sales', {
        'created_at': DateTime.now().toIso8601String(),
        'total': total,
        'closed': 0,
      });
      for (final product in selectedProducts) {
        final quantity = quantities[product.id]!;
        await transaction.insert('sale_items', {
          'sale_id': saleId,
          'product_id': product.id,
          'name': product.name,
          'quantity': quantity,
          'price': product.price,
        });
        await transaction.update(
          'products',
          {'stock': product.stock - quantity},
          where: 'id = ?',
          whereArgs: [product.id],
        );
      }
    });
  }

  @override
  Future<void> closeDay(DateTime day) async {
    final key = _dateKey(day);
    final db = await _db;
    await db.transaction((transaction) async {
      final existing = await transaction.query(
        'day_closings',
        where: 'day = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw StateError('Kasir hari ini sudah ditutup.');
      }
      final totals = await transaction.rawQuery(
        'SELECT COALESCE(SUM(total), 0) AS total, COUNT(*) AS count '
        'FROM sales WHERE substr(created_at, 1, 10) = ? AND closed = 0',
        [key],
      );
      await transaction.insert('day_closings', {
        'day': key,
        'total': totals.first['total'],
        'transaction_count': totals.first['count'],
      });
      final saleIds = await transaction.query(
        'sales',
        columns: ['id'],
        where: 'substr(created_at, 1, 10) = ? AND closed = 0',
        whereArgs: [key],
      );
      final ids = saleIds.map((sale) => sale['id']).toList();
      if (ids.isNotEmpty) {
        final placeholders = List.filled(ids.length, '?').join(', ');
        await transaction.rawDelete(
          'DELETE FROM sale_items WHERE sale_id IN ($placeholders)',
          ids,
        );
        await transaction.rawDelete(
          'DELETE FROM sales WHERE id IN ($placeholders)',
          ids,
        );
      }
    });
  }

  @override
  Future<bool> hasPin() async =>
      await _secureStorage.read(key: _pinKey) != null;

  @override
  Future<void> setPin(String pin) async {
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      throw ArgumentError('PIN harus terdiri dari 4 angka.');
    }
    await _secureStorage.write(key: _pinKey, value: pin);
  }

  @override
  Future<bool> verifyPin(String pin) async =>
      await _secureStorage.read(key: _pinKey) == pin;

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
