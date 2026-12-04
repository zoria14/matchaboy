import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'sqlite.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    databaseFactory = databaseFactoryFfiWebNoWebWorker;
  }
  await initializeDateFormatting('id_ID');
  runApp(const MatchaBoyApp());
}

const _green = Color(0xFF315C42);
const _cream = Color(0xFFF7F5EF);
const _mint = Color(0xFFE7EFE6);

class MatchaBoyApp extends StatelessWidget {
  const MatchaBoyApp({super.key, this.store});

  final CashierStore? store;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kasir Matcha Boy',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _green,
          primary: _green,
          surface: _cream,
        ),
        scaffoldBackgroundColor: _cream,
        appBarTheme: const AppBarTheme(
          backgroundColor: _cream,
          foregroundColor: _green,
          elevation: 0,
          centerTitle: false,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: _cream,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: CashierHome(store: store ?? SqliteCashierStore()),
    );
  }
}

class _AppData {
  const _AppData({
    required this.products,
    required this.todaySales,
    required this.monthSales,
    required this.todaySummary,
    required this.monthSummary,
  });

  final List<Product> products;
  final List<Sale> todaySales;
  final List<Sale> monthSales;
  final SalesSummary todaySummary;
  final SalesSummary monthSummary;
}

class CashierHome extends StatefulWidget {
  const CashierHome({super.key, required this.store});

  final CashierStore store;

  @override
  State<CashierHome> createState() => _CashierHomeState();
}

class _CashierHomeState extends State<CashierHome> {
  int _tab = 0;
  late Future<_AppData> _data;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<_AppData> _load() async {
    await widget.store.initialise();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final month = DateTime(now.year, now.month);
    final results = await Future.wait<Object>([
      widget.store.getProducts(),
      widget.store.getTodaySales(),
      widget.store.getSalesForMonth(month),
      widget.store.getSummary(today, today),
      widget.store.getSummary(month, now),
    ]);
    return _AppData(
      products: results[0] as List<Product>,
      todaySales: results[1] as List<Sale>,
      monthSales: results[2] as List<Sale>,
      todaySummary: results[3] as SalesSummary,
      monthSummary: results[4] as SalesSummary,
    );
  }

  Future<void> _refresh() async {
    setState(() => _data = _load());
    await _data;
  }

