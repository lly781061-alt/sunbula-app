
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'drive.dart';
import 'export.dart';
import 'qr.dart';
import 'search.dart';
import 'store.dart';

const kInk = Color(0xFF1F2A30);
const kAll = 'الكل';
final navKey = GlobalKey<NavigatorState>();
bool _bannerHidden = false;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await store.init();
  store.onAutoSync = () async {
    final e = await driveUpload();
    if (e != null) store.setGsErr(e);
  };
  await store.autoBackupIfDue();
  runApp(const ShopApp());
}

// ---------------------------------------------------------------- theme
double rad() => const [8.0, 14.0, 22.0][store.rad];
Color opNew() => Color(kOpHex[store.newCol]); // new operation: new debt / new rental
Color opRecv() => Color(kOpHex[store.recvCol]); // receipt: debt payment / rental return
Color shadeHex(int v, double f) => Color.fromARGB(
    255, (((v >> 16) & 255) * f).round(), (((v >> 8) & 255) * f).round(), ((v & 255) * f).round());

Color catColor(String name) {
  final c = store.catOf(name);
  return c == null ? const Color(0xFF868E96) : Color(c.color);
}

Color priceColor(Product p) => store.priceMode == 'cat' && p.cat.isNotEmpty
    ? catColor(p.cat)
    : Color(kOpHex[store.priceCol]);

ThemeData _theme(Brightness b) {
  final acc = Color(kAccHex[store.acc]);
  final onAcc = acc.computeLuminance() > 0.5 ? kInk : Colors.white;
  final dark = b == Brightness.dark;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(rad()));
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: acc, brightness: b)
        .copyWith(primary: acc, onPrimary: onAcc),
    scaffoldBackgroundColor: dark ? const Color(0xFF12171B) : const Color(0xFFF3F5F7),
    appBarTheme: const AppBarTheme(backgroundColor: kInk, foregroundColor: Colors.white),
    navigationBarTheme: NavigationBarThemeData(indicatorColor: acc.withAlpha(70)),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            shape: shape, padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: shape)),
  );
}

class ShopApp extends StatelessWidget {
  const ShopApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (_, __) => MaterialApp(
          navigatorKey: navKey,
          title: 'نظام مبيعات المحل',
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          themeMode: store.theme == 'light'
              ? ThemeMode.light
              : store.theme == 'dark'
                  ? ThemeMode.dark
                  : ThemeMode.system,
          builder: (c, w) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(store.fs / 16)),
              child: w!),
          home: const Home(),
        ),
      );
}

// ---------------------------------------------------------------- helpers
class Live extends StatelessWidget {
  final WidgetBuilder b;
  const Live(this.b, {super.key});
  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: store, builder: (ctx, _) => b(ctx));
}

void toast(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<bool> confirmDlg(BuildContext c, String t) async =>
    await showDialog<bool>(
        context: c,
        builder: (ctx) => AlertDialog(title: Text(t), actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد')),
            ])) ??
    false;

Widget tf(TextEditingController c, String l,
        {bool isNum = false,
        bool tel = false,
        int lines = 1,
        bool autofocus = false,
        ValueChanged<String>? onChanged}) =>
    Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
            controller: c,
            onChanged: onChanged,
            maxLines: lines,
            autofocus: autofocus,
            keyboardType: tel
                ? TextInputType.phone
                : isNum
                    ? TextInputType.number
                    : TextInputType.text,
            decoration: InputDecoration(
                labelText: l,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(rad())))));

Widget searchBox(String hint, ValueChanged<String> on, {TextEditingController? c}) => TextField(
    controller: c,
    onChanged: on,
    decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(rad()))));

const _bold = TextStyle(fontWeight: FontWeight.w800);
const bold = _bold;

Widget thumb(String img, {double s = 46}) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: Image.memory(imgBytes(img), width: s, height: s, fit: BoxFit.cover, gaplessPlayback: true));

void viewImg(BuildContext c, String img) => showDialog(
    context: c,
    builder: (ctx) => Dialog(
        child: InteractiveViewer(child: Image.memory(imgBytes(img), fit: BoxFit.contain))));

Widget imgView(BuildContext c, String img) => GestureDetector(
    onTap: () => viewImg(c, img),
    child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: ClipRRect(
            borderRadius: BorderRadius.circular(rad()),
            child: Image.memory(imgBytes(img), height: 170, width: double.infinity, fit: BoxFit.contain))));

Future<void> callPhone(String p) => launchUrl(Uri.parse('tel:$p'));

class PhotoField extends StatefulWidget {
  final String label, initial;
  final ValueChanged<String> onChanged;
  const PhotoField({super.key, required this.label, required this.initial, required this.onChanged});
  @override
  State<PhotoField> createState() => _PhotoFieldState();
}

class _PhotoFieldState extends State<PhotoField> {
  late String img = widget.initial;
  Future<void> pick(ImageSource s) async {
    try {
      final x = await ImagePicker().pickImage(source: s, maxWidth: 800, imageQuality: 60);
      if (x == null) return;
      final b = await x.readAsBytes();
      setState(() => img = base64Encode(b));
      widget.onChanged(img);
    } catch (_) {
      if (mounted) toast(context, 'تعذر فتح الكاميرا أو المعرض');
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(
              child: OutlinedButton.icon(
                  onPressed: () => pick(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('كاميرا'))),
          const SizedBox(width: 8),
          Expanded(
              child: OutlinedButton.icon(
                  onPressed: () => pick(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('المعرض'))),
        ]),
        if (img.isNotEmpty) ...[
          imgView(context, img),
          TextButton(
              onPressed: () {
                setState(() => img = '');
                widget.onChanged('');
              },
              child: const Text('إزالة الصورة')),
        ],
      ]);
}

/// Rounded card with soft shadow and an optional colored stripe on the start side.
class Panel extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final Color? stripe;
  final EdgeInsets margin;
  const Panel(
      {super.key, required this.child, this.onTap, this.stripe, this.margin = const EdgeInsets.only(bottom: 10)});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final r = BorderRadius.circular(rad());
    return Padding(
        padding: margin,
        child: DecoratedBox(
            decoration: BoxDecoration(
                color: dark ? const Color(0xFF1C2328) : Colors.white,
                borderRadius: r,
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withAlpha(dark ? 64 : 18),
                      blurRadius: 10,
                      offset: const Offset(0, 3))
                ]),
            child: ClipRRect(
                borderRadius: r,
                child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                        onTap: onTap,
                        child: IntrinsicHeight(
                            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (stripe != null) Container(width: 5, color: stripe),
                          Expanded(child: Padding(padding: const EdgeInsets.all(12), child: child)),
                        ])))))));
  }
}

Widget itemRow({Widget? lead, required String title, Widget? sub, Widget? trail}) => Row(children: [
      if (lead != null) ...[lead, const SizedBox(width: 10)],
      Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        if (sub != null) sub,
      ])),
      if (trail != null) trail,
    ]);

Widget subText(String s, {Color? c}) =>
    Text(s, style: TextStyle(fontSize: 12.5, color: c ?? Colors.grey.shade600));

Widget dateTag(int ms, Color c, {String prefix = ''}) => Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.event, size: 14, color: c),
      const SizedBox(width: 3),
      Text('$prefix${fd(ms)}', style: TextStyle(fontSize: 12.5, color: c, fontWeight: FontWeight.w600)),
    ]);

Widget secTitle(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
    child: Text(t, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)));

Widget bigStat(IconData i, Color c, String t, String v) => Expanded(
    child: Panel(
        margin: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(color: c.withAlpha(36), shape: BoxShape.circle),
              child: Icon(i, color: c, size: 20)),
          const SizedBox(height: 8),
          Text(t, style: const TextStyle(fontSize: 12)),
          Text(v, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ])));

Widget prodAvatar(Product p) {
  if (p.img.isNotEmpty && store.showImgs) return thumb(p.img);
  final c = p.cat.isEmpty ? const Color(0xFF868E96) : catColor(p.cat);
  return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(color: c.withAlpha(40), borderRadius: BorderRadius.circular(10)),
      child: Icon(p.cat.isEmpty ? Icons.inventory_2 : Icons.sell, color: c));
}

Widget priceText(Product p, {double size = 15}) =>
    Text(fm(p.price), style: TextStyle(fontWeight: FontWeight.w800, fontSize: size, color: priceColor(p)));

Widget qtyText(Product p) => subText(
    p.qty <= 0 ? 'نفدت الكمية' : 'المتوفر: ${p.qty}${p.qty <= store.low ? ' (منخفض)' : ''}',
    c: p.qty <= 0
        ? Colors.red
        : p.qty <= store.low
            ? Colors.orange.shade800
            : Colors.green.shade700);

Future<int?> pickWhen(BuildContext c, int initMs) async {
  final init = DateTime.fromMillisecondsSinceEpoch(initMs);
  final d = await showDatePicker(
      context: c, initialDate: init, firstDate: DateTime(2000), lastDate: DateTime(2100));
  if (d == null || !c.mounted) return null;
  final t = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(init));
  final tt = t ?? TimeOfDay.fromDateTime(init);
  return DateTime(d.year, d.month, d.day, tt.hour, tt.minute).millisecondsSinceEpoch;
}

class DateField extends StatefulWidget {
  final String label;
  final int initial;
  final Color color;
  final ValueChanged<int> onChanged;
  const DateField(
      {super.key, required this.label, required this.initial, required this.color, required this.onChanged});
  @override
  State<DateField> createState() => _DateFieldState();
}

class _DateFieldState extends State<DateField> {
  late int ms = widget.initial;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
              onPressed: () async {
                final v = await pickWhen(context, ms);
                if (v != null) {
                  setState(() => ms = v);
                  widget.onChanged(v);
                }
              },
              icon: Icon(Icons.event, color: widget.color),
              label: Text('${widget.label}: ${fd(ms)}',
                  style: TextStyle(color: widget.color, fontWeight: FontWeight.w700)))));
}

