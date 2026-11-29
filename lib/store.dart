import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

const kAccHex = [
  0xFFF2B705, 0xFFE8590C, 0xFF1C7ED6, 0xFF2F9E44,
  0xFF7048E8, 0xFFD6336C, 0xFF0CA678, 0xFF495057
];
// Palette used for operation colors, price color and category colors.
const kOpHex = [
  0xFF1C7ED6, 0xFFE03131, 0xFF2F9E44, 0xFFF08C00, 0xFF7048E8, 0xFF0CA678,
  0xFFD6336C, 0xFF495057, 0xFFF2B705, 0xFFE8590C, 0xFF1098AD, 0xFF862E9C
];

String fm(num n) => '${NumberFormat('#,##0').format(n.round())} ${store.cur}';
String fd(int ms) => DateFormat('yyyy/MM/dd HH:mm').format(DateTime.fromMillisecondsSinceEpoch(ms));
int nowMs() => DateTime.now().millisecondsSinceEpoch;
double _d(dynamic v) => (v ?? 0).toDouble();
int _i(dynamic v) => (v ?? 0).toInt();

// ------------------------------------------------------------ fuzzy search
/// Normalizes Arabic letters so that أ/إ/آ, ى/ي, ة/ه and diacritics do not matter.
String nrm(String s) {
  var t = s.toLowerCase();
  t = t.replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '');
  t = t
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي');
  t = t.replaceAllMapped(RegExp('[٠-٩]'), (m) => '٠١٢٣٤٥٦٧٨٩'.indexOf(m[0]!).toString());
  return t.trim();
}

String norm(String s) => nrm(s);

int lev(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 0; i < a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i + 1;
    for (var j = 0; j < b.length; j++) {
      final cost = a[i] == b[j] ? 0 : 1;
      cur[j + 1] = min(min(cur[j] + 1, prev[j + 1] + 1), prev[j] + cost);
    }
    prev = cur;
  }
  return prev[b.length];
}

/// True when [q] appears inside [text] (even one letter) or resembles one of its words.
bool fuzzy(String text, String q) {
  final s = nrm(q);
  if (s.isEmpty) return true;
  final t = nrm(text);
  if (t.contains(s)) return true;
  final tw = t.split(RegExp(r'\s+'));
  for (final w in s.split(RegExp(r'\s+'))) {
    var ok = false;
    for (final x in tw) {
      if (x.contains(w) || (x.length >= 3 && w.contains(x))) {
        ok = true;
        break;
      }
      final tol = w.length >= 7 ? 2 : (w.length >= 4 ? 1 : 0);
      if (tol > 0) {
        if (lev(x, w) <= tol) {
          ok = true;
          break;
        }
        if (x.length > w.length && lev(x.substring(0, w.length), w) <= tol) {
          ok = true;
          break;
        }
      }
    }
    if (!ok) return false;
  }
  return true;
}

/// Filters by [fuzzy] and puts the closest matches first.
List<T> rankBy<T>(List<T> l, String q, String Function(T) key) {
  if (q.trim().isEmpty) return l;
  final s = nrm(q);
  final r = <MapEntry<int, T>>[];
  for (final x in l) {
    final k = key(x);
    if (!fuzzy(k, q)) continue;
    final t = nrm(k);
    r.add(MapEntry(t.startsWith(s) ? 0 : (t.contains(s) ? 1 : 2), x));
  }
  r.sort((a, b) => a.key.compareTo(b.key));
  return r.map((e) => e.value).toList();
}

// ------------------------------------------------------------ images
final _imgCache = <String, Uint8List>{};
Uint8List imgBytes(String s) => _imgCache.putIfAbsent(s, () => base64Decode(s));

final _sigCache = <String, List<double>>{};