  void _reportError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Tidak dapat menyimpan: $error')));
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _refresh();
    } catch (error) {
      _reportError(error);
    }
  }

  Future<bool> _authorize() async {
    if (!await widget.store.hasPin()) {
      if (!mounted) return false;
      final pin = await showDialog<String>(
        context: context,
        builder: (context) => const _PinDialog(
          title: 'Buat PIN kasir',
          message: 'Buat PIN 4 angka untuk melindungi tindakan penting.',
          confirm: true,
        ),
      );
      if (pin == null) return false;
      await widget.store.setPin(pin);
      return true;
    }
    if (!mounted) return false;
    final pin = await showDialog<String>(
      context: context,
      builder: (context) => const _PinDialog(
        title: 'Masukkan PIN',
        message: 'Verifikasi PIN untuk melanjutkan.',
      ),
    );
    if (pin == null) return false;
    final valid = await widget.store.verifyPin(pin);
    if (!valid && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('PIN tidak sesuai.')));
    }
    return valid;
  }

  Future<void> _closeDay() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tutup kasir hari ini?'),
        content: const Text(
          'Transaksi aktif hari ini akan diringkas dan dipindahkan dari riwayat harian. '
          'Laporan penjualan tetap tersimpan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Lanjut'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!await _authorize()) return;
    await _run(() async {
      await widget.store.closeDay(DateTime.now());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kasir hari ini berhasil ditutup.')),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_AppData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 44, color: _green),
                    const SizedBox(height: 12),
                    const Text(
                      'Data kasir gagal dimuat.',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text('${snapshot.error}', textAlign: TextAlign.center),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () => setState(() => _data = _load()),
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final data = snapshot.data!;
        final pages = [
          _DashboardPage(
            data: data,
            onNavigate: (index) => setState(() => _tab = index),
            onCloseDay: _closeDay,
          ),
          _CheckoutPage(
            products: data.products,
            onCheckout: (cart) async {
              await widget.store.createSale(cart);
              await _refresh();
            },
          ),
          _HistoryPage(sales: data.todaySales),
          _MenuPage(
            products: data.products,
            store: widget.store,
            authorize: _authorize,
            run: _run,
          ),
          _ReportsPage(data: data),
        ];
        return Scaffold(
          body: SafeArea(
            child: IndexedStack(index: _tab, children: pages),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (index) => setState(() => _tab = index),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: 'Beranda',
              ),
              NavigationDestination(
                icon: Icon(Icons.point_of_sale_outlined),
                selectedIcon: Icon(Icons.point_of_sale),
                label: 'Kasir',
              ),
              NavigationDestination(
                icon: Icon(Icons.receipt_long_outlined),
                selectedIcon: Icon(Icons.receipt_long),
                label: 'Riwayat',
              ),
              NavigationDestination(
                icon: Icon(Icons.local_cafe_outlined),
                selectedIcon: Icon(Icons.local_cafe),
                label: 'Menu',
              ),
              NavigationDestination(
                icon: Icon(Icons.bar_chart_outlined),
                selectedIcon: Icon(Icons.bar_chart),
                label: 'Laporan',
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DashboardPage extends StatelessWidget {
  const _DashboardPage({
    required this.data,
    required this.onNavigate,
    required this.onCloseDay,
  });

  final _AppData data;
  final ValueChanged<int> onNavigate;
  final VoidCallback onCloseDay;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: _mint,
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(Icons.eco_rounded, color: _green),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'MATCHA BOY',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.4,
                      color: _green,
                    ),
                  ),
                  Text(
                    'Kasir • Offline',
                    style: TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Laporan',
              onPressed: () => onNavigate(4),
              icon: const Icon(Icons.insert_chart_outlined, color: _green),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(now),
          style: const TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 4),
        const Text(
          'Selamat datang 👋',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: _green,
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: _green,
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              colors: [_green, Color(0xFF557A58)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'PENJUALAN HARI INI',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  letterSpacing: 1.3,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _money(data.todaySummary.total),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(
                    Icons.receipt_long,
                    color: Colors.white70,
                    size: 18,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '${data.todaySummary.count} transaksi',
                    style: const TextStyle(color: Colors.white),
                  ),
                  const Spacer(),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: () => onNavigate(2),
                    child: const Text('Lihat riwayat'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'Transaksi',
                value: '${data.todaySummary.count}',
                detail: 'hari ini',
                icon: Icons.receipt_long_outlined,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: 'Menu aktif',
                value: '${data.products.length}',
                detail:
                    '${data.products.where((p) => p.stock > 0).length} tersedia',
                icon: Icons.local_cafe_outlined,
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        const Text(
          'Akses cepat',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildQuickAction(
                icon: Icons.add_shopping_cart,
                label: 'Transaksi baru',
                onTap: () => onNavigate(1),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildQuickAction(
                icon: Icons.menu_book_outlined,
                label: 'Kelola menu',
                onTap: () => onNavigate(3),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildQuickAction(
                icon: Icons.analytics_outlined,
                label: 'Laporan',
                onTap: () => onNavigate(4),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Transaksi terbaru',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            TextButton(
              onPressed: () => onNavigate(2),
              child: const Text('Semua'),
            ),
          ],
        ),
        if (data.todaySales.isEmpty)
          _buildEmptyState(
            icon: Icons.receipt_long_outlined,
            text: 'Belum ada transaksi hari ini.',
          )
        else
          ...data.todaySales
              .take(3)
              .map(
                (sale) => _buildSaleTile(
                  sale: sale,
                  onTap: () => _showSaleDetails(context, sale),
                ),
              ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: onCloseDay,
          icon: const Icon(Icons.lock_clock_outlined),
          label: const Text('Tutup kasir hari ini'),
          style: OutlinedButton.styleFrom(
            foregroundColor: _green,
            minimumSize: const Size.fromHeight(50),
          ),
        ),
      ],
    );
  }
}

class _CheckoutPage extends StatefulWidget {
  const _CheckoutPage({required this.products, required this.onCheckout});

  final List<Product> products;
  final Future<void> Function(Map<int, int>) onCheckout;

  @override
  State<_CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<_CheckoutPage> {
  final Map<int, int> _cart = {};
  bool _isSaving = false;

  int get _total => widget.products.fold(
    0,
    (sum, product) => sum + product.price * (_cart[product.id] ?? 0),
  );

  void _change(Product product, int amount) {
    final current = _cart[product.id] ?? 0;
    final next = current + amount;
    if (next < 0 || next > product.stock) return;
    setState(() {
      if (next == 0) {
        _cart.remove(product.id);
      } else {
        _cart[product.id] = next;
      }
    });
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      await widget.onCheckout(Map<int, int>.from(_cart));
      if (!mounted) return;
      setState(_cart.clear);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transaksi berhasil disimpan.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Transaksi gagal: $error')));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _buildPageHeader(
        title: 'Kasir',
        subtitle: 'Pilih menu dan buat transaksi',
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            const Text(
              'Daftar menu',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            const SizedBox(height: 8),
            if (widget.products.isEmpty)
              _buildEmptyState(
                icon: Icons.local_cafe_outlined,
                text: 'Menu masih kosong. Tambahkan produk melalui tab Menu.',
              ),
            ...widget.products.map((product) {
              final quantity = _cart[product.id] ?? 0;
              return _ProductSaleTile(
                product: product,
                quantity: quantity,
                onAdd: () => _change(product, 1),
                onRemove: () => _change(product, -1),
              );
            }),
            const SizedBox(height: 14),
            const Text(
              'Ringkasan pesanan',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            const SizedBox(height: 8),
            if (_cart.isEmpty)
              _buildEmptyState(
                icon: Icons.shopping_bag_outlined,
                text: 'Pilih menu untuk mulai transaksi.',
              )
            else
              ...widget.products
                  .where((product) => (_cart[product.id] ?? 0) > 0)
                  .map(
                    (product) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(product.name),
                      subtitle: Text(
                        '${_cart[product.id]} × ${_money(product.price)}',
                      ),
                      trailing: Text(
                        _money(product.price * _cart[product.id]!),
                      ),
                    ),
                  ),
          ],
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'TOTAL',
                    style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 1,
                      color: Colors.black54,
                    ),
                  ),
                  Text(
                    _money(_total),
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: _green,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: _cart.isEmpty || _isSaving ? null : _checkout,
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: const Text('Simpan transaksi'),
              style: FilledButton.styleFrom(minimumSize: const Size(170, 52)),
            ),
          ],
        ),
      ),
    ],
  );
}