/// Suggestions of existing customer names while typing (similar names included).
Widget suggChips(String q, ValueChanged<String> pick) {
  final s = q.trim();
  if (s.isEmpty) return const SizedBox.shrink();
  final exists = store.customers.contains(s);
  final l = rankBy(store.customers.where((n) => n != s).toList(), s, (n) => n).take(6).toList();
  if (!exists && l.isEmpty) return const SizedBox.shrink();
  return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(spacing: 6, runSpacing: 4, children: [
            if (exists)
              Chip(
                  avatar: const Icon(Icons.check_circle, color: Colors.green, size: 18),
                  label: const Text('اسم موجود سابقًا')),
            for (final n in l) ActionChip(label: Text(n), onPressed: () => pick(n)),
          ])));
}

void showInvoice(BuildContext c, Sale s) => showDialog(
    context: c,
    builder: (ctx) => AlertDialog(
          title: Text('${s.kind == 'rent' ? 'إيجار' : 'فاتورة'} ${s.no}'),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            SelectableText(s.text()),
            const SizedBox(height: 12),
            shareRow(ctx, () => saleDoc(s)),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
        ));

List<Product> filtered(String cat, String q) {
  final l = store.prods.where((p) => cat == kAll || p.cat == cat).toList();
  return rankBy(l, q, (p) => '${p.name} ${p.cat}');
}

class Filters extends StatelessWidget {
  final String cat;
  final ValueChanged<String> onCat;
  final ValueChanged<String> onQ;
  const Filters(this.cat, this.onCat, this.onQ, {super.key});
  @override
  Widget build(BuildContext context) {
    final names = <String>[kAll, ...store.cats.map((c) => c.name), if (store.prods.any((p) => p.cat.isEmpty)) ''];
    return Column(children: [
      searchBox('ابحث عن صنف (اسم أو قسم)', onQ),
      const SizedBox(height: 6),
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final c in names)
              Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                      avatar: (c == kAll || c.isEmpty)
                          ? null
                          : CircleAvatar(radius: 6, backgroundColor: catColor(c)),
                      label: Text(c.isEmpty ? 'بدون قسم' : c),
                      selected: cat == c,
                      onSelected: (_) => onCat(c))),
          ])),
    ]);
  }
}

// ---------------------------------------------------------------- backup helpers
Future<void> backupToDrive(BuildContext c) async {
  if (store.gsUrl.trim().isNotEmpty) {
    await driveUploadUI(c);
    return;
  }
  try {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/shop-backup-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.json');
    await f.writeAsString(store.exportJson());
    store.markDrive();
    await Share.shareXFiles([XFile(f.path)], text: 'نسخة احتياطية - ${store.shop}');
  } catch (_) {
    if (c.mounted) toast(c, 'تعذر إنشاء النسخة');
  }
}

Future<void> saveToPhone(BuildContext c) async {
  try {
    final bytes = Uint8List.fromList(utf8.encode(store.exportJson()));
    final name = 'shop-backup-${DateFormat('yyyy-MM-dd-HHmm').format(DateTime.now())}.json';
    final p = await FilePicker.platform
        .saveFile(dialogTitle: 'اختر مكان حفظ النسخة', fileName: name, bytes: bytes, type: FileType.any);
    if (c.mounted) toast(c, p == null ? 'تم الإلغاء' : 'تم حفظ النسخة على الهاتف');
  } catch (_) {
    if (c.mounted) toast(c, 'تعذر حفظ النسخة');
  }
}

/// Asks whether to merge into or replace the current data. Returns 'merge', 'replace' or null.
Future<String?> askRestoreMode(BuildContext c) => showDialog<String>(
    context: c,
    builder: (ctx) => AlertDialog(
          title: const Text('كيف تريد استعادة النسخة؟'),
          content: const Text(
              'الدمج يضيف ما هو غير موجود فقط ويحافظ على بياناتك الحالية. '
              'الاستبدال يحذف بيانات هذا الجهاز ويضع النسخة مكانها.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            OutlinedButton(onPressed: () => Navigator.pop(ctx, 'merge'), child: const Text('دمج')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'replace'), child: const Text('استبدال')),
          ],
        ));

Future<void> applyBackup(BuildContext c, String json) async {
  try {
    jsonDecode(json);
    final mode = await askRestoreMode(c);
    if (mode == null) return;
    if (mode == 'merge') {
      store.mergeJson(json);
    } else {
      store.importJson(json);
    }
    if (c.mounted) toast(c, 'تمت الاستعادة');
  } catch (_) {
    if (c.mounted) toast(c, 'الملف غير صالح');
  }
}

Future<void> restoreFromFile(BuildContext c) async {
  final r = await FilePicker.platform.pickFiles();
  if (r == null || r.files.single.path == null) return;
  try {
    final s = await File(r.files.single.path!).readAsString();
    if (!c.mounted) return;
    await applyBackup(c, s);
  } catch (_) {
    if (c.mounted) toast(c, 'الملف غير صالح');
  }
}

// ---------------------------------------------------------------- home
class _Tab {
  final String label;
  final IconData icon;
  final Widget Function() page;
  _Tab(this.label, this.icon, this.page);
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int tab = 0;
  String _sig = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.addListener(_shortcuts);
    _shortcuts();
    QuickActions().initialize(_onQuick);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(_shortcuts);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) store.autoBackupIfDue();
  }

  void _shortcuts() {
    final items = <ShortcutItem>[
      if (store.qDebt) ShortcutItem(type: 'debt', localizedTitle: 'تسجيل دين'),
      if (store.qRent) ShortcutItem(type: 'rent', localizedTitle: 'إيجار جديد'),
      if (store.qStock) ShortcutItem(type: 'stock', localizedTitle: 'إضافة صنف'),
      if (store.qSell) ShortcutItem(type: 'sell', localizedTitle: 'بيع جديد'),
    ];
    final sig = items.map((e) => e.type).join(',');
    if (sig == _sig) return;
    _sig = sig;
    try {
      QuickActions().setShortcutItems(items).catchError((_) {});
    } catch (_) {}
  }

  void _onQuick(String t) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = navKey.currentContext;
      if (c == null) return;
      if (t == 'debt') {
        newDebt(c);
      } else if (t == 'rent') {
        newRental(c);
      } else if (t == 'stock') {
        editProduct(c);
      } else if (t == 'sell') {
        setState(() => tab = 0);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Live((_) {
        final tabs = <_Tab>[
          _Tab(store.tnSell, Icons.point_of_sale, () => SellPage()),
          if (store.showStock) _Tab(store.tnStock, Icons.inventory_2, () => StockPage()),
          if (store.showDebt) _Tab(store.tnDebt, Icons.account_balance_wallet, () => DebtPage()),
          if (store.showRent) _Tab(store.tnRent, Icons.construction, () => RentPage()),
          _Tab(store.tnRep, Icons.bar_chart, () => ReportPage()),
        ];
        if (tab >= tabs.length) tab = 0;
        final dark = Theme.of(context).brightness == Brightness.dark;
        return Scaffold(
          appBar: AppBar(
            title: Text(store.shop, style: _bold),
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            elevation: 0,
            systemOverlayStyle: SystemUiOverlayStyle.light,
            flexibleSpace: Container(
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.centerRight,
                        end: Alignment.centerLeft,
                        colors: [shadeHex(kAccHex[store.acc], .5), shadeHex(kAccHex[store.acc], .86)]))),
            actions: [
              IconButton(
                  icon: const Icon(Icons.settings),
                  onPressed: () =>
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage()))),
            ],
          ),
          body: Column(children: [
            if (store.driveDue && !_bannerHidden)
              Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: Panel(
                      margin: EdgeInsets.zero,
                      stripe: Colors.orange,
                      child: Row(children: [
                        const Icon(Icons.cloud_upload, color: Colors.orange),
                        const SizedBox(width: 8),
                        const Expanded(child: Text('حان وقت النسخ الاحتياطي على Drive', style: _bold)),
                        TextButton(onPressed: () => backupToDrive(context), child: const Text('نسخ الآن')),
                        IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setState(() => _bannerHidden = true)),
                      ]))),
            Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: InkWell(
                    borderRadius: BorderRadius.circular(rad()),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchPage())),
                    child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        decoration: BoxDecoration(
                            color: dark ? const Color(0xFF1C2328) : Colors.white,
                            borderRadius: BorderRadius.circular(rad()),
                            border: Border.all(color: Colors.grey.withAlpha(90))),
                        child: Row(children: [
                          const Icon(Icons.search),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text('بحث شامل: أصناف، ديون، إيجار...',
                                  style: TextStyle(color: Colors.grey.shade600))),
                          const Icon(Icons.photo_camera_outlined),
                        ])))),
            if (store.showQuick) QuickBar(onSell: () => setState(() => tab = 0)),
            Expanded(child: tabs[tab].page()),
          ]),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.icon), label: t.label)],
          ),
        );
      });
}

/// Shortcut tiles: new debt / new rental / new product (optionally with a pre-typed name).
class QuickBar extends StatelessWidget {
  final VoidCallback? onSell;
  final String name;
  const QuickBar({super.key, this.onSell, this.name = ''});