/// A tiny 12x12 RGB signature used to compare photos.
Future<List<double>?> imgSigBytes(Uint8List b) async {
  try {
    final codec = await ui.instantiateImageCodec(b, targetWidth: 12, targetHeight: 12);
    final fr = await codec.getNextFrame();
    final bd = await fr.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return null;
    final v = <double>[];
    for (var i = 0; i < 144; i++) {
      v.add(bd.getUint8(i * 4) / 255);
      v.add(bd.getUint8(i * 4 + 1) / 255);
      v.add(bd.getUint8(i * 4 + 2) / 255);
    }
    return v;
  } catch (_) {
    return null;
  }
}

Future<List<double>?> imgSig(String b64) async {
  final c = _sigCache[b64];
  if (c != null) return c;
  final s = await imgSigBytes(imgBytes(b64));
  if (s != null) _sigCache[b64] = s;
  return s;
}

/// 0..1 similarity: structure (60%) + average color (40%).
double imgSim(List<double> a, List<double> b) {
  final n = a.length ~/ 3;
  double gray(List<double> v, int i) => .299 * v[i * 3] + .587 * v[i * 3 + 1] + .114 * v[i * 3 + 2];
  double ma = 0, mb = 0;
  for (var i = 0; i < n; i++) {
    ma += gray(a, i);
    mb += gray(b, i);
  }
  ma /= n;
  mb /= n;
  double cov = 0, da = 0, db = 0;
  for (var i = 0; i < n; i++) {
    final x = gray(a, i) - ma, y = gray(b, i) - mb;
    cov += x * y;
    da += x * x;
    db += y * y;
  }
  final corr = (da == 0 || db == 0) ? 0.0 : cov / sqrt(da * db);
  final ca = [0.0, 0.0, 0.0], cb = [0.0, 0.0, 0.0];
  for (var i = 0; i < n; i++) {
    for (var k = 0; k < 3; k++) {
      ca[k] += a[i * 3 + k] / n;
      cb[k] += b[i * 3 + k] / n;
    }
  }
  final dist = sqrt(((ca[0] - cb[0]) * (ca[0] - cb[0]) +
          (ca[1] - cb[1]) * (ca[1] - cb[1]) +
          (ca[2] - cb[2]) * (ca[2] - cb[2])) /
      3);
  return (((corr + 1) / 2) * .6 + (1 - dist) * .4).clamp(0.0, 1.0).toDouble();
}

// ------------------------------------------------------------ models
class Cat {
  String name;
  int color;
  Cat(this.name, this.color);
  Map<String, dynamic> toJson() => {'name': name, 'color': color};
  factory Cat.fromJson(Map<String, dynamic> j) =>
      Cat((j['name'] ?? '').toString(), j['color'] == null ? 0xFF868E96 : _i(j['color']));
}

List<Cat> _defaultCats() =>
    [Cat('كهربائيات', 0xFFF2A900), Cat('إنشائيات', 0xFFE8590C), Cat('أخرى', 0xFF868E96)];

class Product {
  int id, qty;
  String name, cat, img;
  double price, cost;
  Product(
      {required this.id,
      required this.name,
      this.cat = '',
      required this.price,
      this.cost = 0,
      required this.qty,
      this.img = ''});
  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'cat': cat, 'price': price, 'cost': cost, 'qty': qty, 'img': img};
  factory Product.fromJson(Map<String, dynamic> j) => Product(
      id: _i(j['id']),
      name: j['name'],
      cat: (j['cat'] ?? '').toString(),
      price: _d(j['price']),
      cost: _d(j['cost']),
      qty: _i(j['qty']),
      img: (j['img'] ?? '').toString());
}

class CartLine {
  Product p;
  int qty;
  CartLine(this.p, this.qty);
}

