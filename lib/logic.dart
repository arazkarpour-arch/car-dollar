import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shamsi_date/shamsi_date.dart';
import 'package:sqflite/sqflite.dart';
import 'config.dart';

// ======================= ابزارها =======================
Map _m(Object? x) => x is Map ? x : const {};
List _l(Object? x) => x is List ? x : const [];

String isoDate(DateTime d) => d.toIso8601String().substring(0, 10);

String toShamsi(String iso) {
  final f = Jalali.fromDateTime(DateTime.parse(iso)).formatter;
  return '${f.yyyy}/${f.mm}/${f.dd}';
}

String? shamsiToIso(String s) {
  final m = RegExp(r'^(\d{4})/(\d{1,2})/(\d{1,2})$').firstMatch(normText(s));
  if (m == null) return null;
  try {
    return isoDate(Jalali(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)).toDateTime());
  } catch (_) {
    return null;
  }
}

String fmt(num v) {
  final s = v.round().abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return (v < 0 ? '-' : '') + b.toString();
}

// ======================= پردازش متن =======================
String normText(Object? input) {
  var t = (input ?? '').toString();
  const fa = '۰۱۲۳۴۵۶۷۸۹', ar = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    t = t.replaceAll(fa[i], '$i').replaceAll(ar[i], '$i');
  }
  t = t.replaceAll('ي', 'ی').replaceAll('ك', 'ک').replaceAll('\u200c', ' ');
  return t.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
}

/// تبدیل متن یا عدد قیمت به تومان
int? parsePrice(Object? v) {
  if (v == null) return null;
  if (v is num) return v > 0 ? v.toInt() : null;
  final s = normText(v);
  if (s.isEmpty || s.contains('توافقی') || s.contains('تماس')) return null;
  final isRial = s.contains('ریال');
  int n;
  if (s.contains('میلیارد') || s.contains('میلیون')) {
    final clean = s.replaceAll(',', '').replaceAll('٬', '');
    double total = 0;
    for (final m in RegExp(r'(\d+(?:[./]\d+)?)\s*(میلیارد|میلیون|هزار)').allMatches(clean)) {
      final x = double.parse(m.group(1)!.replaceAll('/', '.'));
      final u = m.group(2) == 'میلیارد' ? 1e9 : m.group(2) == 'میلیون' ? 1e6 : 1e3;
      total += x * u;
    }
    if (total == 0) return null;
    n = total.round();
  } else {
    final nums = RegExp(r'\d[\d,٬]*')
        .allMatches(s)
        .map((m) => int.tryParse(m.group(0)!.replaceAll(RegExp(r'\D'), '')))
        .whereType<int>()
        .toList();
    if (nums.isEmpty) return null;
    n = nums.reduce(max);
  }
  if (isRial) n ~/= 10;
  return n > 0 ? n : null;
}

bool isZeroKm(String title, String mileage) {
  final mil = normText(mileage);
  if (mil == '0') return true;
  final s = '${normText(title)} $mil';
  return s.contains('صفر') ||
      RegExp(r'کارکرد\s*:?\s*0(?!\d)').hasMatch(s) ||
      RegExp(r'(^|\s)0\s*(کیلومتر|km)').hasMatch(s);
}

bool matchesCar(String title, CarConfig car) {
  final t = normText(title);
  if (!car.must.every((w) => t.contains(normText(w)))) return false;
  for (final w in [...car.exclude, ...globalExclude]) {
    if (t.contains(normText(w))) return false;
  }
  return true;
}

/// حذف داده‌های پرت و محاسبه میانه
int? robustMedian(List<int> prices) {
  final a = prices.where((x) => x > 0).toList()..sort();
  if (a.isEmpty) return null;
  int med(List<int> l) {
    final m = l.length ~/ 2;
    return l.length.isOdd ? l[m] : (l[m - 1] + l[m]) ~/ 2;
  }
  if (a.length < 4) return med(a);
  final q1 = a[(a.length * 0.25).floor()];
  final q3 = a[min((a.length * 0.75).floor(), a.length - 1)];
  final iqr = q3 - q1;
  final f = a.where((x) => x >= q1 - 1.5 * iqr && x <= q3 + 1.5 * iqr).toList();
  return med(f.isEmpty ? a : f);
}

// ======================= پایگاه داده =======================
Database? _db;

Future<Database> getDb() async {
  if (_db != null) return _db!;
  final path = p.join(await getDatabasesPath(), 'car_prices.db');
  _db = await openDatabase(path, version: 1, onCreate: (db, v) async {
    await db.execute('CREATE TABLE listings(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, '
        'car_id TEXT, source TEXT, title TEXT, price INTEGER, url TEXT, UNIQUE(date, source, url))');
    await db.execute('CREATE TABLE daily_prices(date TEXT, car_id TEXT, source TEXT, '
        'median_price INTEGER, n INTEGER, PRIMARY KEY(date, car_id, source))');
    await db.execute('CREATE TABLE dollar_rates(date TEXT PRIMARY KEY, rate INTEGER, provider TEXT)');
  });
  return _db!;
}