  Widget _tile(IconData i, String l, Color c, VoidCallback f) => Expanded(
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Material(
              color: c.withAlpha(30),
              borderRadius: BorderRadius.circular(rad()),
              child: InkWell(
                  borderRadius: BorderRadius.circular(rad()),
                  onTap: f,
                  child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Column(children: [
                        Icon(i, color: c),
                        const SizedBox(height: 3),
                        Text(l, style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12)),
                      ]))))));

  @override
  Widget build(BuildContext context) {
    final qs = <Widget>[
      if (store.qDebt) _tile(Icons.person_add_alt_1, 'دين جديد', opNew(), () => newDebt(context, name: name)),
      if (store.qRent) _tile(Icons.add_business, 'إيجار جديد', opNew(), () => newRental(context, name: name)),
      if (store.qStock)
        _tile(Icons.add_box, 'إضافة صنف', const Color(0xFF2F9E44), () => editProduct(context, name: name)),
    ];
    if (qs.isEmpty) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.fromLTRB(8, 10, 8, 0), child: Row(children: qs));
  }
}

// ---------------------------------------------------------------- sell
class SellPage extends StatefulWidget {
  const SellPage({super.key});
  @override
  State<SellPage> createState() => _SellPageState();
}

class _SellPageState extends State<SellPage> {
  String cat = kAll, q = '';
  @override
  Widget build(BuildContext context) {
    final l = filtered(cat, q);
    return Column(children: [
      Padding(
          padding: const EdgeInsets.all(12),
          child: Filters(cat, (v) => setState(() => cat = v), (v) => setState(() => q = v))),
      Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
        for (final p in l)
          Panel(
              onTap: () {
                final e = store.addToCart(p);
                if (e != null) toast(context, e);
              },
              child: itemRow(lead: prodAvatar(p), title: p.name, sub: qtyText(p), trail: priceText(p))),
      ])),
      if (store.cart.isNotEmpty)
        SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                        onPressed: () => openCart(context),
                        icon: const Icon(Icons.shopping_cart_checkout),
                        label: Text('الفاتورة (${store.cart.length}) · ${fm(store.net)}', style: _bold))))),
    ]);
  }
}

void openCart(BuildContext context) {
  final discC = TextEditingController(text: store.disc == 0 ? '' : store.disc.round().toString());
  final custC = TextEditingController(text: store.cust);
  final paidC = TextEditingController(text: store.paid == 0 ? '' : store.paid.round().toString());
  var closed = false;
  showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Live((_) {
            if (store.cart.isEmpty) {
              if (!closed) {
                closed = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (ctx.mounted) Navigator.pop(ctx);
                });
              }
              return const SizedBox(height: 60);
            }
            return Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
              child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final c in List.of(store.cart))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.p.name),
                    subtitle: Text('${fm(c.p.price)} × ${c.qty} = ${fm(c.p.price * c.qty)}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => store.change(c, -1)),
                      Text('${c.qty}', style: _bold),
                      IconButton(
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: () {
                            final e = store.change(c, 1);
                            if (e != null) toast(context, e);
                          }),
                    ]),
                  ),
                tf(discC, 'خصم (${store.cur})', isNum: true, onChanged: (v) {
                  store.disc = double.tryParse(v) ?? 0;
                  store.touch();
                }),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('نقدي')),
                    ButtonSegment(value: true, label: Text('آجل (دين)')),
                  ],
                  selected: {store.credit},
                  onSelectionChanged: (s) {
                    store.credit = s.first;
                    store.touch();
                  },
                ),
                const SizedBox(height: 10),
                tf(custC, store.credit ? 'اسم العميل' : 'اسم العميل (اختياري)', onChanged: (v) {
                  store.cust = v;
                  store.touch();
                }),
                suggChips(custC.text, (n) {
                  custC.text = n;
                  store.cust = n;
                  store.touch();
                }),
                if (store.credit)
                  tf(paidC, 'المبلغ المدفوع الآن', isNum: true, onChanged: (v) {
                    store.paid = double.tryParse(v) ?? 0;
                    store.touch();
                  }),
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      const Text('الإجمالي', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                      Text(fm(store.net), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    ])),
                SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                        onPressed: () {
                          final e = store.checkout();
                          if (e != null) {
                            toast(context, e);
                            return;
                          }
                          closed = true;
                          Navigator.pop(ctx);
                          if (store.autoInvoice) showInvoice(context, store.lastSale!);
                        },
                        child: const Text('إتمام البيع', style: _bold))),
              ])),
            );
          }));
}

// ---------------------------------------------------------------- stock
class StockPage extends StatefulWidget {
  const StockPage({super.key});
  @override
  State<StockPage> createState() => _StockPageState();
}

class _StockPageState extends State<StockPage> {
  String cat = kAll, q = '';
  @override
  Widget build(BuildContext context) {
    final l = filtered(cat, q);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
          onPressed: () => editProduct(context),
          icon: const Icon(Icons.add),
          label: const Text('صنف جديد')),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.all(12),
            child: Filters(cat, (v) => setState(() => cat = v), (v) => setState(() => q = v))),
        Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 80), children: [
          for (final p in l)
            Panel(
                stripe: p.cat.isEmpty ? null : catColor(p.cat),
                onTap: () => editProduct(context, p: p),
                child: itemRow(
                    lead: prodAvatar(p),
                    title: p.name,
                    sub: Row(children: [subText(p.cat.isEmpty ? '' : '${p.cat} · '), qtyText(p)]),
                    trail: priceText(p))),
        ])),
      ]),
    );
  }
}

Future<void> editProduct(BuildContext c, {Product? p, String name = ''}) async {
  final n = TextEditingController(text: p?.name ?? name);
  final pr = TextEditingController(text: p == null ? '' : p.price.round().toString());
  final k = TextEditingController(text: p == null ? '' : p.cost.round().toString());
  final q = TextEditingController(text: p == null ? '' : '${p.qty}');
  String cat = p?.cat ?? '';
  String img = p?.img ?? '';
  await showDialog(
      context: c,
      builder: (_) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
                title: Text(p == null ? 'صنف جديد' : 'تعديل صنف'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  tf(n, 'الاسم'),
                  Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(children: [
                        Expanded(
                            child: DropdownButtonFormField<String>(
                                value: cat,
                                decoration: const InputDecoration(
                                    labelText: 'القسم (اختياري)', border: OutlineInputBorder()),
                                items: [
                                  const DropdownMenuItem(value: '', child: Text('بدون قسم')),
                                  ...store.cats.map((e) => DropdownMenuItem(value: e.name, child: Text(e.name))),
                                ],
                                onChanged: (v) => set(() => cat = v ?? ''))),
                        IconButton(
                            tooltip: 'إضافة قسم جديد',
                            icon: const Icon(Icons.add_circle),
                            onPressed: () async {
                              final nn = await editCat(ctx);
                              if (nn != null) set(() => cat = nn);
                            }),
                      ])),
                  tf(pr, 'سعر البيع', isNum: true),
                  tf(k, 'سعر الشراء (لحساب الربح)', isNum: true),
                  tf(q, 'الكمية', isNum: true),
                  PhotoField(label: 'صورة المنتج', initial: img, onChanged: (v) => img = v),
                ])),
                actions: [
                  if (p != null)
                    TextButton(
                        onPressed: () async {
                          if (await confirmDlg(ctx, 'حذف هذا الصنف؟')) {
                            store.prods.remove(p);
                            store.save();
                            if (ctx.mounted) Navigator.pop(ctx);
                          }
                        },
                        child: const Text('حذف', style: TextStyle(color: Colors.red))),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () {
                        final price = double.tryParse(pr.text), qty = int.tryParse(q.text);
                        if (n.text.trim().isEmpty || price == null || qty == null) {
                          toast(ctx, 'أكمل البيانات');
                          return;
                        }
                        final x = p ?? Product(id: nowMs(), name: '', price: 0, qty: 0);
                        x.name = n.text.trim();
                        x.cat = cat;
                        x.price = price;
                        x.cost = double.tryParse(k.text) ?? 0;
                        x.qty = qty;
                        x.img = img;
                        if (p == null) store.prods.add(x);
                        store.save();
                        Navigator.pop(ctx);
                      },
                      child: const Text('حفظ')),
                ],
              )));
}

/// Adds a new category (or edits [cat]). Returns the resulting category name.
Future<String?> editCat(BuildContext c, [Cat? cat]) async {
  final n = TextEditingController(text: cat?.name ?? '');
  int col = cat?.color ?? 0xFF868E96;
  String? result;
  await showDialog(
      context: c,
      builder: (_) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
                title: Text(cat == null ? 'قسم جديد' : 'تعديل القسم'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  tf(n, 'اسم القسم', autofocus: true),
                  const Text('لون القسم', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final h in [...kOpHex, 0xFF868E96])
                      GestureDetector(
                          onTap: () => set(() => col = h),
                          child: CircleAvatar(
                              backgroundColor: Color(h),
                              radius: 17,
                              child: col == h ? const Icon(Icons.check, color: Colors.white) : null)),
                  ]),
                ])),
                actions: [
                  if (cat != null)
                    TextButton(
                        onPressed: () async {
                          if (await confirmDlg(ctx, 'حذف القسم؟ ستبقى أصنافه بلا قسم.')) {
                            store.deleteCat(cat);
                            if (ctx.mounted) Navigator.pop(ctx);
                          }
                        },
                        child: const Text('حذف', style: TextStyle(color: Colors.red))),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () {
                        final nm = n.text.trim();
                        if (nm.isEmpty) {
                          toast(ctx, 'اكتب اسم القسم');
                          return;
                        }
                        if (cat == null) {
                          if (store.catOf(nm) != null) {
                            toast(ctx, 'القسم موجود مسبقًا');
                            return;
                          }
                          store.cats.add(Cat(nm, col));
                          store.save();
                        } else {
                          cat.color = col;
                          store.renameCat(cat, nm);
                          store.save();
                        }
                        result = nm;
                        Navigator.pop(ctx);
                      },
                      child: const Text('حفظ')),
                ],
              )));
  return result;
}

