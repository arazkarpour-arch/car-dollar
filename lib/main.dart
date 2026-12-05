import 'package:flutter/material.dart';
import 'config.dart';
import 'logic.dart';

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'قیمت خودرو و دلار',
        theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
        builder: (c, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
        home: DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('خودرو صفر و دلار'),
              bottom: const TabBar(tabs: [Tab(text: 'گزارش'), Tab(text: 'روند'), Tab(text: 'تنظیمات')]),
            ),
            body: const TabBarView(children: [ReportTab(), TrendTab(), SettingsTab()]),
          ),
        ),
      );
}

// ---------------- گزارش ----------------
class ReportTab extends StatefulWidget {
  const ReportTab({super.key});
  @override
  State<ReportTab> createState() => _ReportTabState();
}

class _ReportTabState extends State<ReportTab> {
  final baseCtrl = TextEditingController();
  final todayCtrl = TextEditingController(text: toShamsi(isoDate(DateTime.now())));
  List<Result> results = [];
  String msg = '';

  @override
  void initState() {
    super.initState();
    distinctDates().then((d) {
      if (d.isNotEmpty && mounted) setState(() => baseCtrl.text = toShamsi(d.first));
    });
  }

  Future<void> _run() async {
    final b = shamsiToIso(baseCtrl.text), t = shamsiToIso(todayCtrl.text);
    if (b == null || t == null) {
      setState(() => msg = 'تاریخ را به شکل 1405/09/14 وارد کنید');
      return;
    }
    final r = <Result>[];
    for (final c in cars) {
      final x = await compareCar(c, b, t);
      if (x != null) r.add(x);
    }
    setState(() {
      results = r;
      msg = r.isEmpty ? 'داده کافی نیست. ابتدا در «تنظیمات» قیمت‌ها و دلار را دریافت کنید.' : '';
    });
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [
          Expanded(child: TextField(controller: baseCtrl, decoration: const InputDecoration(labelText: 'تاریخ مبنا (شمسی)'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: todayCtrl, decoration: const InputDecoration(labelText: 'تاریخ مقایسه'))),
        ]),
        const SizedBox(height: 8),
        FilledButton(onPressed: _run, child: const Text('محاسبه')),
        if (msg.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(msg)),
        for (final r in results)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.car.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text('قیمت مبنا (${toShamsi(r.baseDate)}): ${fmt(r.p0)} تومان'),
                Text('دلار مبنا: ${fmt(r.d0)}  ←  قیمت دلاری: \$${fmt(r.usd)}'),
                Text('دلار امروز: ${fmt(r.d1)}  ←  تعدیل‌شده: ${fmt(r.adjusted)} تومان'),
                Text('قیمت امروز بازار: ${fmt(r.p1)} تومان'),
                Text('${r.pct >= 0 ? '+' : ''}${r.pct.toStringAsFixed(2)}%',
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: r.pct >= 0 ? Colors.green : Colors.red)),
              ]),
            ),
          ),
      ]);
}

// ---------------- روند ----------------
class TrendTab extends StatefulWidget {
  const TrendTab({super.key});
  @override
  State<TrendTab> createState() => _TrendTabState();
}

class _TrendTabState extends State<TrendTab> {
  CarConfig car = cars.first;
  List<Map<String, Object?>> rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final h = await history(car.id);
    if (mounted) setState(() => rows = h);
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: DropdownButton<CarConfig>(
            value: car,
            isExpanded: true,
            items: [for (final c in cars) DropdownMenuItem(value: c, child: Text(c.name))],
            onChanged: (c) {
              if (c != null) {
                car = c;
                _load();
              }
            },
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('داده‌ای ثبت نشده'))
              : ListView(children: [
                  for (final r in rows)
                    ListTile(
                      title: Text('${toShamsi(r['date'] as String)} — ${fmt(r['price'] as int)} تومان'),
                      subtitle: Text(r['usd'] == null
                          ? 'نرخ دلار ثبت نشده'
                          : 'دلار: ${fmt(r['usd'] as int)}  |  قیمت دلاری: \$${fmt((r['price'] as int) / (r['usd'] as int))}'),
                    ),
                ]),
        ),
      ]);
}

// ---------------- تنظیمات ----------------
class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key});
  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  final logs = <String>[];
  bool busy = false;
  final dDate = TextEditingController(text: toShamsi(isoDate(DateTime.now())));
  final dRate = TextEditingController();
  final pDate = TextEditingController();
  final pPrice = TextEditingController();
  CarConfig car = cars.first;

  void _log(String s) {
    if (mounted) setState(() => logs.insert(0, s));
  }

  int? _num(String s) => int.tryParse(normText(s).replaceAll(RegExp(r'[,٬\s]'), ''));

  Future<void> _task(Future<void> Function() f) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await f();
    } catch (e) {
      _log('خطا: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        FilledButton.icon(
          onPressed: busy ? null : () => _task(() async {
                await collect(_log);
                _log('✅ دریافت قیمت‌ها تمام شد');
              }),
          icon: const Icon(Icons.download),
          label: const Text('دریافت قیمت‌های امروز'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: busy ? null : () => _task(() async {
                final h = await fetchDollarHistory(365);
                for (final e in h.entries) {
                  await saveDollar(e.key, e.value, 'tgju');
                }
                _log('${h.length} روز نرخ دلار ذخیره شد');
              }),
          child: const Text('دریافت سابقه دلار (یک سال)'),
        ),
        if (busy) const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator()),
        const Divider(height: 32),
        const Text('ثبت دستی نرخ دلار (تومان)', style: TextStyle(fontWeight: FontWeight.bold)),
        Row(children: [
          Expanded(child: TextField(controller: dDate, decoration: const InputDecoration(labelText: 'تاریخ شمسی'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: dRate, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'نرخ دلار'))),
        ]),
        TextButton(
          onPressed: () async {
            final iso = shamsiToIso(dDate.text), rate = _num(dRate.text);
            if (iso == null || rate == null) return _log('ورودی نامعتبر است');
            await saveDollar(iso, rate, 'manual');
            _log('دلار ${dDate.text} ثبت شد');
          },
          child: const Text('ذخیره نرخ دلار'),
        ),
        const Divider(height: 32),
        const Text('ثبت دستی قیمت خودرو (برای تاریخ‌های گذشته)', style: TextStyle(fontWeight: FontWeight.bold)),
        DropdownButton<CarConfig>(
          value: car,
          isExpanded: true,
          items: [for (final c in cars) DropdownMenuItem(value: c, child: Text(c.name))],
          onChanged: (c) => setState(() => car = c ?? car),
        ),
        Row(children: [
          Expanded(child: TextField(controller: pDate, decoration: const InputDecoration(labelText: 'تاریخ شمسی'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: pPrice, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قیمت (تومان)'))),
        ]),
        TextButton(
          onPressed: () async {
            final iso = shamsiToIso(pDate.text), price = _num(pPrice.text);
            if (iso == null || price == null) return _log('ورودی نامعتبر است');
            await saveDailyPrice(iso, car.id, 'all', price, 0);
            _log('قیمت ${car.name} در ${pDate.text} ثبت شد');
          },
          child: const Text('ذخیره قیمت خودرو'),
        ),
        const Divider(height: 32),
        for (final l in logs) Text(l),
      ]);
}