class _ProductSaleTile extends StatelessWidget {
  const _ProductSaleTile({
    required this.product,
    required this.quantity,
    required this.onAdd,
    required this.onRemove,
  });

  final Product product;
  final int quantity;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: _mint,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.local_cafe, color: _green),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  _money(product.price),
                  style: const TextStyle(
                    color: _green,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  product.stock == 0 ? 'Stok habis' : 'Stok ${product.stock}',
                  style: TextStyle(
                    fontSize: 11,
                    color: product.stock == 0 ? Colors.red : Colors.black54,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: quantity == 0 ? null : onRemove,
            icon: const Icon(Icons.remove_circle_outline),
            color: _green,
          ),
          Text(
            '$quantity',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          IconButton(
            key: ValueKey('add-product-${product.id}'),
            onPressed: product.stock <= quantity ? null : onAdd,
            icon: const Icon(Icons.add_circle),
            color: _green,
          ),
        ],
      ),
    ),
  );
}

class _HistoryPage extends StatelessWidget {
  const _HistoryPage({required this.sales});

  final List<Sale> sales;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _buildPageHeader(
        title: 'Riwayat transaksi',
        subtitle: 'Transaksi kasir yang masih aktif hari ini',
      ),
      Expanded(
        child: sales.isEmpty
            ? _buildEmptyState(
                icon: Icons.receipt_long_outlined,
                text: 'Belum ada transaksi hari ini.',
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                children: sales
                    .map(
                      (sale) => _buildSaleTile(
                        sale: sale,
                        onTap: () => _showSaleDetails(context, sale),
                      ),
                    )
                    .toList(),
              ),
      ),
    ],
  );
}