// ---------------------------------------------------------------- debts
class DebtPage extends StatefulWidget {
  const DebtPage({super.key});
  @override
  State<DebtPage> createState() => _DebtPageState();
}

class _DebtPageState extends State<DebtPage> {
  String q = '';
  bool showPaid = false;
  @override
  Widget build(BuildContext context) {
    var ns = store.debts.keys.where((n) => showPaid || store.bal(n) > 0).toList();
    ns = q.trim().isEmpty
        ? (ns..sort((a, b) => store.bal(b).compareTo(store.bal(a))))
        : rankBy(ns, q, (n) => '$n ${store.phoneOf(n)} ${(store.debts[n] ?? []).map((e) => e.note).join(' ')}');
    return ListView(padding: const EdgeInsets.all(12), children: [
      Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(rad()),
              gradient: LinearGradient(colors: [shadeHex(kOpHex[store.newCol], .6), opNew()])),
          child: Row(children: [
            const Icon(Icons.account_balance_wallet, color: Colors.white, size: 34),
            const SizedBox(width: 12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('المتبقي من الديون', style: TextStyle(color: Colors.white70)),
              Text(fm(store.totalRemaining),
                  style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
            ])),
            Text('${store.debtorsCount}\nمدين',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ])),
      const SizedBox(height: 10),
      Row(children: [
        bigStat(Icons.add_circle, opNew(), 'إجمالي الديون المسجلة', fm(store.totalDebtAdded)),
        bigStat(Icons.south_west, opRecv(), 'إجمالي الديون المستلمة', fm(store.totalReceived)),
      ]),
      Row(children: [
        bigStat(Icons.groups, Colors.indigo, 'عدد المدينين', '${store.debtorsCount}'),
        bigStat(Icons.people_alt, Colors.blueGrey, 'كل العملاء المسجلين', '${store.debts.length}'),
      ]),
      FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: opNew(), foregroundColor: Colors.white),
          onPressed: () => newDebt(context),
          icon: const Icon(Icons.add),
          label: const Text('تسجيل دين جديد')),
      const SizedBox(height: 10),
      searchBox('ابحث باسم المدين أو رقمه أو ملاحظة', (v) => setState(() => q = v)),
      Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilterChip(
              label: const Text('إظهار من سدّدوا'),
              selected: showPaid,
              onSelected: (v) => setState(() => showPaid = v))),
      secTitle('المدينون (${ns.length})'),
      if (ns.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(20), child: Text('لا توجد نتائج'))),
      for (final n in ns)
        Panel(
            stripe: store.bal(n) > 0 ? opNew() : Colors.green,
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DebtDetail(n))),
            child: itemRow(
                lead: store.imgOf(n).isEmpty
                    ? CircleAvatar(backgroundColor: opNew().withAlpha(40), child: Icon(Icons.person, color: opNew()))
                    : thumb(store.imgOf(n)),
                title: n,
                sub: subText(store.phoneOf(n).isEmpty ? 'آخر حركة: ${fd(store.debts[n]!.last.d)}' : store.phoneOf(n)),
                trail: Text(fm(store.bal(n)), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)))),
    ]);
  }
}

Future<void> newDebt(BuildContext c, {String name = ''}) async {
  final n = TextEditingController(text: name), a = TextEditingController();
  final nt = TextEditingController(), ph = TextEditingController(text: store.phoneOf(name));
  String img = '';
  int when = nowMs();
  await showDialog(
      context: c,
      builder: (_) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
                title: const Text('تسجيل دين جديد'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  tf(n, 'اسم العميل', onChanged: (v) {
                    final p = store.phoneOf(v.trim());
                    if (p.isNotEmpty && ph.text.isEmpty) ph.text = p;
                    set(() {});
                  }),
                  suggChips(n.text, (s) {
                    n.text = s;
                    final p = store.phoneOf(s);
                    if (p.isNotEmpty) ph.text = p;
                    set(() {});
                  }),
                  tf(a, 'المبلغ', isNum: true),
                  tf(nt, 'ملاحظة'),
                  tf(ph, 'رقم الهاتف', tel: true),
                  DateField(label: 'تاريخ الدين', initial: when, color: opNew(), onChanged: (v) => when = v),
                  PhotoField(label: 'صورة الهوية / البطاقة', initial: '', onChanged: (v) => img = v),
                ])),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
                  FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: opNew(), foregroundColor: Colors.white),
                      onPressed: () {
                        final nm = n.text.trim(), amt = double.tryParse(a.text) ?? 0;
                        if (nm.isEmpty || amt <= 0) {
                          toast(ctx, 'أكمل البيانات');
                          return;
                        }
                        store.addL(nm, 'debt', amt, nt.text.trim(), when);
                        store.setInfo(nm, ph.text.trim(), img);
                        store.save();
                        Navigator.pop(ctx);
                      },
                      child: const Text('تسجيل الدين')),
                ],
              )));
}

Future<void> editCust(BuildContext c, String name) async {
  final ph = TextEditingController(text: store.phoneOf(name));
  String img = store.imgOf(name);
  await showDialog(
      context: c,
      builder: (ctx) => AlertDialog(
            title: Text(name),
            content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              tf(ph, 'رقم الهاتف', tel: true),
              PhotoField(label: 'صورة الهوية / البطاقة', initial: img, onChanged: (v) => img = v),
            ])),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              FilledButton(
                  onPressed: () {
                    final m = store.cinfo.putIfAbsent(name, () => <String, String>{});
                    m['phone'] = ph.text.trim();
                    if (img.isEmpty) {
                      m.remove('img');
                    } else {
                      m['img'] = img;
                    }
                    store.save();
                    Navigator.pop(ctx);
                  },
                  child: const Text('حفظ')),
            ],
          ));
}

/// Renames a customer everywhere. Returns the new name, or null if cancelled.
Future<String?> renameDlg(BuildContext c, String old) async {
  final n = TextEditingController(text: old);
  String? res;
  await showDialog(
      context: c,
      builder: (_) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
                title: const Text('تغيير الاسم'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  tf(n, 'الاسم الجديد', autofocus: true, onChanged: (_) => set(() {})),
                  if (n.text.trim() != old && store.customers.contains(n.text.trim()))
                    const Text('هذا الاسم موجود، وسيتم دمج السجلين تحت اسم واحد.',
                        style: TextStyle(color: Colors.orange)),
                  const Text('يتغير الاسم في الديون والإيجار والفواتير.', style: TextStyle(fontSize: 12)),
                ])),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () {
                        final nm = n.text.trim();
                        if (nm.isEmpty) {
                          toast(ctx, 'اكتب الاسم');
                          return;
                        }
                        store.renameCustomer(old, nm);
                        res = nm;
                        Navigator.pop(ctx);
                      },
                      child: const Text('حفظ')),
                ],
              )));
  return res;
}

Future<void> editEntry(BuildContext c, String name, LEntry e) async {
  final a = TextEditingController(text: e.amt.round().toString());
  final nt = TextEditingController(text: e.note);
  int when = e.d;
  String t = e.t;
  await showDialog(
      context: c,
      builder: (_) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
                title: const Text('تعديل الحركة'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'debt', label: Text('دين جديد')),
                      ButtonSegment(value: 'pay', label: Text('استلام دفعة')),
                    ],
                    selected: {t},
                    onSelectionChanged: (s) => set(() => t = s.first),
                  ),
                  const SizedBox(height: 10),
                  tf(a, 'المبلغ', isNum: true),
                  tf(nt, 'ملاحظة'),
                  DateField(
                      key: ValueKey(t),
                      label: 'التاريخ',
                      initial: when,
                      color: t == 'debt' ? opNew() : opRecv(),
                      onChanged: (v) => when = v),
                ])),
                actions: [
                  TextButton(
                      onPressed: () async {
                        if (await confirmDlg(ctx, 'حذف هذه الحركة؟')) {
                          store.debts[name]?.remove(e);
                          store.save();
                          if (ctx.mounted) Navigator.pop(ctx);
                        }
                      },
                      child: const Text('حذف', style: TextStyle(color: Colors.red))),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () {
                        final amt = double.tryParse(a.text) ?? 0;
                        if (amt <= 0) {
                          toast(ctx, 'اكتب المبلغ');
                          return;
                        }
                        e.amt = amt;
                        e.note = nt.text.trim();
                        e.d = when;
                        e.t = t;
                        store.debts[name]?.sort((x, y) => x.d.compareTo(y.d));
                        store.save();
                        Navigator.pop(ctx);
                      },
                      child: const Text('حفظ')),
                ],
              )));
}

class DebtDetail extends StatefulWidget {
  final String name;
  const DebtDetail(this.name, {super.key});
  @override
  State<DebtDetail> createState() => _DebtDetailState();
}

class _DebtDetailState extends State<DebtDetail> {
  final a = TextEditingController(), nt = TextEditingController();
  int when = nowMs();
  int rev = 0;