class Sale {
  int no, date;
  String cust, kind;
  double disc, total, paid;
  List<Map<String, dynamic>> items;
  Sale(
      {required this.no,
      required this.date,
      required this.cust,
      required this.kind,
      required this.disc,
      required this.total,
      required this.paid,
      required this.items});
  Map<String, dynamic> toJson() => {
        'no': no,
        'date': date,
        'cust': cust,
        'kind': kind,
        'disc': disc,
        'total': total,
        'paid': paid,
        'items': items
      };
  factory Sale.fromJson(Map<String, dynamic> j) => Sale(
      no: _i(j['no']),
      date: _i(j['date']),
      cust: (j['cust'] ?? '').toString(),
      kind: (j['kind'] ?? 'sale').toString(),
      disc: _d(j['disc']),
      total: _d(j['total']),
      paid: _d(j['paid']),
      items: ((j['items'] ?? []) as List).map((e) => Map<String, dynamic>.from(e)).toList());
  String text() {
    final b = StringBuffer('${store.shop}\n');
    if (store.shopPhone.isNotEmpty) b.writeln(store.shopPhone);
    b.writeln('${kind == 'rent' ? 'إيجار' : 'فاتورة'} رقم $no\n${fd(date)}');
    if (cust.isNotEmpty) b.writeln('العميل: $cust');
    b.writeln('------------------');
    for (final i in items) {
      b.writeln('${i['name']}\n   ${i['qty']} × ${fm(_d(i['price']))} = ${fm(_d(i['qty']) * _d(i['price']))}');
    }
    b.writeln('------------------');
    if (disc > 0) b.writeln('الخصم: ${fm(disc)}');
    b.write('الإجمالي: ${fm(total)}');
    if (total - paid > 0) {
      b.write('\nالمدفوع: ${fm(paid)}\nالمتبقي (دين): ${fm(total - paid)}');
    }
    if (store.footer.isNotEmpty) b.write('\n${store.footer}');
    return b.toString();
  }
}

class LEntry {
  int d;
  String t, note;
  double amt;
  LEntry(this.d, this.t, this.amt, this.note);
  Map<String, dynamic> toJson() => {'d': d, 't': t, 'amt': amt, 'note': note};
  factory LEntry.fromJson(Map<String, dynamic> j) =>
      LEntry(_i(j['d']), (j['t'] ?? 'debt').toString(), _d(j['amt']), (j['note'] ?? '').toString());
}

class RItem {
  int id, qty;
  String name;
  double rate;
  RItem({required this.id, required this.name, required this.rate, required this.qty});
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'rate': rate, 'qty': qty};
  factory RItem.fromJson(Map<String, dynamic> j) =>
      RItem(id: _i(j['id']), name: j['name'], rate: _d(j['rate']), qty: _i(j['qty']));
}

class Rental {
  int id, item, qty, start, days;
  int? ret;
  String name, cust, phone, note;
  double rate, total;
  bool? cash;
  Rental(
      {required this.id,
      required this.item,
      required this.name,
      required this.rate,
      required this.qty,
      required this.cust,
      this.phone = '',
      this.note = '',
      required this.start,
      this.ret,
      this.total = 0,
      this.days = 0,
      this.cash});
  int daysNow() => max(store.minDays, (((ret ?? nowMs()) - start) / 86400000).ceil());
  Map<String, dynamic> toJson() => {
        'id': id,
        'item': item,
        'name': name,
        'rate': rate,
        'qty': qty,
        'cust': cust,
        'phone': phone,
        'note': note,
        'start': start,
        'ret': ret,
        'total': total,
        'days': days,
        'cash': cash
      };
  factory Rental.fromJson(Map<String, dynamic> j) => Rental(
      id: _i(j['id']),
      item: _i(j['item']),
      name: j['name'],
      rate: _d(j['rate']),
      qty: _i(j['qty']),
      cust: (j['cust'] ?? '').toString(),
      phone: (j['phone'] ?? '').toString(),
      note: (j['note'] ?? '').toString(),
      start: _i(j['start']),
      ret: j['ret'] == null ? null : _i(j['ret']),
      total: _d(j['total']),
      days: _i(j['days']),
      cash: j['cash'] as bool?);
}