Future<void> saveListing(String date, String carId, String src, String title, int price, String url) async {
  final db = await getDb();
  await db.rawInsert('INSERT OR IGNORE INTO listings(date,car_id,source,title,price,url) VALUES (?,?,?,?,?,?)',
      [date, carId, src, title, price, url]);
}

Future<void> saveDailyPrice(String date, String carId, String src, int price, int n) async {
  final db = await getDb();
  await db.rawInsert('INSERT OR REPLACE INTO daily_prices VALUES (?,?,?,?,?)', [date, carId, src, price, n]);
}

Future<void> saveDollar(String date, int rate, String provider) async {
  final db = await getDb();
  await db.rawInsert('INSERT OR REPLACE INTO dollar_rates VALUES (?,?,?)', [date, rate, provider]);
}

Future<Map<String, Object?>?> _carPrice(String carId, String date) async {
  final db = await getDb();
  final r = await db.rawQuery(
      "SELECT date, median_price FROM daily_prices WHERE car_id=? AND source='all' AND date<=? "
      'ORDER BY date DESC LIMIT 1', [carId, date]);
  return r.isEmpty ? null : r.first;
}

Future<Map<String, Object?>?> _dollar(String date) async {
  final db = await getDb();
  final r = await db.rawQuery('SELECT date, rate FROM dollar_rates WHERE date<=? ORDER BY date DESC LIMIT 1', [date]);
  return r.isEmpty ? null : r.first;
}

Future<List<String>> distinctDates() async {
  final db = await getDb();
  final r = await db.rawQuery('SELECT DISTINCT date FROM daily_prices ORDER BY date');
  return r.map((e) => e['date'] as String).toList();
}

Future<List<Map<String, Object?>>> history(String carId) async {
  final db = await getDb();
  return db.rawQuery('''
    SELECT p.date, p.median_price AS price,
      (SELECT rate FROM dollar_rates d WHERE d.date <= p.date ORDER BY d.date DESC LIMIT 1) AS usd
    FROM daily_prices p WHERE p.car_id=? AND p.source='all' ORDER BY p.date DESC''', [carId]);
}

// ======================= درخواست اینترنتی =======================
const _headers = {
  'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/124.0 Mobile Safari/537.36',
  'Accept': 'application/json',
};

Future<dynamic> _req(String method, Uri uri, {Object? body}) async {
  for (var i = 0; i < 3; i++) {
    try {
      final r = method == 'GET'
          ? await http.get(uri, headers: _headers).timeout(const Duration(seconds: 20))
          : await http
              .post(uri, headers: {..._headers, 'Content-Type': 'application/json'}, body: jsonEncode(body))
              .timeout(const Duration(seconds: 20));
      await Future.delayed(requestDelay);
      if (r.statusCode == 200) return jsonDecode(utf8.decode(r.bodyBytes));
      if (r.statusCode == 403 || r.statusCode == 429) {
        await Future.delayed(Duration(seconds: 5 * (i + 1)));
      }
    } catch (_) {
      await Future.delayed(const Duration(seconds: 3));
    }
  }
  return null;
}

// ======================= نرخ دلار =======================
Future<Map<String, int>> fetchDollarHistory(int length) async {
  final uri = Uri.https('api.tgju.org', '/v1/market/indicator/summary-table-data/price_dollar_rl',
      {'lang': 'fa', 'order_dir': 'desc', 'start': '0', 'length': '$length'});
  final r = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 30));
  if (r.statusCode != 200) throw Exception('کد خطای tgju: ${r.statusCode}');
  final rows = _l(_m(jsonDecode(utf8.decode(r.bodyBytes)))['data']);
  final out = <String, int>{};
  for (final row in rows) {
    final cells = _l(row).map((c) => normText(c.toString().replaceAll(RegExp(r'<[^>]+>'), ''))).toList();
    if (cells.length < 4) continue;
    final d = cells.firstWhere((c) => RegExp(r'^20\d{2}/\d{2}/\d{2}$').hasMatch(c), orElse: () => '');
    if (d.isEmpty) continue;
    final closeRial = parsePrice(cells[3]); // ستون چهارم = قیمت پایانی (ریال)
    if (closeRial != null) out[d.replaceAll('/', '-')] = closeRial ~/ 10;
  }
  return out;
}

Future<int?> fetchTodayDollar() async {
  final h = await fetchDollarHistory(5);
  if (h.isEmpty) return null;
  final latest = h.keys.reduce((a, b) => a.compareTo(b) > 0 ? a : b);
  return h[latest];
}

// ======================= آگهی‌ها =======================
class Listing {
  final String title;
  final int? price;
  final String mileage;
  final String url;
  Listing(this.title, this.price, this.mileage, this.url);
}