  void act(String t) {
    final amt = double.tryParse(a.text) ?? 0;
    if (amt <= 0) {
      toast(context, 'اكتب المبلغ');
      return;
    }
    store.addL(widget.name, t, amt, nt.text.trim(), when);
    store.debts[widget.name]?.sort((x, y) => x.d.compareTo(y.d));
    store.save();
    a.clear();
    nt.clear();
    setState(() {
      when = nowMs();
      rev++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.name;
    return Scaffold(
      appBar: AppBar(title: Text(n), actions: [
        IconButton(
            tooltip: 'تغيير الاسم',
            icon: const Icon(Icons.drive_file_rename_outline),
            onPressed: () async {
              final nn = await renameDlg(context, n);
              if (nn != null && context.mounted) Navigator.pop(context);
            }),
      ]),
      body: Live((_) {
        final ph = store.phoneOf(n), img = store.imgOf(n);
        final l = (store.debts[n] ?? <LEntry>[]).reversed.toList();
        final bal = store.bal(n);
        return ListView(padding: const EdgeInsets.all(12), children: [
          Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.phone, size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text(ph.isEmpty ? 'لا يوجد رقم هاتف' : ph, style: _bold)),
              if (ph.isNotEmpty) IconButton(icon: const Icon(Icons.call), onPressed: () => callPhone(ph)),
            ]),
            if (img.isNotEmpty) imgView(context, img),
            TextButton.icon(
                onPressed: () => editCust(context, n),
                icon: const Icon(Icons.edit),
                label: const Text('تعديل الهاتف والصورة')),
          ])),
          Panel(
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('المتبقي', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Text(fm(bal),
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: bal > 0 ? Colors.orange.shade800 : Colors.green)),
          ])),
          tf(a, 'المبلغ', isNum: true),
          tf(nt, 'ملاحظة'),
          DateField(
              key: ValueKey('d$rev'),
              label: 'تاريخ الحركة',
              initial: when,
              color: Theme.of(context).colorScheme.onSurface,
              onChanged: (v) => when = v),
          Row(children: [
            Expanded(
                child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: opRecv(), foregroundColor: Colors.white),
                    onPressed: () => act('pay'),
                    icon: const Icon(Icons.call_received),
                    label: const Text('استلام دفعة'))),
            const SizedBox(width: 8),
            Expanded(
                child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: opNew(), foregroundColor: Colors.white),
                    onPressed: () => act('debt'),
                    icon: const Icon(Icons.add),
                    label: const Text('دين جديد'))),
          ]),
          secTitle('مشاركة كشف الحساب مع العميل'),
          shareRow(context, () => debtDoc(n)),
          secTitle('الحركات (اضغط على حركة لتعديلها)'),
          for (final e in l)
            Panel(
                stripe: e.t == 'debt' ? opNew() : opRecv(),
                onTap: () => editEntry(context, n, e),
                child: itemRow(
                    lead: Icon(e.t == 'debt' ? Icons.north_east : Icons.south_west,
                        color: e.t == 'debt' ? opNew() : opRecv()),
                    title: '${e.t == 'debt' ? 'دين جديد' : 'استلام دفعة'}${e.note.isEmpty ? '' : ' · ${e.note}'}',
                    sub: dateTag(e.d, e.t == 'debt' ? opNew() : opRecv()),
                    trail: Text('${e.t == 'debt' ? '+' : '−'}${fm(e.amt)}',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, color: e.t == 'debt' ? opNew() : opRecv())))),
        ]);
      }),
    );
  }
}

// ---------------------------------------------------------------- rentals
class RentPage extends StatefulWidget {
  const RentPage({super.key});
  @override
  State<RentPage> createState() => _RentPageState();
}

class _RentPageState extends State<RentPage> {
  String q = '';
  String keyOf(Rental x) =>
      '${x.cust} ${x.name} ${x.phone.isNotEmpty ? x.phone : store.phoneOf(x.cust)} ${x.note}';
  @override
  Widget build(BuildContext context) {
    final act = rankBy(store.rentals.where((x) => x.ret == null).toList(), q, keyOf);
    final all = store.rentals.where((x) => x.ret != null).toList().reversed.toList();
    final hist = rankBy(all, q, keyOf).take(50).toList();
    return ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [
        bigStat(Icons.construction, opNew(), 'قيد الإيجار الآن', '${store.rentals.where((x) => x.ret == null).length}'),
        bigStat(Icons.person, Colors.indigo, 'مؤجَّرون حاليًا', '${store.activeRentersCount}'),
        bigStat(Icons.groups, Colors.blueGrey, 'كل المؤجِّرين', '${store.allRentersCount}'),
      ]),
      Row(children: [
        Expanded(
            child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: opNew(), foregroundColor: Colors.white),
                onPressed: () => newRental(context),
                icon: const Icon(Icons.add),
                label: const Text('إيجار جديد'))),
        const SizedBox(width: 8),
        Expanded(
            child: OutlinedButton.icon(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EquipPage())),
                icon: const Icon(Icons.build),
                label: const Text('إدارة المعدات'))),
      ]),
      const SizedBox(height: 10),
      searchBox('ابحث باسم المستأجر أو رقمه أو المعدة', (v) => setState(() => q = v)),
      secTitle('قيد الإيجار (${act.length})'),
      if (act.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(16), child: Text('لا توجد معدات مؤجّرة'))),
      for (final x in act)
        Panel(
            stripe: opNew(),
            onTap: () => returnDialog(context, x),
            child: itemRow(
                title: '${x.name} × ${x.qty}',
                sub: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  subText('${x.cust}${x.phone.isEmpty ? '' : ' · ${x.phone}'} · ${x.daysNow()} يوم'),
                  dateTag(x.start, opNew(), prefix: 'الإيجار: '),
                ]),
                trail: Text(fm(x.daysNow() * x.rate * x.qty),
                    style: TextStyle(fontWeight: FontWeight.w800, color: opNew())))),
      secTitle('المعدات المتاحة'),
      for (final r in store.ritems)
        Panel(
            child: itemRow(
                title: r.name,
                sub: subText('${fm(r.rate)} / يوم'),
                trail: Text('متاح ${store.avail(r)} من ${r.qty}',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: store.avail(r) > 0 ? Colors.green.shade700 : Colors.red)))),
      secTitle('سجل الإيجارات المنتهية (${hist.length})'),
      if (hist.isEmpty)
        Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(all.isEmpty ? 'لا يوجد سجل بعد' : 'لا توجد نتائج'))),
      for (final x in hist)
        Panel(
            stripe: opRecv(),
            onTap: () => histDialog(context, x),
            child: itemRow(
                title: '${x.cust} · ${x.name} × ${x.qty}',
                sub: Wrap(spacing: 10, children: [
                  dateTag(x.start, opNew(), prefix: 'الإيجار: '),
                  dateTag(x.ret!, opRecv(), prefix: 'التسليم: '),
                ]),
                trail: Text(fm(x.total > 0 ? x.total : x.daysNow() * x.rate * x.qty),
                    style: TextStyle(fontWeight: FontWeight.w800, color: opRecv())))),
    ]);
  }
}

Future<void> newRental(BuildContext c, {String name = ''}) async {
  if (store.ritems.isEmpty) {
    toast(c, 'أضف معدات الإيجار أولًا');
    return;
  }
  RItem it = store.ritems.first;
  final q = TextEditingController(text: '1'), cu = TextEditingController(text: name);
  final ph = TextEditingController(text: store.phoneOf(name)), nt = TextEditingController();
  String img = '';
  int when = nowMs();
  await showDialog(
      context: c,
      builder: (_) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
                title: const Text('إيجار جديد'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButtonFormField<int>(
                      value: it.id,
                      decoration: const InputDecoration(labelText: 'المعدة', border: OutlineInputBorder()),
                      items: store.ritems
                          .map((r) => DropdownMenuItem(value: r.id, child: Text('${r.name} (متاح ${store.avail(r)})')))
                          .toList(),
                      onChanged: (v) => set(() => it = store.ritems.firstWhere((r) => r.id == v))),
                  const SizedBox(height: 10),
                  tf(q, 'العدد', isNum: true),
                  tf(cu, 'اسم المستأجر', onChanged: (v) {
                    final p = store.phoneOf(v.trim());
                    if (p.isNotEmpty && ph.text.isEmpty) ph.text = p;
                    set(() {});
                  }),
                  suggChips(cu.text, (s) {
                    cu.text = s;
                    final p = store.phoneOf(s);
                    if (p.isNotEmpty) ph.text = p;
                    set(() {});
                  }),
                  tf(ph, 'رقم هاتف المستأجر', tel: true),
                  tf(nt, 'ملاحظات', lines: 2),
                  DateField(label: 'تاريخ الإيجار', initial: when, color: opNew(), onChanged: (v) => when = v),
                  PhotoField(label: 'صورة الهوية / البطاقة', initial: '', onChanged: (v) => img = v),
                ])),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
                  FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: opNew(), foregroundColor: Colors.white),
                      onPressed: () {
                        final e = store.addRental(it, int.tryParse(q.text) ?? 0, cu.text.trim(), ph.text.trim(),
                            nt.text.trim(), img, when);
                        if (e != null) {
                          toast(ctx, e);
                          return;
                        }
                        Navigator.pop(ctx);
                      },
                      child: const Text('تأكيد الإيجار')),
                ],
              )));
}

Future<void> editRental(BuildContext c, Rental r) async {
  final cu = TextEditingController(text: r.cust), ph = TextEditingController(text: r.phone);
  final nt = TextEditingController(text: r.note), q = TextEditingController(text: '${r.qty}');
  final rt = TextEditingController(text: r.rate.round().toString());
  int start = r.start;
  int? ret = r.ret;
  await showDialog(
      context: c,
      builder: (_) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
                title: const Text('تعديل الإيجار'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  tf(cu, 'اسم المستأجر', onChanged: (_) => set(() {})),
                  suggChips(cu.text, (s) {
                    cu.text = s;
                    set(() {});
                  }),
                  tf(ph, 'رقم الهاتف', tel: true),
                  tf(nt, 'ملاحظات', lines: 2),
                  tf(q, 'العدد', isNum: true),
                  tf(rt, 'الأجرة اليومية', isNum: true),
                  DateField(label: 'تاريخ الإيجار', initial: start, color: opNew(), onChanged: (v) => start = v),
                  if (ret != null)
                    DateField(label: 'تاريخ التسليم', initial: ret!, color: opRecv(), onChanged: (v) => ret = v),
                ])),
                actions: [
                  TextButton(
                      onPressed: () async {
                        if (await confirmDlg(ctx, 'حذف هذا الإيجار نهائيًا؟')) {
                          store.rentals.remove(r);
                          store.save();
                          if (ctx.mounted) Navigator.pop(ctx);
                        }
                      },
                      child: const Text('حذف', style: TextStyle(color: Colors.red))),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () {
                        final name = cu.text.trim(), qty = int.tryParse(q.text), rate = double.tryParse(rt.text);
                        if (name.isEmpty || qty == null || qty <= 0 || rate == null) {
                          toast(ctx, 'أكمل البيانات');
                          return;
                        }
                        r.cust = name;
                        r.phone = ph.text.trim();
                        r.note = nt.text.trim();
                        r.qty = qty;
                        r.rate = rate;
                        r.start = start;
                        r.ret = ret;
                        if (r.ret != null) {
                          r.days = r.daysNow();
                          r.total = r.days * r.rate * r.qty;
                        }
                        store.setInfo(name, r.phone, '');
                        store.save();
                        Navigator.pop(ctx);
                      },
                      child: const Text('حفظ')),
                ],
              )));
}