class Store extends ChangeNotifier {
  // ---- settings ----
  String shop = 'محل الكهربائيات والإنشائيات',
      shopPhone = '',
      shopAddr = '',
      footer = 'شكرًا لتعاملكم معنا',
      cur = 'د.ع',
      theme = 'auto',
      priceMode = 'fixed', // fixed | cat
      tnSell = 'بيع',
      tnStock = 'المخزون',
      tnDebt = 'الديون',
      tnRent = 'الإيجار',
      tnRep = 'التقارير';
  int acc = 0, rad = 1, newCol = 0, recvCol = 1, priceCol = 2, low = 5, minDays = 1;
  int bkEvery = 7, bkKeep = 7, lastBk = 0, lastDrive = 0, no = 1000;
  double fs = 16;
  bool showStock = true,
      showDebt = true,
      showRent = true,
      showQuick = true,
      showImgs = true,
      qDebt = true,
      qRent = true,
      qStock = true,
      qSell = false,
      defCredit = false,
      autoInvoice = true,
      autoLocal = false,
      driveRemind = false,
      gsAuto = false;
  String gsUrl = '', gsKey = '', gsErr = '';
  int lastGs = 0;
  Timer? _gsT;
  Future<void> Function()? onAutoSync;

  // ---- data ----
  List<Cat> cats = _defaultCats();
  List<Product> prods = [];
  List<RItem> ritems = [];
  List<Rental> rentals = [];
  List<Sale> sales = [];
  Map<String, List<LEntry>> debts = {};
  Map<String, Map<String, String>> cinfo = {};

  // current cart (not saved)
  List<CartLine> cart = [];
  double disc = 0, paid = 0;
  bool credit = false;
  String cust = '';
  Sale? lastSale;

  late Directory _dir;
  late File _f;

  void touch() => notifyListeners();
  void upd(VoidCallback f) {
    f();
    save();
  }

  Future<void> init() async {
    _dir = await getApplicationDocumentsDirectory();
    _f = File('${_dir.path}/shop.json');
    if (await _f.exists()) {
      try {
        load(jsonDecode(await _f.readAsString()));
        return;
      } catch (_) {}
    }
    seed();
    lastDrive = nowMs();
  }

  void seed() {
    cats = _defaultCats();
    prods = [
      Product(id: 1, name: 'سلك نحاس 2.5 ملم (لفة 100م)', cat: 'كهربائيات', price: 70000, cost: 60000, qty: 20),
      Product(id: 2, name: 'مفتاح إضاءة مفرد', cat: 'كهربائيات', price: 1500, cost: 1000, qty: 100),
      Product(id: 3, name: 'لمبة LED 12 واط', cat: 'كهربائيات', price: 2500, cost: 1700, qty: 80),
      Product(id: 4, name: 'قاطع كهرباء 32 أمبير', cat: 'كهربائيات', price: 7500, cost: 5500, qty: 30),
      Product(id: 5, name: 'أسمنت (كيس 50 كغم)', cat: 'إنشائيات', price: 6500, cost: 5800, qty: 60),
      Product(id: 6, name: 'حديد تسليح 12 ملم (طن)', cat: 'إنشائيات', price: 900000, cost: 840000, qty: 3),
      Product(id: 7, name: 'دهان بلاستك 18 لتر', cat: 'إنشائيات', price: 45000, cost: 36000, qty: 12),
      Product(id: 8, name: 'أنبوب PVC 4 إنش', cat: 'إنشائيات', price: 12000, cost: 9000, qty: 40),
    ];
    ritems = [
      RItem(id: 1, name: 'سقالة حديد', rate: 2000, qty: 30),
      RItem(id: 2, name: 'خلاطة كونكريت', rate: 15000, qty: 3),
      RItem(id: 3, name: 'مثقاب هدم', rate: 10000, qty: 4),
      RItem(id: 4, name: 'سلم المنيوم', rate: 5000, qty: 6),
    ];
    rentals = [];
    sales = [];
    debts = {};
    cinfo = {};
    no = 1000;
  }

