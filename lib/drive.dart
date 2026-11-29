import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'main.dart';
import 'store.dart';

/// Code the user pastes in script.google.com. It stores the backup in their own Drive.
const kScriptCode = r'''var KEY = '';

function ok_(e) {
  return !KEY || (e.parameter && e.parameter.k === KEY);
}

function save_(name, data) {
  var it = DriveApp.getFilesByName(name);
  if (it.hasNext()) {
    it.next().setContent(data);
  } else {
    DriveApp.createFile(name, data, MimeType.PLAIN_TEXT);
  }
}

function doPost(e) {
  if (!ok_(e)) return ContentService.createTextOutput('forbidden');
  var data = e.postData.contents;
  save_('shop-pro-backup.json', data);
  var d = Utilities.formatDate(new Date(), 'Asia/Baghdad', 'yyyy-MM-dd');
  save_('shop-pro-backup-' + d + '.json', data);
  return ContentService.createTextOutput(JSON.stringify({ok: true}))
    .setMimeType(ContentService.MimeType.JSON);
}

function doGet(e) {
  if (!ok_(e)) return ContentService.createTextOutput('forbidden');
  var it = DriveApp.getFilesByName('shop-pro-backup.json');
  if (!it.hasNext()) return ContentService.createTextOutput('{}');
  return ContentService.createTextOutput(it.next().getBlob().getDataAsString());
}
''';

class DriveRes {
  final String? data, err;
  DriveRes({this.data, this.err});
}

Uri _uri() {
  final u = Uri.parse(store.gsUrl.trim());
  final p = Map<String, String>.from(u.queryParameters);
  if (store.gsKey.trim().isNotEmpty) p['k'] = store.gsKey.trim();
  return u.replace(queryParameters: p.isEmpty ? null : p);
}

// Apps Script answers a POST with a 302 redirect; the result is read from the redirect target.
Future<http.Response> _follow(http.Response r) async {
  var res = r;
  var n = 0;
  while ([301, 302, 303, 307, 308].contains(res.statusCode) && res.headers['location'] != null && n < 5) {
    res = await http.get(Uri.parse(res.headers['location']!)).timeout(const Duration(seconds: 90));
    n++;
  }
  return res;
}

String _bodyOf(http.Response r) => utf8.decode(r.bodyBytes, allowMalformed: true);

/// Uploads the full backup to the user's Drive. Returns null on success, otherwise an error message.
Future<String?> driveUpload() async {
  if (store.gsUrl.trim().isEmpty) return 'ضع رابط Google Script أولًا';
  try {
    final r = await http
        .post(_uri(), headers: {'Content-Type': 'text/plain; charset=utf-8'}, body: store.exportJson())
        .timeout(const Duration(seconds: 120));
    final res = await _follow(r);
    final b = _bodyOf(res);
    if (res.statusCode == 200 && b.contains('"ok":true')) {
      store.markGs();
      return null;
    }
    if (b.contains('forbidden')) return 'كلمة السر غير مطابقة لما في الـScript';
    return 'ردّ غير متوقع من Google (${res.statusCode}). تأكد أن الـScript منشور لـ «أي شخص» وأن الرابط ينتهي بـ exec';
  } catch (_) {
    return 'تعذر الاتصال. تحقق من الإنترنت ومن صحة الرابط';
  }
}

Future<DriveRes> driveDownload() async {
  if (store.gsUrl.trim().isEmpty) return DriveRes(err: 'ضع رابط Google Script أولًا');
  try {
    final r = await http.get(_uri()).timeout(const Duration(seconds: 120));
    final res = await _follow(r);
    final b = _bodyOf(res).trim();
    if (res.statusCode != 200) return DriveRes(err: 'ردّ غير متوقع من Google (${res.statusCode})');
    if (b.contains('forbidden')) return DriveRes(err: 'كلمة السر غير مطابقة لما في الـScript');
    if (b.isEmpty || b == '{}') return DriveRes(err: 'لا توجد نسخة في Drive بعد. اضغط «نسخ إلى Drive» أولًا');
    if (!b.startsWith('{')) return DriveRes(err: 'الرد ليس نسخة صالحة. تأكد من الرابط ومن نشر الـScript');
    return DriveRes(data: b);
  } catch (_) {
    return DriveRes(err: 'تعذر الاتصال. تحقق من الإنترنت ومن صحة الرابط');
  }
}

Future<void> driveUploadUI(BuildContext c) async {
  toast(c, 'جارٍ الرفع إلى Drive...');
  final e = await driveUpload();
  if (!c.mounted) return;
  ScaffoldMessenger.of(c).hideCurrentSnackBar();
  if (e == null) {
    toast(c, '✅ تم الحفظ في Drive (ملف shop-pro-backup.json)');
  } else {
    store.setGsErr(e);
    showDialog(
        context: c,
        builder: (ctx) => AlertDialog(
              title: const Text('لم يتم الحفظ في Drive'),
              content: Text(e),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
                FilledButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      showScriptHelp(c);
                    },
                    child: const Text('طريقة الإعداد')),
              ],
            ));
  }
}

Future<void> driveRestoreUI(BuildContext c) async {
  toast(c, 'جارٍ القراءة من Drive...');
  final r = await driveDownload();
  if (!c.mounted) return;
  ScaffoldMessenger.of(c).hideCurrentSnackBar();
  if (r.err != null) {
    toast(c, r.err!);
    return;
  }
  await applyBackup(c, r.data!);
}

void showScriptHelp(BuildContext c) => showDialog(
    context: c,
    builder: (ctx) => AlertDialog(
          title: const Text('ربط Google Drive'),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
                '١) افتح script.google.com بحساب Google الذي تريد الحفظ عليه، واضغط «مشروع جديد».\n'
                '٢) احذف كل ما فيه، ثم اضغط «نسخ الكود» أدناه والصقه.\n'
                '٣) (اختياري) اكتب كلمة سر بين علامتي الاقتباس بجانب KEY، واكتب الكلمة نفسها في التطبيق.\n'
                '٤) اضغط «نشر» ثم «عملية نشر جديدة»، النوع: «تطبيق ويب»، «تنفيذ باسم: أنا»، '
                '«من لديه حق الوصول: أي شخص»، ثم «نشر».\n'
                '٥) اضغط «تفويض الوصول» ووافق على الأذونات. إذا ظهر تحذير «لم يتم التحقق» فاختر «متقدم» ثم «الانتقال».\n'
                '٦) انسخ «عنوان URL لتطبيق الويب» (ينتهي بـ exec) والصقه في خانة الرابط داخل التطبيق.\n'
                '٧) اضغط «نسخ إلى Drive الآن»، وسترى الملف في Drive باسم shop-pro-backup.json.',
                style: TextStyle(height: 1.8)),
            const SizedBox(height: 10),
            FilledButton.icon(
                onPressed: () async {
                  await Clipboard.setData(const ClipboardData(text: kScriptCode));
                  if (ctx.mounted) toast(ctx, 'تم نسخ الكود');
                },
                icon: const Icon(Icons.copy),
                label: const Text('نسخ الكود')),
            const SizedBox(height: 10),
            Container(
                padding: const EdgeInsets.all(8),
                color: Colors.black12,
                child: const SelectableText(kScriptCode,
                    textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11, fontFamily: 'monospace'))),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
        ));