void returnDialog(BuildContext c, Rental r) {
  final t = r.daysNow() * r.rate * r.qty;
  final img = store.imgOf(r.cust);
  showDialog(
      context: c,
      builder: (ctx) => AlertDialog(
            title: const Text('استلام معدات'),
            content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r.name} × ${r.qty}', style: _bold),
              Text('${r.cust} · ${r.daysNow()} يوم × ${fm(r.rate)}'),
              dateTag(r.start, opNew(), prefix: 'الإيجار: '),
              if (r.phone.isNotEmpty) Text('الهاتف: ${r.phone}'),
              if (r.note.isNotEmpty) Text('ملاحظات: ${r.note}'),
              if (img.isNotEmpty) imgView(ctx, img),
              const Divider(),
              Text('المستحق: ${fm(t)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              const Text('مشاركة كشف مبدئي مع المستأجر:'),
              const SizedBox(height: 6),
              shareRow(ctx, () => rentalDoc([r], r.cust)),
            ])),
            actions: [
              TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    editRental(c, r);
                  },
                  child: const Text('تعديل')),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
              OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: opRecv(), side: BorderSide(color: opRecv())),
                  onPressed: () {
                    final s = store.returnRental(r, false);
                    Navigator.pop(ctx);
                    showInvoice(c, s);
                  },
                  child: const Text('استلام على الحساب')),
              FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: opRecv(), foregroundColor: Colors.white),
                  onPressed: () {
                    final s = store.returnRental(r, true);
                    Navigator.pop(ctx);
                    showInvoice(c, s);
                  },
                  child: const Text('استلام وتحصيل نقدًا')),
            ],
          ));
}

void histDialog(BuildContext c, Rental x) {
  final ph = x.phone.isNotEmpty ? x.phone : store.phoneOf(x.cust);
  final img = store.imgOf(x.cust);
  showDialog(
      context: c,
      builder: (ctx) => AlertDialog(
            title: Text(x.cust),
            content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(ph.isEmpty ? 'لا يوجد رقم هاتف' : ph, style: _bold)),
                if (ph.isNotEmpty) IconButton(icon: const Icon(Icons.call), onPressed: () => callPhone(ph)),
              ]),
              if (x.note.isNotEmpty) Text('ملاحظات: ${x.note}'),
              if (img.isNotEmpty) imgView(ctx, img),
              const Divider(),
              Text('${x.name} × ${x.qty}', style: _bold),
              dateTag(x.start, opNew(), prefix: 'الإيجار: '),
              dateTag(x.ret!, opRecv(), prefix: 'التسليم: '),
              Text('${x.days > 0 ? x.days : x.daysNow()} يوم × ${fm(x.rate)}'),
              Text('الدفع: ${x.cash == null ? '—' : x.cash! ? 'نقدًا' : 'على الحساب (دين)'}'),
              const Divider(),
              Text('المبلغ: ${fm(x.total > 0 ? x.total : x.daysNow() * x.rate * x.qty)}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              const Text('مشاركة هذا الإيجار:'),
              const SizedBox(height: 6),
              shareRow(ctx, () => rentalDoc([x], x.cust)),
              const SizedBox(height: 10),
              const Text('مشاركة كل إيجارات العميل:'),
              const SizedBox(height: 6),
              shareRow(ctx, () => rentalDoc(store.rentals.where((r) => r.cust == x.cust).toList(), x.cust)),
            ])),
            actions: [
              TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    editRental(c, x);
                  },
                  child: const Text('تعديل')),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
            ],
          ));
}

class EquipPage extends StatelessWidget {
  const EquipPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('معدات الإيجار')),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: () => editEquip(context), icon: const Icon(Icons.add), label: const Text('إضافة معدة')),
        body: Live((_) => ListView(padding: const EdgeInsets.all(12), children: [
              for (final r in store.ritems)
                Panel(
                    onTap: () => editEquip(context, r),
                    child: itemRow(
                        title: r.name,
                        sub: subText('${fm(r.rate)} / يوم'),
                        trail: Text('العدد: ${r.qty}', style: _bold))),
            ])),
      );
}

Future<void> editEquip(BuildContext c, [RItem? r]) async {
  final n = TextEditingController(text: r?.name ?? '');
  final rt = TextEditingController(text: r == null ? '' : r.rate.round().toString());
  final q = TextEditingController(text: r == null ? '' : '${r.qty}');
  await showDialog(
      context: c,
      builder: (ctx) => AlertDialog(
            title: Text(r == null ? 'معدة جديدة' : 'تعديل معدة'),
            content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              tf(n, 'الاسم'),
              tf(rt, 'الأجرة اليومية', isNum: true),
              tf(q, 'العدد الكلي', isNum: true),
            ])),
            actions: [
              if (r != null)
                TextButton(
                    onPressed: () async {
                      if (await confirmDlg(ctx, 'حذف المعدة؟')) {
                        store.ritems.remove(r);
                        store.save();
                        if (ctx.mounted) Navigator.pop(ctx);
                      }
                    },
                    child: const Text('حذف', style: TextStyle(color: Colors.red))),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              FilledButton(
                  onPressed: () {
                    final rate = double.tryParse(rt.text), qty = int.tryParse(q.text);
                    if (n.text.trim().isEmpty || rate == null || qty == null || qty <= 0) {
                      toast(ctx, 'أكمل البيانات');
                      return;
                    }
                    if (r == null) {
                      store.ritems.add(RItem(id: nowMs(), name: n.text.trim(), rate: rate, qty: qty));
                    } else {
                      r.name = n.text.trim();
                      r.rate = rate;
                      r.qty = qty;
                    }
                    store.save();
                    Navigator.pop(ctx);
                  },
                  child: const Text('حفظ')),
            ],
          ));
}

// ---------------------------------------------------------------- reports
class ReportPage extends StatelessWidget {
  const ReportPage({super.key});
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    bool sameDay(int ms, DateTime d) {
      final x = DateTime.fromMillisecondsSinceEpoch(ms);
      return x.year == d.year && x.month == d.month && x.day == d.day;
    }

    bool isMonth(int ms) {
      final d = DateTime.fromMillisecondsSinceEpoch(ms);
      return d.year == now.year && d.month == now.month;
    }

    double sum(Iterable<Sale> l) => l.fold(0.0, (a, s) => a + s.total);
    final ts = store.sales.where((s) => sameDay(s.date, now)).toList();
    final mo = store.sales.where((s) => isMonth(s.date));
    final profit = store.sales.fold(0.0, (a, s) {
      final g = s.items.fold(
          0.0, (b, i) => b + ((i['price'] ?? 0) - (i['cost'] ?? 0)).toDouble() * (i['qty'] ?? 0).toDouble());
      return a + g - s.disc;
    });
    final low = store.prods.where((p) => p.qty <= store.low).length;
    final recent = store.sales.reversed.take(30).toList();
    final days = List.generate(7, (i) => DateTime(now.year, now.month, now.day).subtract(Duration(days: 6 - i)));
    final vals = days.map((d) => sum(store.sales.where((s) => sameDay(s.date, d)))).toList();
    final mx = vals.fold<double>(1, (a, b) => b > a ? b : a);
    final acc = Color(kAccHex[store.acc]);
    return ListView(padding: const EdgeInsets.all(8), children: [
      Row(children: [
        bigStat(Icons.today, acc, 'مبيعات اليوم', fm(sum(ts))),
        bigStat(Icons.receipt_long, Colors.indigo, 'فواتير اليوم', '${ts.length}'),
      ]),
      Row(children: [
        bigStat(Icons.calendar_month, Colors.teal, 'مبيعات الشهر', fm(sum(mo))),
        bigStat(Icons.trending_up, Colors.green, 'إجمالي الأرباح', fm(profit)),
      ]),
      Row(children: [
        bigStat(Icons.account_balance_wallet, opNew(), 'الديون المستحقة', fm(store.totalRemaining)),
        bigStat(Icons.warning_amber, low > 0 ? Colors.orange : Colors.grey, 'أصناف منخفضة', '$low'),
      ]),
      Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
          child: Panel(
              margin: const EdgeInsets.only(bottom: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('مبيعات آخر 7 أيام', style: _bold),
                const SizedBox(height: 10),
                SizedBox(
                    height: 130,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(
                            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          Container(
                              height: 4 + 90 * vals[i] / mx,
                              margin: const EdgeInsets.symmetric(horizontal: 5),
                              decoration: BoxDecoration(
                                  color: i == 6 ? acc : acc.withAlpha(110), borderRadius: BorderRadius.circular(6))),
                          const SizedBox(height: 4),
                          Text(DateFormat('d/M').format(days[i]), style: const TextStyle(fontSize: 10)),
                        ])),
                    ])),
              ]))),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: secTitle('آخر الفواتير')),
      if (recent.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(16), child: Text('لا توجد فواتير بعد'))),
      for (final s in recent)
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Panel(
                stripe: s.kind == 'rent' ? opRecv() : acc,
                onTap: () => showInvoice(context, s),
                child: itemRow(
                    title: '${s.kind == 'rent' ? 'إيجار' : 'فاتورة'} ${s.no}${s.cust.isEmpty ? '' : ' · ${s.cust}'}',
                    sub: subText(fd(s.date) + (s.total > s.paid ? ' · آجل' : '')),
                    trail: Text(fm(s.total), style: _bold)))),
    ]);
  }
}

