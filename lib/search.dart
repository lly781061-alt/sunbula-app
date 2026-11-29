import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'main.dart';
import 'store.dart';

/// One search box for stock, debts and rentals, with shortcuts to add new records.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final c = TextEditingController();
  String q = '';
  String scope = 'all'; // all | stock | debt | rent
  List<MapEntry<Product, double>>? imgRes;
  bool busy = false;

  Future<void> imageSearch(ImageSource src) async {
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 400, imageQuality: 60);
      if (x == null) return;
      setState(() => busy = true);
      final qs = await imgSigBytes(await x.readAsBytes());
      if (qs == null) {
        if (mounted) setState(() => busy = false);
        return;
      }
      final res = <MapEntry<Product, double>>[];
      for (final p in store.prods) {
        if (p.img.isEmpty) continue;
        final s = await imgSig(p.img);
        if (s != null) res.add(MapEntry(p, imgSim(qs, s)));
      }
      res.sort((a, b) => b.value.compareTo(a.value));
      if (!mounted) return;
      setState(() {
        imgRes = res.take(8).toList();
        busy = false;
      });
    } catch (_) {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> photoSheet() async {
    final src = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (ctx) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  leading: const Icon(Icons.photo_camera),
                  title: const Text('التقاط صورة'),
                  onTap: () => Navigator.pop(ctx, ImageSource.camera)),
              ListTile(
                  leading: const Icon(Icons.photo_library),
                  title: const Text('اختيار من المعرض'),
                  onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
            ])));
    if (src != null) await imageSearch(src);
  }

  Widget chip(String key, String label) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: ChoiceChip(label: Text(label), selected: scope == key, onSelected: (_) => setState(() => scope = key)));

  @override
  Widget build(BuildContext context) {
    final qq = q.trim();
    final has = qq.isNotEmpty;
    final prods = has && (scope == 'all' || scope == 'stock')
        ? rankBy(store.prods, qq, (p) => '${p.name} ${p.cat}').take(30).toList()
        : <Product>[];
    final custs = has && (scope == 'all' || scope == 'debt')
        ? rankBy(store.customers, qq,
                (n) => '$n ${store.phoneOf(n)} ${(store.debts[n] ?? []).map((e) => e.note).join(' ')}')
            .take(30)
            .toList()
        : <String>[];
    final rents = has && (scope == 'all' || scope == 'rent')
        ? rankBy(store.rentals.reversed.toList(), qq, (r) => '${r.cust} ${r.name} ${r.phone} ${r.note}')
            .take(30)
            .toList()
        : <Rental>[];
    final nothing = has && prods.isEmpty && custs.isEmpty && rents.isEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('البحث الشامل')),
      body: Live((_) => ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: c,
                      autofocus: true,
                      onChanged: (v) => setState(() => q = v),
                      decoration: InputDecoration(
                          hintText: 'اكتب حرفًا أو كلمة...',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: q.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    c.clear();
                                    setState(() => q = '');
                                  }),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(rad()))))),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                  tooltip: 'بحث بالصورة', icon: const Icon(Icons.photo_camera), onPressed: photoSheet),
            ]),
            QuickBar(name: qq),
            const SizedBox(height: 8),
            SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  chip('all', 'الكل'),
                  chip('stock', 'الأصناف'),
                  chip('debt', 'الديون'),
                  chip('rent', 'الإيجار'),
                ])),
            if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
            if (imgRes != null) ...[
              secTitle('نتائج البحث بالصورة (تقريبية)'),
              if (imgRes!.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text('لا توجد أصناف لها صور. أضف صورة للصنف عند تعديله ليظهر هنا.')),
              for (final e in imgRes!)
                Panel(
                    onTap: () => editProduct(context, p: e.key),
                    child: itemRow(
                        lead: prodAvatar(e.key),
                        title: e.key.name,
                        sub: subText('تشابه ${(e.value * 100).round()}%'),
                        trail: priceText(e.key))),
              TextButton(onPressed: () => setState(() => imgRes = null), child: const Text('إخفاء نتائج الصورة')),
            ],
            if (!has && imgRes == null)
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                      'يبحث في الأصناف والأقسام والديون والإيجار بالاسم أو الهاتف أو الملاحظة، '
                      'ويقبل كلمة ناقصة أو مشابهة. اضغط 📷 للبحث عن صنف بصورته.',
                      style: TextStyle(height: 1.7))),
            if (nothing)
              Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('لا توجد نتائج لـ «$qq». يمكنك إضافته مباشرة من الاختصارات أعلاه.',
                      style: const TextStyle(height: 1.7))),
            if (prods.isNotEmpty) ...[
              secTitle('الأصناف (${prods.length})'),
              for (final p in prods)
                Panel(
                    stripe: p.cat.isEmpty ? null : catColor(p.cat),
                    onTap: () => editProduct(context, p: p),
                    child: itemRow(
                        lead: prodAvatar(p),
                        title: p.name,
                        sub: Row(children: [subText(p.cat.isEmpty ? '' : '${p.cat} · '), qtyText(p)]),
                        trail: Row(mainAxisSize: MainAxisSize.min, children: [
                          priceText(p),
                          IconButton(
                              tooltip: 'أضف للفاتورة',
                              icon: const Icon(Icons.add_shopping_cart),
                              onPressed: () {
                                final e = store.addToCart(p);
                                toast(context, e ?? 'أُضيف إلى الفاتورة');
                              }),
                        ]))),
            ],
            if (custs.isNotEmpty) ...[
              secTitle('العملاء والديون (${custs.length})'),
              for (final n in custs)
                Panel(
                    stripe: store.bal(n) > 0 ? opNew() : Colors.green,
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DebtDetail(n))),
                    child: itemRow(
                        lead: store.imgOf(n).isEmpty
                            ? CircleAvatar(backgroundColor: opNew().withAlpha(40), child: Icon(Icons.person, color: opNew()))
                            : thumb(store.imgOf(n)),
                        title: n,
                        sub: subText(store.phoneOf(n).isEmpty ? 'بلا هاتف' : store.phoneOf(n)),
                        trail: Text(store.bal(n) > 0 ? fm(store.bal(n)) : 'مسدَّد',
                            style: const TextStyle(fontWeight: FontWeight.w800)))),
            ],
            if (rents.isNotEmpty) ...[
              secTitle('الإيجار (${rents.length})'),
              for (final r in rents)
                Panel(
                    stripe: r.ret == null ? opNew() : opRecv(),
                    onTap: () => r.ret == null ? returnDialog(context, r) : histDialog(context, r),
                    child: itemRow(
                        title: '${r.cust} · ${r.name} × ${r.qty}',
                        sub: Wrap(spacing: 10, children: [
                          dateTag(r.start, opNew(), prefix: 'الإيجار: '),
                          if (r.ret != null) dateTag(r.ret!, opRecv(), prefix: 'التسليم: '),
                        ]),
                        trail: Text(r.ret == null ? 'قيد الإيجار' : 'مُسلَّم',
                            style: TextStyle(fontWeight: FontWeight.w700, color: r.ret == null ? opNew() : opRecv())))),
            ],
            const SizedBox(height: 30),
          ])),
    );
  }
}