  // The JSON format is shared with the web version, so backups are interchangeable.
  void load(Map j) {
    final s = (j['set'] ?? {}) as Map;
    String S(String k, String d) => s[k] == null ? d : s[k].toString();
    int I(String k, int d) => s[k] == null ? d : _i(s[k]);
    bool B(String k, bool d) => s[k] == null ? d : s[k] == true;
    shop = S('shop', shop);
    shopPhone = S('shopPhone', '');
    shopAddr = S('shopAddr', '');
    footer = S('footer', 'شكرًا لتعاملكم معنا');
    cur = S('cur', 'د.ع');
    theme = S('theme', 'auto');
    priceMode = S('priceMode', 'fixed');
    tnSell = S('tnSell', 'بيع');
    tnStock = S('tnStock', 'المخزون');
    tnDebt = S('tnDebt', 'الديون');
    tnRent = S('tnRent', 'الإيجار');
    tnRep = S('tnRep', 'التقارير');
    acc = I('acc', 0).clamp(0, kAccHex.length - 1).toInt();
    rad = I('rad', 1).clamp(0, 2).toInt();
    newCol = I('newCol', 0).clamp(0, kOpHex.length - 1).toInt();
    recvCol = I('recvCol', 1).clamp(0, kOpHex.length - 1).toInt();
    priceCol = I('priceCol', 2).clamp(0, kOpHex.length - 1).toInt();
    low = I('low', 5);
    minDays = I('minDays', 1);
    bkEvery = I('bkEvery', 7);
    bkKeep = I('bkKeep', 7);
    lastBk = I('lastBk', 0);
    lastDrive = I('lastDrive', 0);
    if (lastDrive == 0) lastDrive = nowMs();
    fs = s['fs'] == null ? 16 : _d(s['fs']);
    showStock = B('showStock', true);
    showDebt = B('showDebt', true);
    showRent = B('showRent', true);
    showQuick = B('showQuick', true);
    showImgs = B('showImgs', true);
    qDebt = B('qDebt', true);
    qRent = B('qRent', true);
    qStock = B('qStock', true);
    qSell = B('qSell', false);
    defCredit = B('defCredit', false);
    autoInvoice = B('autoInvoice', true);
    final oldMode = S('bkMode', 'manual');
    autoLocal = B('autoLocal', oldMode == 'auto');
    driveRemind = B('driveRemind', oldMode != 'manual');
    gsAuto = B('gsAuto', false);
    gsUrl = S('gsUrl', gsUrl);
    gsKey = S('gsKey', gsKey);
    lastGs = I('lastGs', 0);
    credit = defCredit;
    no = j['no'] == null ? 1000 : _i(j['no']);
    List<Map<String, dynamic>> L(dynamic v) =>
        ((v ?? []) as List).map((e) => Map<String, dynamic>.from(e)).toList();
    prods = L(j['prods']).map(Product.fromJson).toList();
    cats = L(j['cats']).map(Cat.fromJson).toList();
    if (cats.isEmpty) cats = _defaultCats();
    for (final p in prods) {
      if (p.cat.isNotEmpty && !cats.any((c) => c.name == p.cat)) cats.add(Cat(p.cat, 0xFF868E96));
    }
    ritems = L(j['ritems']).map(RItem.fromJson).toList();
    rentals = L(j['rentals']).map(Rental.fromJson).toList();
    sales = L(j['sales']).map(Sale.fromJson).toList();
    debts = {};
    ((j['debts'] ?? {}) as Map).forEach((k, v) {
      debts[k.toString()] = L(v).map(LEntry.fromJson).toList();
    });
    cinfo = {};
    ((j['cinfo'] ?? {}) as Map).forEach((k, v) {
      cinfo[k.toString()] = {
        'phone': ((v as Map)['phone'] ?? '').toString(),
        'img': (v['img'] ?? '').toString()
      }..removeWhere((_, x) => x.isEmpty);
    });
  }