class _MenuPage extends StatelessWidget {
  const _MenuPage({
    required this.products,
    required this.store,
    required this.authorize,
    required this.run,
  });

  final List<Product> products;
  final CashierStore store;
  final Future<bool> Function() authorize;
  final Future<void> Function(Future<void> Function()) run;

  Future<void> _edit(BuildContext context, [Product? product]) async {
    final result = await showDialog<_ProductFormResult>(
      context: context,
      builder: (context) => _ProductDialog(product: product),
    );
    if (result == null) return;
    await run(
      () => store.saveProduct(
        id: product?.id,
        name: result.name,
        price: result.price,
        stock: result.stock,
      ),
    );
  }

  Future<void> _delete(BuildContext context, Product product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus menu?'),
        content: Text('Menu "${product.name}" akan dihapus dari daftar.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !await authorize()) return;
    await run(() => store.deleteProduct(product.id));
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _buildPageHeader(
        title: 'Kelola menu',
        subtitle: '${products.length} produk terdaftar',
        action: IconButton.filled(
          tooltip: 'Tambah menu',
          onPressed: () => _edit(context),
          icon: const Icon(Icons.add),
        ),
      ),
      Expanded(
        child: products.isEmpty
            ? _buildEmptyState(
                icon: Icons.local_cafe_outlined,
                text: 'Belum ada menu. Tambahkan menu baru.',
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                children: products
                    .map(
                      (product) => Card(
                        margin: const EdgeInsets.only(bottom: 9),
                        child: ListTile(
                          onTap: () => _edit(context, product),
                          leading: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: _mint,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.local_cafe, color: _green),
                          ),
                          title: Text(
                            product.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${_money(product.price)} • Stok ${product.stock}',
                          ),
                          trailing: PopupMenuButton<String>(
                            onSelected: (action) {
                              if (action == 'edit') _edit(context, product);
                              if (action == 'delete') _delete(context, product);
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(value: 'edit', child: Text('Ubah')),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Hapus'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
      ),
    ],
  );
}

class _ProductFormResult {
  const _ProductFormResult(this.name, this.price, this.stock);

  final String name;
  final int price;
  final int stock;
}

class _ProductDialog extends StatefulWidget {
  const _ProductDialog({this.product});

  final Product? product;

  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _price;
  late final TextEditingController _stock;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.product?.name ?? '');
    _price = TextEditingController(
      text: widget.product?.price.toString() ?? '',
    );
    _stock = TextEditingController(
      text: widget.product?.stock.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _stock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.product == null ? 'Tambah menu' : 'Ubah menu'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Nama menu'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Nama menu wajib diisi.'
                : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _price,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Harga (Rp)'),
            validator: _validateNumber,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _stock,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Stok'),
            validator: _validateNumber,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(
            context,
            _ProductFormResult(
              _name.text.trim(),
              int.parse(_price.text),
              int.parse(_stock.text),
            ),
          );
        },
        child: const Text('Simpan'),
      ),
    ],
  );

  String? _validateNumber(String? value) {
    final number = int.tryParse(value ?? '');
    if (number == null || number < 0) return 'Masukkan angka 0 atau lebih.';
    return null;
  }
}

class _ReportsPage extends StatefulWidget {
  const _ReportsPage({required this.data});

  final _AppData data;