// ---------------------------------------------------------------- categories & customers management
class CatsPage extends StatelessWidget {
  const CatsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('أقسام المخزون')),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: () => editCat(context), icon: const Icon(Icons.add), label: const Text('قسم جديد')),
        body: Live((_) => ListView(padding: const EdgeInsets.all(12), children: [
              const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text('الأقسام غير محدودة، وإضافة الصنف إلى قسم اختيارية. اضغط على قسم لتعديل اسمه ولونه أو حذفه.',
                      style: TextStyle(fontSize: 12))),
              if (store.cats.isEmpty) const Center(child: Text('لا توجد أقسام')),
              for (final c in store.cats)
                Panel(
                    stripe: Color(c.color),
                    onTap: () => editCat(context, c),
                    child: itemRow(
                        lead: CircleAvatar(radius: 14, backgroundColor: Color(c.color)),
                        title: c.name,
                        trail: Text('${store.prods.where((p) => p.cat == c.name).length} صنف',
                            style: const TextStyle(fontWeight: FontWeight.w700)))),
            ])),
      );
}

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key});
  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  String q = '';
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('العملاء')),
        body: Live((_) {
          final l = rankBy(store.customers, q, (n) => '$n ${store.phoneOf(n)}');
          return ListView(padding: const EdgeInsets.all(12), children: [
            searchBox('ابحث عن عميل', (v) => setState(() => q = v)),
            const SizedBox(height: 10),
            for (final n in l)
              Panel(
                  onTap: () async {
                    final act = await showModalBottomSheet<String>(
                        context: context,
                        builder: (ctx) => SafeArea(
                                child: Column(mainAxisSize: MainAxisSize.min, children: [
                              ListTile(
                                  leading: const Icon(Icons.drive_file_rename_outline),
                                  title: const Text('تغيير الاسم'),
                                  onTap: () => Navigator.pop(ctx, 'rename')),
                              ListTile(
                                  leading: const Icon(Icons.edit),
                                  title: const Text('تعديل الهاتف والصورة'),
                                  onTap: () => Navigator.pop(ctx, 'edit')),
                              ListTile(
                                  leading: const Icon(Icons.delete_outline, color: Colors.red),
                                  title: const Text('حذف العميل', style: TextStyle(color: Colors.red)),
                                  onTap: () => Navigator.pop(ctx, 'del')),
                            ])));
                    if (!context.mounted || act == null) return;
                    if (act == 'rename') {
                      await renameDlg(context, n);
                    } else if (act == 'edit') {
                      await editCust(context, n);
                    } else if (act == 'del') {
                      if (store.bal(n) > 0) {
                        toast(context, 'لا يمكن حذف عميل عليه دين. سدّد دينه أو احذف حركاته أولًا.');
                      } else if (await confirmDlg(context, 'حذف $n وسجل ديونه؟ (الإيجارات والفواتير تبقى)')) {
                        store.debts.remove(n);
                        store.cinfo.remove(n);
                        store.save();
                      }
                    }
                  },
                  child: itemRow(
                      lead: store.imgOf(n).isEmpty ? const CircleAvatar(child: Icon(Icons.person)) : thumb(store.imgOf(n)),
                      title: n,
                      sub: subText(store.phoneOf(n).isEmpty ? 'بلا هاتف' : store.phoneOf(n)),
                      trail: store.bal(n) > 0
                          ? Text(fm(store.bal(n)), style: const TextStyle(fontWeight: FontWeight.w800))
                          : null)),
          ]);
        }),
      );
}