Future<List<Listing>> fetchBama(CarConfig car) async {
  final out = <Listing>[];
  for (var page = 1; page <= maxPages; page++) {
    final data = await _req('GET',
        Uri.https('bama.ir', '/cad/api/search', {'vehicle': car.bamaVehicle, 'pageIndex': '$page'}));
    final ads = _l(_m(_m(data)['data'])['ads']);
    if (ads.isEmpty) break;
    for (final ad in ads) {
      final det = _m(_m(ad)['detail']);
      final pr = _m(_m(ad)['price']);
      var url = (det['url'] ?? '').toString();
      if (url.isNotEmpty && !url.startsWith('http')) url = 'https://bama.ir$url';
      out.add(Listing(
        '${det['title'] ?? ''} ${det['trim'] ?? ''} ${det['year'] ?? ''}',
        parsePrice(pr['price']) ?? parsePrice(pr['price_text']),
        (det['mileage'] ?? '').toString(),
        url.isEmpty ? 'bama-${det['code'] ?? out.length}' : url,
      ));
    }
  }
  return out;
}

Future<List<Listing>> fetchDivar(CarConfig car) async {
  final out = <Listing>[];
  final seen = <String>{};
  for (var page = 1; page <= maxPages; page++) {
    final payload = {
      'city_ids': divarCityIds,
      'pagination_data': {
        '@type': 'type.googleapis.com/post_list.PaginationData',
        'page': page,
        'layer_page': page,
      },
      'search_data': {
        'form_data': {
          'data': {
            'category': {'str': {'value': 'light'}}
          }
        },
        'query': car.query,
      },
    };
    final data = await _req('POST', Uri.https('api.divar.ir', '/v8/postlist/w/search'), body: payload);
    final widgets = _l(_m(data)['list_widgets']);
    var added = 0;
    for (final w in widgets) {
      final d = _m(_m(w)['data']);
      final title = (d['title'] ?? '').toString();
      if (title.isEmpty) continue;
      final token = (_m(_m(d['action'])['payload'])['token'] ?? '').toString();
      if (token.isNotEmpty && !seen.add(token)) continue;
      added++;
      final lines = ['top_description_text', 'middle_description_text', 'bottom_description_text', 'description']
          .expand((k) => (d[k] ?? '').toString().split('\n'))
          .toList();
      final priceLine = lines.firstWhere((x) => x.contains('تومان'), orElse: () => '');
      final milLine = lines.firstWhere((x) => x.contains('کارکرد') || x.contains('صفر'), orElse: () => '');
      out.add(Listing(title, parsePrice(priceLine), milLine,
          token.isEmpty ? 'divar-${out.length}' : 'https://divar.ir/v/$token'));
    }
    if (added == 0) break;
  }
  return out;
}

// ======================= جمع‌آوری روزانه =======================
Future<void> collect(void Function(String) log) async {
  final day = isoDate(DateTime.now());
  try {
    final rate = await fetchTodayDollar();
    if (rate != null) {
      await saveDollar(day, rate, 'tgju');
      log('دلار امروز: ${fmt(rate)} تومان');
    } else {
      log('نرخ دلار دریافت نشد؛ آن را دستی وارد کنید');
    }
  } catch (e) {
    log('خطای دریافت دلار؛ آن را دستی وارد کنید');
  }

  final sources = {'باما': fetchBama, 'دیوار': fetchDivar};
  for (final car in cars) {
    final all = <int>[];
    for (final e in sources.entries) {
      List<Listing> ls;
      try {
        ls = await e.value(car);
      } catch (_) {
        ls = [];
        log('${e.key} / ${car.name}: خطا در دریافت');
      }
      final urls = <String>{};
      final prices = <int>[];
      for (final l in ls) {
        final pr = l.price;
        if (pr == null || pr < car.minPrice || pr > car.maxPrice) continue;
        if (!matchesCar(l.title, car) || !isZeroKm(l.title, l.mileage)) continue;
        if (!urls.add(l.url)) continue;
        prices.add(pr);
        await saveListing(day, car.id, e.key, l.title, pr, l.url);
      }
      if (prices.isNotEmpty) {
        await saveDailyPrice(day, car.id, e.key, robustMedian(prices)!, prices.length);
      }
      all.addAll(prices);
      log('${car.name} | ${e.key}: ${prices.length} آگهی معتبر');
    }
    if (all.isNotEmpty) {
      await saveDailyPrice(day, car.id, 'all', robustMedian(all)!, all.length);
    }
  }
}

// ======================= محاسبه =======================
class Result {
  final CarConfig car;
  final String baseDate;
  final int p0, d0, p1, d1;
  Result(this.car, this.baseDate, this.p0, this.d0, this.p1, this.d1);
  double get usd => p0 / d0; // قیمت دلاری در تاریخ مبنا
  double get adjusted => usd * d1; // قیمت تعدیل‌شده با دلار امروز
  double get pct => (adjusted - p1) / p1 * 100; // درصد اختلاف
}

Future<Result?> compareCar(CarConfig car, String base, String today) async {
  final b = await _carPrice(car.id, base);
  final n = await _carPrice(car.id, today);
  if (b == null || n == null) return null;
  final ub = await _dollar(b['date'] as String);
  final un = await _dollar(n['date'] as String);
  if (ub == null || un == null) return null;
  return Result(car, b['date'] as String, b['median_price'] as int, ub['rate'] as int,
      n['median_price'] as int, un['rate'] as int);
}

        'form_data': {