  @override
  State<_ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<_ReportsPage> {
  bool _monthly = false;

  @override
  Widget build(BuildContext context) {
    final summary = _monthly
        ? widget.data.monthSummary
        : widget.data.todaySummary;
    final sales = _monthly ? widget.data.monthSales : widget.data.todaySales;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildPageHeader(
          title: 'Laporan',
          subtitle: 'Ringkasan penjualan tersimpan di perangkat',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                label: Text('Harian'),
                icon: Icon(Icons.today_outlined),
              ),
              ButtonSegment(
                value: true,
                label: Text('Bulanan'),
                icon: Icon(Icons.calendar_month_outlined),
              ),
            ],
            selected: {_monthly},
            onSelectionChanged: (values) =>
                setState(() => _monthly = values.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Container(
            padding: const EdgeInsets.all(20),
            width: double.infinity,
            decoration: BoxDecoration(
              color: _green,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _monthly ? 'PENJUALAN BULAN INI' : 'PENJUALAN HARI INI',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _money(summary.total),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${summary.count} transaksi',
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Text(
            _monthly ? 'Rincian bulan ini' : 'Rincian hari ini',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
        ),
        Expanded(
          child: sales.isEmpty
              ? _buildEmptyState(
                  icon: Icons.bar_chart,
                  text: 'Belum ada data penjualan untuk periode ini.',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  children: sales
                      .map(
                        (sale) => _buildSaleTile(
                          sale: sale,
                          onTap: () => _showSaleDetails(context, sale),
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({
    required this.title,
    required this.message,
    this.confirm = false,
  });

  final String title;
  final String message;
  final bool confirm;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.message),
        const SizedBox(height: 12),
        TextField(
          controller: _pin,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'PIN 4 angka',
            counterText: '',
          ),
        ),
        if (widget.confirm) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _confirm,
            keyboardType: TextInputType.number,
            maxLength: 4,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Ulangi PIN',
              counterText: '',
            ),
          ),
        ],
        if (_error != null)
          Text(_error!, style: const TextStyle(color: Colors.red)),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () {
          final pin = _pin.text;
          if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
            setState(() => _error = 'PIN harus terdiri dari 4 angka.');
            return;
          }
          if (widget.confirm && _confirm.text != pin) {
            setState(() => _error = 'Konfirmasi PIN belum cocok.');
            return;
          }
          Navigator.pop(context, pin);
        },
        child: const Text('Lanjut'),
      ),
    ],
  );
}

Widget _buildMetricCard({
  required String title,
  required String value,
  required String detail,
  required IconData icon,
}) {
  return Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: _green),
          const SizedBox(height: 12),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
          ),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(
            detail,
            style: const TextStyle(color: Colors.black54, fontSize: 12),
          ),
        ],
      ),
    ),
  );
}

Widget _buildQuickAction({
  required IconData icon,
  required String label,
  required VoidCallback onTap,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(18),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
        child: Column(
          children: [
            Icon(icon, color: _green),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _buildSaleTile({required Sale sale, required VoidCallback onTap}) {
  final itemCount = sale.lines.fold<int>(0, (sum, line) => sum + line.quantity);
  return Card(
    margin: const EdgeInsets.only(bottom: 9),
    child: ListTile(
      onTap: onTap,
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: _mint,
          borderRadius: BorderRadius.circular(13),
        ),
        child: const Icon(Icons.receipt_long, color: _green),
      ),
      title: Text(
        'Transaksi #${sale.id}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        DateFormat('HH:mm • d MMM', 'id_ID').format(sale.createdAt),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            _money(sale.total),
            style: const TextStyle(fontWeight: FontWeight.w700, color: _green),
          ),
          Text('$itemCount item', style: const TextStyle(fontSize: 11)),
        ],
      ),
    ),
  );
}

Widget _buildPageHeader({
  required String title,
  required String subtitle,
  Widget? action,
}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  color: _green,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(color: Colors.black54, fontSize: 13),
              ),
            ],
          ),
        ),
        if (action != null) action,
      ],
    ),
  );
}

Widget _buildEmptyState({required IconData icon, required String text}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 18),
    child: Column(
      children: [
        Icon(icon, size: 34, color: Colors.black38),
        const SizedBox(height: 8),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.black54),
        ),
      ],
    ),
  );
}

Future<void> _showSaleDetails(BuildContext context, Sale sale) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Detail transaksi #${sale.id}',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              DateFormat(
                'EEEE, d MMMM yyyy • HH:mm',
                'id_ID',
              ).format(sale.createdAt),
              style: const TextStyle(color: Colors.black54),
            ),
            const Divider(height: 24),
            ...sale.lines.map(
              (line) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(child: Text('${line.name} × ${line.quantity}')),
                    Text(_money(line.subtotal)),
                  ],
                ),
              ),
            ),
            const Divider(height: 24),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Total',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  _money(sale.total),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: _green,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

String _money(int amount) => NumberFormat.currency(
  locale: 'id_ID',
  symbol: 'Rp ',
  decimalDigits: 0,
).format(amount);