  Map<String, dynamic> toJson() => {
        'set': {
          'shop': shop,
          'shopPhone': shopPhone,
          'shopAddr': shopAddr,
          'footer': footer,
          'cur': cur,
          'theme': theme,
          'priceMode': priceMode,
          'tnSell': tnSell,
          'tnStock': tnStock,
          'tnDebt': tnDebt,
          'tnRent': tnRent,
          'tnRep': tnRep,
          'acc': acc,
          'rad': rad,
          'newCol': newCol,
          'recvCol': recvCol,
          'priceCol': priceCol,
          'low': low,
          'minDays': minDays,
          'bkEvery': bkEvery,
          'bkKeep': bkKeep,
          'lastBk': lastBk,
          'lastDrive': lastDrive,
          'fs': fs,
          'showStock': showStock,
          'showDebt': showDebt,
          'showRent': showRent,
          'showQuick': showQuick,
          'showImgs': showImgs,
          'qDebt': qDebt,
          'qRent': qRent,
          'qStock': qStock,
          'qSell': qSell,
          'defCredit': defCredit,
          'autoInvoice': autoInvoice,
          'autoLocal': autoLocal,
          'driveRemind': driveRemind,
          'gsAuto': gsAuto,
          'gsUrl': gsUrl,
          'gsKey': gsKey,
          'lastGs': lastGs,
        },
        'no': no,
        'cats': cats.map((e) => e.toJson()).toList(),
        'prods': prods.map((e) => e.toJson()).toList(),
        'ritems': ritems.map((e) => e.toJson()).toList(),
        'rentals': rentals.map((e) => e.toJson()).toList(),
        'sales': sales.map((e) => e.toJson()).toList(),
        'debts': debts.map((k, v) => MapEntry(k, v.map((e) => e.toJson()).toList())),
        'cinfo': cinfo,
      };

  String exportJson() => jsonEncode(toJson());

  void importJson(String s) {
    final j = jsonDecode(s);
    if (j is! Map || j['prods'] == null || j['set'] == null) throw const FormatException();
    load(j);
    save();
  }

  /// Adds what is missing from [s] without touching what already exists here.
  void mergeJson(String s) {
    final j = jsonDecode(s);
    if (j is! Map || j['prods'] == null || j['set'] == null) throw const FormatException();
    final o = Store()..load(j);
    final pids = prods.map((e) => e.id).toSet();
    for (final p in o.prods) {
      if (!pids.contains(p.id)) prods.add(p);
    }
    final rids = ritems.map((e) => e.id).toSet();
    for (final r in o.ritems) {
      if (!rids.contains(r.id)) ritems.add(r);
    }
    final rent = rentals.map((e) => e.id).toSet();
    for (final r in o.rentals) {
      if (!rent.contains(r.id)) rentals.add(r);
    }
    final sk = sales.map((e) => '${e.no}-${e.date}').toSet();
    for (final x in o.sales) {
      if (!sk.contains('${x.no}-${x.date}')) sales.add(x);
    }
    o.debts.forEach((name, list) {
      final mine = (debts[name] ??= []);
      for (final e in list) {
        if (!mine.any((m) => m.d == e.d && m.t == e.t && m.amt == e.amt)) mine.add(e);
      }
      mine.sort((a, b) => a.d.compareTo(b.d));
    });
    o.cinfo.forEach((name, m) {
      final t = cinfo.putIfAbsent(name, () => <String, String>{});
      m.forEach((k, v) => t.putIfAbsent(k, () => v));
    });
    for (final c in o.cats) {
      if (!cats.any((x) => x.name == c.name)) cats.add(c);
    }
    no = max(no, o.no);
    save();
  }

  /// Compact text for QR transfer: no photos, gzip + base64.
  String exportCompact() {
    final j = toJson();
    for (final p in (j['prods'] as List)) {
      (p as Map)['img'] = '';
    }
    j['cinfo'] = cinfo.map((k, v) => MapEntry(k, {'phone': v['phone'] ?? ''}));
    return base64Encode(gzip.encode(utf8.encode(jsonEncode(j))));
  }

  void importCompact(String b64, {required bool merge}) {
    final s = utf8.decode(gzip.decode(base64Decode(b64)));
    if (merge) {
      mergeJson(s);
    } else {
      importJson(s);
    }
  }

  void wipe() {
    seed();
    save();
  }

  void _persist() {
    _f.writeAsString(jsonEncode(toJson()));
    notifyListeners();
  }

