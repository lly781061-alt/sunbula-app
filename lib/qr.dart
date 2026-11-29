import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'main.dart';
import 'store.dart';

const _chunk = 420;

/// Shows the data as a loop of QR codes (no photos) for another phone to scan.
class QrSendPage extends StatefulWidget {
  const QrSendPage({super.key});
  @override
  State<QrSendPage> createState() => _QrSendPageState();
}

class _QrSendPageState extends State<QrSendPage> {
  late final List<String> frames;
  int i = 0;
  int ms = 600;
  bool paused = false;
  Timer? t;

  @override
  void initState() {
    super.initState();
    final data = store.exportCompact();
    final id = Random().nextInt(0xFFFF).toRadixString(16);
    final parts = <String>[];
    for (var k = 0; k < data.length; k += _chunk) {
      parts.add(data.substring(k, min(k + _chunk, data.length)));
    }
    frames = [for (var k = 0; k < parts.length; k++) 'SPQ1|$id|$k|${parts.length}|${parts[k]}'];
    _start();
  }

  void _start() {
    t?.cancel();
    t = Timer.periodic(Duration(milliseconds: ms), (_) {
      if (!paused && mounted) setState(() => i = (i + 1) % frames.length);
    });
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = min(MediaQuery.of(context).size.width - 48, 380.0);
    return Scaffold(
      appBar: AppBar(title: const Text('إرسال برمز QR')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
            'على الهاتف الآخر افتح التطبيق ثم الإعدادات ثم «استقبال بيانات برمز QR» ووجّه الكاميرا نحو هذه الشاشة '
            'حتى يكتمل الشريط. الرمز يتغير تلقائيًا، فأبقِ الهاتفين ثابتين.',
            style: TextStyle(height: 1.7)),
        const SizedBox(height: 16),
        Center(
            child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: QrImageView(
                    data: frames[i],
                    version: QrVersions.auto,
                    size: size,
                    errorCorrectionLevel: QrErrorCorrectLevel.L,
                    backgroundColor: Colors.white))),
        const SizedBox(height: 12),
        Center(child: Text('الإطار ${i + 1} من ${frames.length}', style: const TextStyle(fontWeight: FontWeight.w700))),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: (i + 1) / frames.length),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: OutlinedButton.icon(
                  onPressed: () {
                    setState(() => ms = min(1500, ms + 200));
                    _start();
                  },
                  icon: const Icon(Icons.slow_motion_video),
                  label: const Text('أبطأ'))),
          const SizedBox(width: 8),
          Expanded(
              child: OutlinedButton.icon(
                  onPressed: () {
                    setState(() => ms = max(250, ms - 200));
                    _start();
                  },
                  icon: const Icon(Icons.fast_forward),
                  label: const Text('أسرع'))),
        ]),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('إيقاف مؤقت'),
            value: paused,
            onChanged: (v) => setState(() => paused = v)),
        const Text('الصور لا تُنقل برمز QR. لنقل الصور استخدم «حفظ على Drive» ثم «استعادة بالدمج».',
            style: TextStyle(fontSize: 12)),
      ]),
    );
  }
}

/// Scans the loop of QR codes from another phone and imports the data.
class QrReceivePage extends StatefulWidget {
  const QrReceivePage({super.key});
  @override
  State<QrReceivePage> createState() => _QrReceivePageState();
}

class _QrReceivePageState extends State<QrReceivePage> {
  String? session;
  int total = 0;
  final got = <int, String>{};
  bool done = false;

  void _onCode(String v) {
    if (done || !v.startsWith('SPQ1|')) return;
    final p = v.split('|');
    if (p.length < 5) return;
    final id = p[1];
    final idx = int.tryParse(p[2]);
    final n = int.tryParse(p[3]);
    if (idx == null || n == null || n <= 0) return;
    final data = p.sublist(4).join('|');
    if (session != id) {
      session = id;
      total = n;
      got.clear();
    }
    if (!got.containsKey(idx)) {
      got[idx] = data;
      if (mounted) setState(() {});
    }
    if (got.length == total) _finish();
  }

  Future<void> _finish() async {
    done = true;
    final b = StringBuffer();
    for (var k = 0; k < total; k++) {
      b.write(got[k] ?? '');
    }
    if (!mounted) return;
    final mode = await askRestoreMode(context);
    if (!mounted) return;
    if (mode == null) {
      setState(() {
        done = false;
        got.clear();
        session = null;
        total = 0;
      });
      return;
    }
    try {
      store.importCompact(b.toString(), merge: mode == 'merge');
      toast(context, 'تم استقبال البيانات');
      Navigator.pop(context);
    } catch (_) {
      toast(context, 'تعذر قراءة البيانات، أعد المحاولة');
      setState(() {
        done = false;
        got.clear();
        session = null;
        total = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('استقبال برمز QR')),
        body: Column(children: [
          Expanded(
              child: MobileScanner(onDetect: (cap) {
            for (final b in cap.barcodes) {
              final v = b.rawValue;
              if (v != null) _onCode(v);
            }
          })),
          Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Text(total == 0 ? 'وجّه الكاميرا نحو رمز QR على الهاتف الآخر' : 'تم استلام ${got.length} من $total',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: total == 0 ? 0 : got.length / total),
              ])),
        ]),
      );
}
