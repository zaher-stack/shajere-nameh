import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

/// صفحهٔ کراپ مربعی عکس پروفایل:
/// عکس داخل قاب مربعی نمایش داده می‌شود؛ کاربر می‌تواند جابه‌جا و
/// بزرگ‌نمایی کند و در نهایت همان ناحیهٔ دیده‌شده به‌عنوان عکس ذخیره شود.
class CropScreen extends StatefulWidget {
  final String filePath;
  const CropScreen({super.key, required this.filePath});

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  final TransformationController _ctrl = TransformationController();
  img.Image? _src;
  double _vp = 0; // اندازهٔ قاب مربعی (در build محاسبه و ذخیره می‌شود)

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = await File(widget.filePath).readAsBytes();
      final src = img.decodeImage(bytes);
      if (!mounted) return;
      setState(() => _src = src);
    } catch (_) {
      if (mounted) Navigator.pop(context, null);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// ناحیهٔ دیده‌شده را از ماتریس InteractiveViewer استخراج و کراپ می‌کند
  Future<void> _confirm() async {
    final src = _src;
    final vp = _vp;
    if (src == null || vp <= 0) {
      Navigator.pop(context, null);
      return;
    }
    try {
      // ماتریس: مختصات فرزند → مختصات viewport؛ معکوس، ناحیهٔ دید را می‌دهد
      final inv = _ctrl.value.inverted;
      final r = MatrixUtils.transformRect(inv, Rect.fromLTWH(0, 0, vp, vp));
      // نقشهٔ FittedBox (BoxFit.cover، وسط‌چین) داخل جعبهٔ vp×vp
      final k = math.max(vp / src.width, vp / src.height);
      final offX = (vp - src.width * k) / 2;
      final offY = (vp - src.height * k) / 2;
      var sx = (r.left - offX) / k;
      var sy = (r.top - offY) / k;
      var ss = r.width / k;
      sx = sx.clamp(0, src.width - 1).toDouble();
      sy = sy.clamp(0, src.height - 1).toDouble();
      ss = math.min(ss, math.min(src.width - sx, src.height - sy));
      var out = img.copyCrop(src,
          x: sx.round(),
          y: sy.round(),
          width: math.max(1, ss.round()),
          height: math.max(1, ss.round()));
      if (out.width > 1024) {
        out = img.copyResize(out,
            width: 1024, height: 1024, interpolation: img.Interpolation.linear);
      }
      final jpg = img.encodeJpg(out, quality: 88);
      final tmp = File(
          '${Directory.systemTemp.path}/crop_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await tmp.writeAsBytes(jpg, flush: true);
      if (mounted) Navigator.pop(context, tmp.path);
    } catch (_) {
      if (mounted) Navigator.pop(context, null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final src = _src;
    final screen = MediaQuery.of(context).size;
    _vp = math.min(screen.width - 48, screen.height * 0.62);
    return Scaffold(
      backgroundColor: const Color(0xFF101418),
      appBar: AppBar(
        backgroundColor: const Color(0xFF101418),
        foregroundColor: Colors.white,
        title: const Text('کادر عکس را تنظیم کنید',
            style: TextStyle(fontSize: 15)),
        actions: [
          TextButton(
            onPressed: src == null ? null : _confirm,
            child: const Text('تأیید',
                style: TextStyle(
                    color: Color(0xFF7ED9A8), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: src == null
          ? const Center(
              child: CircularProgressIndicator(color: Colors.white70))
          : Column(
              children: [
                const SizedBox(height: 10),
                const Text(
                    'عکس را جابه‌جا کنید و با دو انگشت بزرگ‌نمایی کنید؛\nهمین ناحیهٔ داخل قاب، عکس پروفایل می‌شود.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 14),
                Expanded(
                  child: Center(
                    child: SizedBox(
                      width: _vp,
                      height: _vp,
                      child: Stack(
                        children: [
                          InteractiveViewer(
                            transformationController: _ctrl,
                            constrained: true,
                            minScale: 1,
                            maxScale: 5,
                            boundaryBehavior:
                                BoundaryBehavior.clamp,
                            child: SizedBox(
                              width: _vp,
                              height: _vp,
                              child: ClipRect(
                                child: FittedBox(
                                  fit: BoxFit.cover,
                                  child: Image.file(
                                    File(widget.filePath),
                                    width: src.width.toDouble(),
                                    height: src.height.toDouble(),
                                    filterQuality: FilterQuality.medium,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // قاب راهنمای مربعی + خطوط سوم‌ها
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _FramePainter(vp: _vp),
                              size: Size(_vp, _vp),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 26),
              ],
            ),
    );
  }
}

class _FramePainter extends CustomPainter {
  final double vp;
  _FramePainter({required this.vp});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawRect(Offset.zero & size, paint);
    final guide = Paint()
      ..color = Colors.white.withOpacity(0.3)
      ..strokeWidth = 0.8;
    for (var i = 1; i <= 2; i++) {
      final f = i / 3;
      canvas.drawLine(Offset(size.width * f, 0),
          Offset(size.width * f, size.height), guide);
      canvas.drawLine(Offset(0, size.height * f),
          Offset(size.width, size.height * f), guide);
    }
  }

  @override
  bool shouldRepaint(covariant _FramePainter old) => old.vp != vp;
}