// ---------------------------------------------------------------- settings
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final shopC = TextEditingController(text: store.shop);
  final phoneC = TextEditingController(text: store.shopPhone);
  final addrC = TextEditingController(text: store.shopAddr);
  final footC = TextEditingController(text: store.footer);
  final curC = TextEditingController(text: store.cur);
  final lowC = TextEditingController(text: '${store.low}');
  final gsUrlC = TextEditingController(text: store.gsUrl);
  final gsKeyC = TextEditingController(text: store.gsKey);
  final daysC = TextEditingController(text: '${store.minDays}');
  final tnC = [
    TextEditingController(text: store.tnSell),
    TextEditingController(text: store.tnStock),
    TextEditingController(text: store.tnDebt),
    TextEditingController(text: store.tnRent),
    TextEditingController(text: store.tnRep),
  ];

  Widget sec(String t, IconData i, List<Widget> kids) => Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(i, size: 20),
          const SizedBox(width: 8),
          Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))
        ]),
        const Divider(),
        ...kids,
      ]));

  Widget swatches(List<int> hex, int sel, ValueChanged<int> on) => Wrap(spacing: 10, runSpacing: 10, children: [
        for (var i = 0; i < hex.length; i++)
          GestureDetector(
              onTap: () => on(i),
              child: CircleAvatar(
                  backgroundColor: Color(hex[i]),
                  radius: 18,
                  child: sel == i ? const Icon(Icons.check, color: Colors.white) : null)),
      ]);

  Widget choice<T>(Map<T, String> m, T cur, ValueChanged<T> on) => Wrap(spacing: 6, runSpacing: 4, children: [
        for (final e in m.entries)
          ChoiceChip(label: Text(e.value), selected: cur == e.key, onSelected: (_) => on(e.key)),
      ]);

  Widget sw(String t, bool v, ValueChanged<bool> on, {String? sub}) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(t),
      subtitle: sub == null ? null : Text(sub, style: const TextStyle(fontSize: 12)),
      value: v,
      onChanged: on);

  Widget lbl(String t) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600)));

  Widget nav(IconData i, String t, Widget page) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
              icon: Icon(i),
              label: Text(t))));

  String ago(int ms) {
    if (ms == 0) return 'لم تتم بعد';
    final d = ((nowMs() - ms) / 86400000).floor();
    return d <= 0 ? 'اليوم' : 'منذ $d يوم';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: Live((_) => ListView(padding: const EdgeInsets.all(12), children: [
            sec('بيانات المحل', Icons.store, [
              const SizedBox(height: 8),
              tf(shopC, 'اسم المحل', onChanged: (v) => store.upd(() => store.shop = v)),
              tf(phoneC, 'رقم هاتف المحل', tel: true, onChanged: (v) => store.upd(() => store.shopPhone = v)),
              tf(addrC, 'العنوان', onChanged: (v) => store.upd(() => store.shopAddr = v)),
              tf(footC, 'عبارة أسفل الفواتير والملفات', onChanged: (v) => store.upd(() => store.footer = v)),
              tf(curC, 'اسم العملة', onChanged: (v) => store.upd(() => store.cur = v)),
              const Text('تظهر هذه البيانات في الفواتير وملفات PDF وExcel التي تشاركها.', style: TextStyle(fontSize: 12)),
            ]),
            sec('المظهر', Icons.palette, [
              lbl('لون التطبيق'),
              swatches(kAccHex, store.acc, (i) => store.upd(() => store.acc = i)),
              lbl('النمط'),
              choice<String>({'auto': 'تلقائي', 'light': 'فاتح', 'dark': 'داكن'}, store.theme,
                  (v) => store.upd(() => store.theme = v)),
              lbl('حجم الخط'),
              choice<int>({14: 'صغير', 16: 'متوسط', 18: 'كبير', 20: 'أكبر', 22: 'ضخم'}, store.fs.round(),
                  (v) => store.upd(() => store.fs = v.toDouble())),
              lbl('شكل الزوايا'),
              choice<int>({0: 'حادة', 1: 'متوسطة', 2: 'دائرية'}, store.rad, (v) => store.upd(() => store.rad = v)),
              sw('إظهار صور المنتجات في القوائم', store.showImgs, (v) => store.upd(() => store.showImgs = v)),
            ]),
            sec('ألوان العمليات والأسعار', Icons.color_lens, [
              lbl('لون العملية الجديدة (دين جديد / إيجار جديد)'),
              swatches(kOpHex, store.newCol, (i) => store.upd(() => store.newCol = i)),
              lbl('لون الاستلام (استلام دفعة / استلام معدات)'),
              swatches(kOpHex, store.recvCol, (i) => store.upd(() => store.recvCol = i)),
              lbl('لون سعر الأصناف'),
              choice<String>({'fixed': 'لون واحد أختاره', 'cat': 'حسب لون القسم'}, store.priceMode,
                  (v) => store.upd(() => store.priceMode = v)),
              if (store.priceMode == 'fixed') ...[
                const SizedBox(height: 8),
                swatches(kOpHex, store.priceCol, (i) => store.upd(() => store.priceCol = i)),
              ],
            ]),
            sec('الأقسام والعملاء', Icons.category, [
              const SizedBox(height: 8),
              nav(Icons.category, 'أقسام المخزون (إضافة وحذف وألوان)', const CatsPage()),
              nav(Icons.build, 'معدات الإيجار', const EquipPage()),
              nav(Icons.people, 'العملاء (تغيير الاسم والحذف)', const CustomersPage()),
            ]),
            sec('أسماء الأقسام في الشريط السفلي', Icons.edit_note, [
              const SizedBox(height: 8),
              tf(tnC[0], 'قسم البيع', onChanged: (v) => store.upd(() => store.tnSell = v.isEmpty ? 'بيع' : v)),
              tf(tnC[1], 'قسم المخزون', onChanged: (v) => store.upd(() => store.tnStock = v.isEmpty ? 'المخزون' : v)),
              tf(tnC[2], 'قسم الديون', onChanged: (v) => store.upd(() => store.tnDebt = v.isEmpty ? 'الديون' : v)),
              tf(tnC[3], 'قسم الإيجار', onChanged: (v) => store.upd(() => store.tnRent = v.isEmpty ? 'الإيجار' : v)),
              tf(tnC[4], 'قسم التقارير', onChanged: (v) => store.upd(() => store.tnRep = v.isEmpty ? 'التقارير' : v)),
            ]),
            sec('الأقسام الظاهرة والاختصارات', Icons.dashboard_customize, [
              sw('إظهار قسم المخزون', store.showStock, (v) => store.upd(() => store.showStock = v)),
              sw('إظهار قسم الديون', store.showDebt, (v) => store.upd(() => store.showDebt = v)),
              sw('إظهار قسم الإيجار', store.showRent, (v) => store.upd(() => store.showRent = v)),
              const Divider(),
              sw('شريط الاختصارات تحت البحث', store.showQuick, (v) => store.upd(() => store.showQuick = v)),
              sw('اختصار: تسجيل دين', store.qDebt, (v) => store.upd(() => store.qDebt = v)),
              sw('اختصار: إيجار جديد', store.qRent, (v) => store.upd(() => store.qRent = v)),
              sw('اختصار: إضافة صنف', store.qStock, (v) => store.upd(() => store.qStock = v)),
              sw('اختصار: بيع جديد (للقائمة فقط)', store.qSell, (v) => store.upd(() => store.qSell = v),
                  sub: 'الاختصارات المفعّلة تظهر أيضًا عند الضغط المطوّل على أيقونة التطبيق في الشاشة الرئيسية.'),
            ]),
            sec('المبيعات والمخزون', Icons.point_of_sale, [
              sw('البيع الآجل (دين) هو الخيار الافتراضي', store.defCredit, (v) => store.upd(() {
                    store.defCredit = v;
                    store.credit = v;
                  })),
              sw('عرض الفاتورة بعد كل عملية بيع', store.autoInvoice, (v) => store.upd(() => store.autoInvoice = v)),
              tf(lowC, 'حد التنبيه للكمية المنخفضة', isNum: true,
                  onChanged: (v) => store.upd(() => store.low = int.tryParse(v) ?? 0)),
            ]),
            sec('الإيجار', Icons.construction, [
              const SizedBox(height: 8),
              tf(daysC, 'أقل عدد أيام يُحسب للإيجار', isNum: true,
                  onChanged: (v) => store.upd(() => store.minDays = (int.tryParse(v) ?? 1).clamp(0, 30).toInt())),
            ]),
            sec('Google Drive: حفظ حقيقي ومزامنة', Icons.cloud_sync, [
              const SizedBox(height: 8),
              const Text(
                  'يرفع نسخة كاملة مباشرة إلى حسابك على Drive عبر رابط Google Script الخاص بك، ويؤكد لك نجاح الحفظ أو فشله. '
                  'اضغط «طريقة الإعداد» للحصول على الكود والخطوات (تتم مرة واحدة).',
                  style: TextStyle(fontSize: 12, height: 1.6)),
              const SizedBox(height: 10),
              tf(gsUrlC, 'رابط Google Script (ينتهي بـ exec)',
                  onChanged: (v) => store.upd(() => store.gsUrl = v.trim())),
              tf(gsKeyC, 'كلمة سر (اختياري، تطابق ما في الـScript)',
                  onChanged: (v) => store.upd(() => store.gsKey = v.trim())),
              Row(children: [
                Expanded(
                    child: FilledButton.icon(
                        onPressed: () => driveUploadUI(context),
                        icon: const Icon(Icons.cloud_upload),
                        label: const Text('نسخ إلى Drive'))),
                const SizedBox(width: 8),
                Expanded(
                    child: OutlinedButton.icon(
                        onPressed: () => driveRestoreUI(context),
                        icon: const Icon(Icons.cloud_download),
                        label: const Text('استعادة من Drive'))),
              ]),
              sw('رفع تلقائي إلى Drive بعد كل تعديل', store.gsAuto, (v) => store.upd(() => store.gsAuto = v),
                  sub: 'يرفع بعد نحو نصف دقيقة من آخر تعديل. الاستعادة على هاتف آخر تتم بزر «استعادة من Drive» (دمج).'),
              Text(
                  store.lastGs == 0 ? 'لم يتم أي رفع ناجح بعد' : 'آخر رفع ناجح: ${fd(store.lastGs)}',
                  style: TextStyle(fontSize: 12, color: store.lastGs == 0 ? Colors.grey : Colors.green.shade700)),
              if (store.gsErr.isNotEmpty)
                Text('آخر خطأ: ${store.gsErr}', style: const TextStyle(fontSize: 12, color: Colors.red)),
              TextButton.icon(
                  onPressed: () => showScriptHelp(context),
                  icon: const Icon(Icons.help_outline),
                  label: const Text('طريقة الإعداد + كود Script')),
            ]),
            sec('النسخ الاحتياطي والحفظ', Icons.cloud_upload, [
              sw('حفظ تلقائي على الهاتف', store.autoLocal, (v) => store.upd(() => store.autoLocal = v),
                  sub: 'يحفظ نسخة داخل التطبيق كل مدة تختارها، ويمكنك إيقافه متى شئت.'),
              sw('تذكير بالنسخ على Google Drive', store.driveRemind, (v) => store.upd(() => store.driveRemind = v)),
              if (store.autoLocal || store.driveRemind) ...[
                lbl('كل كم يوم'),
                choice<int>({1: 'يوميًا', 3: 'كل 3 أيام', 7: 'أسبوعيًا', 30: 'شهريًا'}, store.bkEvery,
                    (v) => store.upd(() => store.bkEvery = v)),
              ],
              if (store.autoLocal) ...[
                lbl('عدد النسخ المحلية المحفوظة'),
                choice<int>({3: '3', 7: '7', 14: '14', 30: '30'}, store.bkKeep, (v) => store.upd(() => store.bkKeep = v)),
              ],
              const SizedBox(height: 10),
              Text('آخر نسخة على Drive: ${ago(store.lastDrive)}', style: const TextStyle(fontSize: 12)),
              if (store.autoLocal) Text('آخر نسخة محلية: ${ago(store.lastBk)}', style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 10),
              FilledButton.icon(
                  onPressed: () => backupToDrive(context),
                  icon: const Icon(Icons.cloud_upload),
                  label: const Text('مشاركة نسخة (واتساب / Drive / غيره)')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                  onPressed: () => saveToPhone(context),
                  icon: const Icon(Icons.save_alt),
                  label: const Text('حفظ نسخة على الهاتف (اختر المكان)')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                  onPressed: () => restoreFromFile(context),
                  icon: const Icon(Icons.cloud_download),
                  label: const Text('استعادة من ملف (دمج أو استبدال)')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BackupsPage())),
                  icon: const Icon(Icons.folder_copy),
                  label: const Text('النسخ المحلية التلقائية')),
              const SizedBox(height: 14),
              const Text('النقل بين هاتفين', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QrSendPage())),
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('إرسال بياناتي برمز QR')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QrReceivePage())),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('استقبال بيانات برمز QR')),
              const SizedBox(height: 8),
              const Text(
                  'الحفظ على Drive يتم عبر قائمة المشاركة. النسخ المحلية التلقائية تحميك من تلف البيانات لكنها '
                  'تُحذف عند حذف التطبيق. رمز QR ينقل البيانات دون الصور، ويمكن نقل النسخة الكاملة بالمشاركة '
                  'ثم الاستعادة بالدمج.',
                  style: TextStyle(fontSize: 12)),
            ]),
            Panel(
                child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                    onPressed: () async {
                      if (await confirmDlg(context, 'سيتم حذف كل البيانات نهائيًا. متابعة؟')) store.wipe();
                    },
                    child: const Text('مسح كل البيانات'))),
          ])),
    );
  }
}

class BackupsPage extends StatefulWidget {
  const BackupsPage({super.key});
  @override
  State<BackupsPage> createState() => _BackupsPageState();
}

class _BackupsPageState extends State<BackupsPage> {
  List<File> files = [];

  Future<void> load() async {
    final l = await store.backups();
    if (mounted) setState(() => files = l);
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('النسخ المحلية')),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          FilledButton.icon(
              onPressed: () async {
                await store.localBackup();
                await load();
              },
              icon: const Icon(Icons.add),
              label: const Text('إنشاء نسخة محلية الآن')),
          const SizedBox(height: 10),
          if (files.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(20), child: Text('لا توجد نسخ محلية'))),
          for (final f in files)
            Panel(
                child: itemRow(
                    title: f.path.split('/').last,
                    sub: subText('${fd(f.lastModifiedSync().millisecondsSinceEpoch)} · ${(f.lengthSync() / 1024).round()} ك.ب'),
                    trail: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                          icon: const Icon(Icons.restore),
                          onPressed: () async {
                            try {
                              final s = await f.readAsString();
                              if (context.mounted) await applyBackup(context, s);
                            } catch (_) {
                              if (context.mounted) toast(context, 'الملف غير صالح');
                            }
                          }),
                      IconButton(icon: const Icon(Icons.share), onPressed: () => Share.shareXFiles([XFile(f.path)])),
                      IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            await f.delete();
                            await load();
                          }),
                    ]))),
        ]),
      );
}