  void save() {
    _persist();
    if (gsAuto && gsUrl.trim().isNotEmpty) {
      _gsT?.cancel();
      _gsT = Timer(const Duration(seconds: 30), () => onAutoSync?.call());
    }
  }

  /// A confirmed upload to Drive.
  void markGs() {
    lastGs = nowMs();
    lastDrive = lastGs;
    gsErr = '';
    _persist();
  }

  void setGsErr(String e) {
    gsErr = e;
    notifyListeners();
  }

  // ---------- backups ----------
  Directory get _bdir => Directory('${_dir.path}/backups');

  Future<List<File>> backups() async {
    if (!await _bdir.exists()) return [];
    final l = _bdir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList();
    l.sort((a, b) => b.path.compareTo(a.path));
    return l;
  }

  Future<void> localBackup() async {
    await _bdir.create(recursive: true);
    final f = File('${_bdir.path}/auto-${DateFormat('yyyyMMdd-HHmm').format(DateTime.now())}.json');
    await f.writeAsString(exportJson());
    final l = await backups();
    for (final o in l.skip(max(1, bkKeep))) {
      try {
        await o.delete();
      } catch (_) {}
    }
    lastBk = nowMs();
    save();
  }

  Future<void> autoBackupIfDue() async {
    if (!autoLocal) return;
    if (nowMs() - lastBk > bkEvery * 86400000) await localBackup();
  }

  bool get driveDue => driveRemind && nowMs() - lastDrive > bkEvery * 86400000;

  void markDrive() {
    lastDrive = nowMs();
    _persist();
  }

  // ---------- categories ----------
  Cat? catOf(String name) {
    for (final c in cats) {
      if (c.name == name) return c;
    }
    return null;
  }

  void renameCat(Cat c, String n) {
    n = n.trim();
    if (n.isEmpty || n == c.name) return;
    for (final p in prods) {
      if (p.cat == c.name) p.cat = n;
    }
    c.name = n;
    save();
  }

  void deleteCat(Cat c) {
    for (final p in prods) {
      if (p.cat == c.name) p.cat = '';
    }
    cats.remove(c);
    save();
  }

  // ---------- customers & debts ----------
  List<String> get customers {
    final s = <String>{...debts.keys, ...cinfo.keys, ...rentals.map((r) => r.cust)};
    s.removeWhere((e) => e.trim().isEmpty);
    return s.toList()..sort();
  }

  double bal(String n) =>
      (debts[n] ?? []).fold(0.0, (a, e) => a + (e.t == 'debt' ? e.amt : -e.amt));
  void addL(String n, String t, double amt, String note, [int? when]) {
    (debts[n] ??= []).add(LEntry(when ?? nowMs(), t, amt, note));
  }

  double get totalDebtAdded => debts.values
      .fold(0.0, (a, l) => a + l.where((e) => e.t == 'debt').fold(0.0, (b, e) => b + e.amt));
  double get totalReceived => debts.values
      .fold(0.0, (a, l) => a + l.where((e) => e.t != 'debt').fold(0.0, (b, e) => b + e.amt));
  double get totalRemaining => debts.keys.fold(0.0, (a, n) => a + (bal(n) > 0 ? bal(n) : 0));
  int get debtorsCount => debts.keys.where((n) => bal(n) > 0).length;

  int get activeRentersCount =>
      rentals.where((r) => r.ret == null).map((r) => r.cust).toSet().length;
  int get allRentersCount => rentals.map((r) => r.cust).toSet().length;

  String phoneOf(String n) => cinfo[n]?['phone'] ?? '';
  String imgOf(String n) => cinfo[n]?['img'] ?? '';
  void setInfo(String n, String phone, String img) {
    final m = cinfo.putIfAbsent(n, () => <String, String>{});
    if (phone.isNotEmpty) m['phone'] = phone;
    if (img.isNotEmpty) m['img'] = img;
  }

  /// Renames a customer everywhere: debts, contact info, rentals and invoices.
  void renameCustomer(String old, String neu) {
    neu = neu.trim();
    if (neu.isEmpty || neu == old) return;
    if (debts.containsKey(old)) {
      (debts[neu] ??= []).addAll(debts[old]!);
      debts[neu]!.sort((a, b) => a.d.compareTo(b.d));
      debts.remove(old);
    }
    if (cinfo.containsKey(old)) {
      final m = cinfo.remove(old)!;
      final t = cinfo.putIfAbsent(neu, () => <String, String>{});
      m.forEach((k, v) => t.putIfAbsent(k, () => v));
    }
    for (final r in rentals) {
      if (r.cust == old) r.cust = neu;
    }
    for (final s in sales) {
      if (s.cust == old) s.cust = neu;
    }
    save();
  }

  // ---------- cart ----------
  double get cartTotal => cart.fold(0.0, (a, c) => a + c.p.price * c.qty);
  double get net => cartTotal - min(disc, cartTotal);

  String? addToCart(Product p) {
    final i = cart.indexWhere((c) => c.p.id == p.id);
    final cur = i < 0 ? 0 : cart[i].qty;
    if (cur + 1 > p.qty) return 'الكمية المتوفرة غير كافية';
    if (i < 0) {
      cart.add(CartLine(p, 1));
    } else {
      cart[i].qty++;
    }
    touch();
    return null;
  }

  String? change(CartLine c, int d) {
    if (d > 0 && c.qty + 1 > c.p.qty) return 'الكمية المتوفرة غير كافية';
    c.qty += d;
    if (c.qty <= 0) cart.remove(c);
    touch();
    return null;
  }

  String? checkout() {
    final c = cust.trim();
    if (credit && c.isEmpty) return 'اكتب اسم العميل للبيع الآجل';
    final t = cartTotal, d = min(disc, t), n = t - d;
    final p = credit ? min(paid, n) : n;
    no++;
    final s = Sale(
        no: no,
        date: nowMs(),
        cust: c,
        kind: 'sale',
        disc: d,
        total: n,
        paid: p,
        items: cart
            .map((l) => {'name': l.p.name, 'price': l.p.price, 'cost': l.p.cost, 'qty': l.qty})
            .toList());
    for (final l in cart) {
      l.p.qty -= l.qty;
    }
    if (n - p > 0) addL(c, 'debt', n - p, 'فاتورة $no');
    sales.add(s);
    lastSale = s;
    cart = [];
    disc = 0;
    paid = 0;
    credit = defCredit;
    cust = '';
    save();
    return null;
  }

  // ---------- rentals ----------
  int avail(RItem r) =>
      r.qty - rentals.where((x) => x.ret == null && x.item == r.id).fold(0, (a, x) => a + x.qty);

  String? addRental(RItem r, int q, String c, String phone, String note, String img, [int? when]) {
    if (c.isEmpty || q <= 0) return 'أكمل البيانات';
    if (q > avail(r)) return 'العدد المتاح أقل';
    final ph = phone.isNotEmpty ? phone : phoneOf(c);
    setInfo(c, ph, img);
    rentals.add(Rental(
        id: nowMs(),
        item: r.id,
        name: r.name,
        rate: r.rate,
        qty: q,
        cust: c,
        phone: ph,
        note: note,
        start: when ?? nowMs()));
    save();
    return null;
  }

  Sale returnRental(Rental r, bool cash) {
    final n = r.daysNow(), t = n * r.rate * r.qty;
    r.ret = nowMs();
    r.total = t;
    r.days = n;
    r.cash = cash;
    no++;
    final s = Sale(
        no: no,
        date: nowMs(),
        cust: r.cust,
        kind: 'rent',
        disc: 0,
        total: t,
        paid: cash ? t : 0,
        items: [
          {'name': 'إيجار ${r.name} × ${r.qty} ($n يوم)', 'price': t, 'cost': 0.0, 'qty': 1}
        ]);
    if (!cash) addL(r.cust, 'debt', t, 'إيجار ${r.name}');
    sales.add(s);
    save();
    return s;
  }
}

final store = Store();
