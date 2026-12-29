import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../chat.dart';
import '../chat_transport.dart';
import '../data.dart';
import '../media_download.dart';
import '../privacy.dart';
import '../profile_photos.dart';
import '../session.dart';
import '../voting.dart';

/// پالت دقیق تلگرام — هماهنگ با پیش‌نمایش تأییدشده (`telegram-chat-preview.html`)
class TelegramPalette {
  final bool dark;
  final bool purple;
  const TelegramPalette({this.dark = false, this.purple = false});

  Color get brand => purple
      ? (dark ? const Color(0xFF8774E1) : const Color(0xFF766AC8))
      : const Color(0xFF2AABEE);
  Color get brandDeep => purple ? const Color(0xFF574BA3) : const Color(0xFF0088CC);
  Color get brandSoft => brand.withValues(alpha: dark ? 0.22 : 0.12);

  Color get surface => dark ? const Color(0xFF17212B) : Colors.white;
  Color get surfaceSoft => dark ? const Color(0xFF0E1621) : const Color(0xFFF4F4F5);
  Color get surfaceHover => dark ? const Color(0xFF202B36) : const Color(0xFFF1F3F5);
  Color get activeTile => dark
      ? (purple ? const Color(0xFF766AC8) : const Color(0xFF2B5278))
      : (purple ? const Color(0xFF766AC8) : const Color(0xFF3390EC));

  Color get border => dark ? const Color(0xFF101921) : const Color(0xFFDFE1E5);
  Color get borderSubtle => dark ? const Color(0xFF1F2C3A) : const Color(0xFFEFF0F1);

  Color get text => dark ? const Color(0xFFF5F5F5) : const Color(0xFF1F2328);
  Color get textStrong => dark ? Colors.white : Colors.black;
  Color get muted => dark ? const Color(0xFF7F91A4) : const Color(0xFF707579);
  Color get soft => dark ? const Color(0xFF5C6F82) : const Color(0xFF9AA2A8);

  Color get chatGradTop => dark
      ? const Color(0xFF0E1621)
      : (purple ? const Color(0xFFE5E0F4) : const Color(0xFFDCEAD3));
  Color get chatGradBottom => dark
      ? const Color(0xFF0B121B)
      : (purple ? const Color(0xFFD4CCE8) : const Color(0xFFC8DFC2));
  Color get doodleColor => dark
      ? Colors.white.withValues(alpha: 0.045)
      : (purple
          ? const Color(0xFF5E5296).withValues(alpha: 0.10)
          : const Color(0xFF4B6B4D).withValues(alpha: 0.14));

  Color get outBubble => dark
      ? (purple ? const Color(0xFF766AC8) : const Color(0xFF2B5278))
      : (purple ? const Color(0xFFEFEAFD) : const Color(0xFFEFFDDE));
  Color get outMeta => dark
      ? (purple ? const Color(0xFFDCD7F7) : const Color(0xFF7EB2E6))
      : (purple ? const Color(0xFF766AC8) : const Color(0xFF4FAE4E));
  Color get inBubble => dark ? const Color(0xFF182533) : Colors.white;
  Color get inMeta => dark ? const Color(0xFF6E8599) : const Color(0xFF707579);

  Color get sysPill => dark
      ? const Color(0xFF1D2C3A).withValues(alpha: 0.85)
      : const Color(0xFF466046).withValues(alpha: 0.44);

  Color get replyAccent => dark
      ? (purple ? const Color(0xFFC7B8FF) : const Color(0xFF5FA8E6))
      : (purple ? const Color(0xFF766AC8) : const Color(0xFF2AABEE));

  Color get unread => dark ? const Color(0xFF2AABEE) : const Color(0xFF4FAE4E);
  Color get unreadMuted => dark ? const Color(0xFF3E546A) : const Color(0xFFB0B6BC);
  Color get online => const Color(0xFF4FAE4E);
  Color get danger => const Color(0xFFE53935);
  Color get warning => const Color(0xFFF59E0B);

  Color get reactInBg => dark ? const Color(0xFF203142) : const Color(0xFFEEF5FA);
  Color get reactOutBg => dark
      ? Colors.white.withValues(alpha: 0.16)
      : (purple ? const Color(0xFFE4DCFA) : const Color(0xFFE1F2D3));

  static const senderPalette = [
    Color(0xFFE17076),
    Color(0xFFEDA86C),
    Color(0xFFA695E7),
    Color(0xFF7BC862),
    Color(0xFF65AADD),
    Color(0xFFEE7AAE),
    Color(0xFF6EC9CB),
  ];

  static Color senderColor(String key) {
    var h = 0;
    for (final c in key.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return senderPalette[h % senderPalette.length];
  }

  static List<Color> gradientFor(String key) {
    const pairs = [
      [Color(0xFF2AABEE), Color(0xFF0088CC)],
      [Color(0xFFEC4899), Color(0xFFBE185D)],
      [Color(0xFF10B981), Color(0xFF047857)],
      [Color(0xFFF59E0B), Color(0xFFB45309)],
      [Color(0xFF8B5CF6), Color(0xFF6D28D9)],
      [Color(0xFF06B6D4), Color(0xFF0284C7)],
      [Color(0xFFEF4444), Color(0xFFB91C1C)],
    ];
    var h = 0;
    for (final c in key.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return pairs[h % pairs.length];
  }
}

/// الگوی والپیپر دودل تلگرام — یک کاشی ۱۶۰×۱۶۰ فقط یک‌بار ضبط (ui.Picture) و کش می‌شود
class TelegramDoodlePainter extends CustomPainter {
  final Color color;
  TelegramDoodlePainter({required this.color});

  static const double _tile = 160.0;
  static final Map<int, ui.Picture> _tileCache = {};

  static ui.Picture _getTile(Color color) {
    final key = color.toARGB32();
    final existing = _tileCache[key];
    if (existing != null) return existing;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // موشک کاغذی تلگرام
    final plane = Path()
      ..moveTo(18, 26)
      ..lineTo(42, 17)
      ..lineTo(35, 38)
      ..lineTo(29, 30)
      ..close();
    canvas.drawPath(plane, stroke);

    // قلب کوچک
    final heart = Path()
      ..moveTo(115, 48)
      ..cubicTo(100, 36, 102, 22, 115, 30)
      ..cubicTo(128, 22, 130, 36, 115, 48);
    canvas.drawPath(heart, stroke);

    // ستاره
    const cx = 64.0, cy = 108.0;
    final star = Path();
    for (int i = 0; i < 10; i++) {
      final r = i.isEven ? 11.0 : 5.0;
      final a = -pi / 2 + i * pi / 5;
      final px = cx + r * cos(a);
      final py = cy + r * sin(a);
      if (i == 0) {
        star.moveTo(px, py);
      } else {
        star.lineTo(px, py);
      }
    }
    star.close();
    canvas.drawPath(star, stroke);

    // حباب پیام
    final bubble = RRect.fromRectAndRadius(
      const Rect.fromLTWH(110, 106, 28, 20),
      const Radius.circular(6),
    );
    canvas.drawRRect(bubble, stroke);
    canvas.drawCircle(const Offset(118, 116), 1.6, stroke);
    canvas.drawCircle(const Offset(124, 116), 1.6, stroke);
    canvas.drawCircle(const Offset(130, 116), 1.6, stroke);

    // شکلک ساده
    canvas.drawCircle(const Offset(26, 126), 10, stroke);
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(26, 126), radius: 5.5),
      0.3,
      pi - 0.6,
      false,
      stroke,
    );

    final pic = recorder.endRecording();
    if (_tileCache.length >= 6) {
      final first = _tileCache.keys.first;
      _tileCache.remove(first)?.dispose();
    }
    _tileCache[key] = pic;
    return pic;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final pic = _getTile(color);
    for (double y = 0; y < size.height + _tile; y += _tile) {
      for (double x = 0; x < size.width + _tile; x += _tile) {
        canvas.save();
        canvas.translate(x, y);
        canvas.drawPicture(pic);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant TelegramDoodlePainter old) => old.color != color;
}

/// آواتار گرادیانی سبک تلگرام
class TelegramAvatar extends StatelessWidget {
  final String seed;
  final String label;
  final String? personId;
  final double size;
  final bool online;
  final IconData? icon;
  final List<Color>? colors;
  final Color? borderColor;

  const TelegramAvatar({
    super.key,
    required this.seed,
    required this.label,
    this.personId,
    this.size = 46,
    this.online = false,
    this.icon,
    this.colors,
    this.borderColor,
  });

  Widget _initialCircle(List<Color> g, String init) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: g,
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
          ),
        ),
        alignment: Alignment.center,
        child: icon != null
            ? Icon(icon, color: Colors.white, size: size * 0.48)
            : Text(
                init,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: size * 0.40,
                ),
              ),
      );

  @override
  Widget build(BuildContext context) {
    final g = colors ?? TelegramPalette.gradientFor(seed);
    final init = label.trim().isEmpty
        ? '؟'
        : label.trim().characters.take(1).toString();
    final pid = (personId ?? '').trim();

    Widget circle = _initialCircle(g, init);
    if (icon == null && pid.isNotEmpty) {
      final px = (size * MediaQuery.devicePixelRatioOf(context))
          .round()
          .clamp(32, 256);
      circle = ValueListenableBuilder<int>(
        valueListenable: ProfilePhotos.version,
        builder: (_, __, ___) {
          final mem = ProfilePhotos.memBytesFor(pid);
          if (mem != null && mem.isNotEmpty) {
            return ClipOval(
              child: Image.memory(
                mem,
                width: size,
                height: size,
                cacheWidth: px,
                cacheHeight: px,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => _initialCircle(g, init),
              ),
            );
          }
          final url = ProfilePhotos.urlFor(pid);
          if (url != null && url.isNotEmpty) {
            return ClipOval(
              child: Image.network(
                url,
                width: size,
                height: size,
                cacheWidth: px,
                cacheHeight: px,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => _initialCircle(g, init),
              ),
            );
          }
          return _initialCircle(g, init);
        },
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          circle,
          if (online)
            Positioned(
              left: 0,
              bottom: 0,
              child: Container(
                width: size * 0.28,
                height: size * 0.28,
                decoration: BoxDecoration(
                  color: const Color(0xFF4FAE4E),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: borderColor ?? Colors.white,
                    width: 2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// متن غنی تلگرام: **ضخیم**، `کد`، ||مخفی Spoiler||، لینک، @منشن، #هشتگ و هایلایت جستجو
class TelegramRichText extends StatefulWidget {
  final String text;
  final TelegramPalette p;
  final bool mine;
  final String query;
  const TelegramRichText({
    super.key,
    required this.text,
    required this.p,
    required this.mine,
    this.query = '',
  });

  @override
  State<TelegramRichText> createState() => _TelegramRichTextState();
}

class _TelegramRichTextState extends State<TelegramRichText> {
  final Set<int> _revealed = {};

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(
      fontFamily: 'Vazirmatn',
      fontSize: 14.5,
      fontWeight: FontWeight.w500,
      height: 1.48,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: widget.mine && widget.p.dark
          ? Colors.white
          : (widget.p.dark ? const Color(0xFFF1F5F9) : const Color(0xFF111827)),
    );
    final linkColor = widget.mine && widget.p.dark
        ? const Color(0xFFB5E0FF)
        : widget.p.brand;

    final pattern = RegExp(
      r'(\|\|.+?\|\|)|(\*\*.+?\*\*)|(`[^`]+`)|(https?://\S+)|([@#][\u0600-\u06FF\w_]+)',
    );
    final spans = <InlineSpan>[];
    var pos = 0;
    var spoilerIdx = 0;

    void addPlain(String chunk) {
      if (chunk.isEmpty) return;
      final q = widget.query.trim();
      if (q.isEmpty) {
        spans.add(TextSpan(text: chunk));
        return;
      }
      final lower = chunk.toLowerCase();
      final lq = q.toLowerCase();
      var start = 0;
      while (true) {
        final hit = lower.indexOf(lq, start);
        if (hit < 0) {
          spans.add(TextSpan(text: chunk.substring(start)));
          break;
        }
        if (hit > start) spans.add(TextSpan(text: chunk.substring(start, hit)));
        spans.add(TextSpan(
          text: chunk.substring(hit, hit + q.length),
          style: const TextStyle(
            backgroundColor: Color(0xFFFFEB3B),
            color: Colors.black,
            fontWeight: FontWeight.bold,
          ),
        ));
        start = hit + q.length;
      }
    }

    for (final m in pattern.allMatches(widget.text)) {
      if (m.start > pos) addPlain(widget.text.substring(pos, m.start));
      final token = m.group(0)!;
      if (token.startsWith('||') && token.endsWith('||')) {
        final idx = spoilerIdx++;
        final shown = _revealed.contains(idx);
        final inner = token.substring(2, token.length - 2);
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: GestureDetector(
            onTap: () => setState(() {
              shown ? _revealed.remove(idx) : _revealed.add(idx);
            }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: shown
                    ? widget.p.brand.withValues(alpha: 0.14)
                    : const Color(0xFF8A96A3),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                inner,
                style: baseStyle.copyWith(
                  color: shown ? baseStyle.color : Colors.transparent,
                ),
              ),
            ),
          ),
        ));
      } else if (token.startsWith('**') && token.endsWith('**')) {
        spans.add(TextSpan(
          text: token.substring(2, token.length - 2),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ));
      } else if (token.startsWith('`') && token.endsWith('`')) {
        spans.add(TextSpan(
          text: ' ${token.substring(1, token.length - 1)} ',
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 12.5,
            backgroundColor: widget.p.dark
                ? Colors.white.withValues(alpha: 0.12)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ));
      } else if (token.startsWith('http://') || token.startsWith('https://')) {
        spans.add(TextSpan(
          text: token,
          style: TextStyle(
            color: linkColor,
            decoration: TextDecoration.underline,
          ),
          recognizer: TapGestureRecognizer()
            ..onTap = () {
              final uri = Uri.tryParse(token);
              if (uri != null) {
                launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
        ));
      } else {
        spans.add(TextSpan(
          text: token,
          style: TextStyle(color: linkColor, fontWeight: FontWeight.w500),
        ));
      }
      pos = m.end;
    }
    if (pos < widget.text.length) addPlain(widget.text.substring(pos));

    return RichText(
      textDirection: TextDirection.rtl,
      text: TextSpan(style: baseStyle, children: spans),
    );
  }
}

/// حباب پیام صوتی با موج تعاملی، Seek با لمس، و تغییر سرعت (1x / 1.5x / 2x)
class TelegramVoiceBubble extends StatefulWidget {
  final String name;
  final String url;
  final bool mine;
  final TelegramPalette p;
  final int durationSec;

  const TelegramVoiceBubble({
    super.key,
    required this.name,
    required this.url,
    required this.mine,
    required this.p,
    this.durationSec = 0,
  });

  @override
  State<TelegramVoiceBubble> createState() => _TelegramVoiceBubbleState();
}

class _TelegramVoiceBubbleState extends State<TelegramVoiceBubble> {
  final _player = AudioPlayer();
  bool _playing = false;
  double _progress = 0;
  double _speed = 1.0;
  Duration _dur = Duration.zero;
  late final List<double> _bars;

  @override
  void initState() {
    super.initState();
    _bars = waveformForKey(widget.name, bars: 30);
    if (widget.durationSec > 0) _dur = Duration(seconds: widget.durationSec);
    _player.onPositionChanged.listen((pos) {
      if (!mounted) return;
      final totalMs = _dur.inMilliseconds > 0 ? _dur.inMilliseconds : 1000;
      setState(() => _progress = (pos.inMilliseconds / totalMs).clamp(0.0, 1.0));
    });
    _player.onDurationChanged.listen((d) {
      if (mounted && d.inMilliseconds > 0) setState(() => _dur = d);
    });
    _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _playing = false;
          _progress = 0;
        });
      }
    });
    _player.onPlayerError.listen((e) {
      if (!mounted) return;
      setState(() {
        _playing = false;
        _playerError = '${e.message ?? e}';
      });
    });
  }

  String? _playerError;

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }
    _playerError = null;
    final path = await ChatService.ensureMedia(widget.name, widget.url);
    if (path == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('فایل صوتی در دسترس نیست')),
        );
      }
      return;
    }
    try {
      await _player.setPlaybackRate(_speed);
      await _player.play(kIsWeb ? UrlSource(path) : DeviceFileSource(path));
      if (mounted) setState(() => _playing = true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _playing = false;
          _playerError = '$e';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تۈل یادن شد: $e')),
        );
      }
    }
  }

  Future<void> _cycleSpeed() async {
    final next = _speed == 1.0 ? 1.5 : (_speed == 1.5 ? 2.0 : 1.0);
    setState(() => _speed = next);
    if (_playing) await _player.setPlaybackRate(next);
  }

  String _fmtDur(Duration d) {
    final s = d.inSeconds;
    return toFaDigits('${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}');
  }

  @override
  Widget build(BuildContext context) {
    final btnColor = widget.mine && !widget.p.dark
        ? widget.p.outMeta
        : (widget.mine && widget.p.dark ? const Color(0xFF6495C7) : widget.p.brand);
    final activeBar = widget.mine && widget.p.dark ? Colors.white : btnColor;
    final idleBar = activeBar.withValues(alpha: 0.30);
    final metaColor = widget.mine ? widget.p.outMeta : widget.p.inMeta;

    return SizedBox(
      width: 235,
      child: Row(
        children: [
          GestureDetector(
            onTap: _toggle,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: btnColor, shape: BoxShape.circle),
              child: Icon(
                _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTapDown: (det) async {
                    if (_dur.inMilliseconds <= 0) return;
                    final pct = (det.localPosition.dx / 150).clamp(0.0, 1.0);
                    await _player.seek(
                      Duration(milliseconds: (_dur.inMilliseconds * pct).round()),
                    );
                    if (mounted) setState(() => _progress = pct);
                  },
                  child: SizedBox(
                    height: 26,
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (var i = 0; i < _bars.length; i++)
                            Container(
                              width: 2.8,
                              height: max(4, _bars[i] * 24),
                              decoration: BoxDecoration(
                                color: (i / _bars.length) <= _progress
                                    ? activeBar
                                    : idleBar,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _dur.inSeconds > 0 ? _fmtDur(_dur) : 'پیام صوتی',
                      style: TextStyle(fontSize: 10.5, color: metaColor),
                    ),
                    GestureDetector(
                      onTap: _cycleSpeed,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: activeBar.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '${_speed == 1.0 ? '1' : _speed == 2.0 ? '2' : '1.5'}x',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: activeBar,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// کارت تصویر با Lightbox تمام‌صفحه
class TelegramMediaImage extends StatelessWidget {
  final String name;
  final String url;
  const TelegramMediaImage({super.key, required this.name, required this.url});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: ChatService.ensureMedia(name, url),
      builder: (ctx, snap) {
        final path = snap.data;
        if (path == null) {
          return Container(
            height: 110,
            width: 210,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: snap.connectionState == ConnectionState.waiting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('تصویر در دسترس نیست',
                    style: TextStyle(fontSize: 11)),
          );
        }
        Widget imageWidget(String src, BoxFit fit) {
          Widget brokenFallback() => Container(
                height: 110,
                width: 210,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text('تصویر در دسترس نیست',
                    style: TextStyle(fontSize: 11)),
              );
          // در وب (PWA) مسیر، آدرس شبکه است — مستقیم از سرور بخوان
          if (kIsWeb) {
            return Image.network(
              src,
              fit: fit,
              loadingBuilder: (ctx, child, progress) {
                if (progress == null) return child;
                return Container(
                  height: 110,
                  width: 210,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              },
              errorBuilder: (_, __, ___) => brokenFallback(),
            );
          }
          return Image.file(
            File(src),
            fit: fit,
            errorBuilder: (_, __, ___) => brokenFallback(),
          );
        }
        return GestureDetector(
          onTap: () => showDialog<void>(
            context: context,
            builder: (ctx) => Dialog(
              backgroundColor: Colors.black,
              insetPadding: const EdgeInsets.all(6),
              child: Stack(
                children: [
                  InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 5.0,
                    child: Center(
                      child: imageWidget(path, BoxFit.contain),
                    ),
                  ),
                  Positioned(
                    top: 10,
                    left: 10,
                    right: 10,
                    child: SafeArea(
                      child: Row(
                        children: [
                          Container(
                            decoration: const BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            child: IconButton(
                              tooltip: 'بستن',
                              icon: const Icon(Icons.close_rounded, color: Colors.white),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ),
                          const Spacer(),
                          Container(
                            decoration: const BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            child: IconButton(
                              tooltip: 'دانلود تصویر',
                              icon: const Icon(Icons.download_rounded, color: Colors.white),
                              onPressed: () async {
                                final fileName = name.contains('.')
                                    ? name
                                    : 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
                                final res = await saveMediaFile(
                                  pathOrUrl: path,
                                  fileName: fileName,
                                );
                                if (ctx.mounted) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(content: Text(res.message)),
                                  );
                                }
                              },
                            ),
                          ),
                          if (!kIsWeb) ...[
                            const SizedBox(width: 8),
                            Container(
                              decoration: const BoxDecoration(
                                color: Colors.black54,
                                shape: BoxShape.circle,
                              ),
                              child: IconButton(
                                tooltip: 'اشتراک‌گذاری',
                                icon: const Icon(Icons.share_rounded, color: Colors.white),
                                onPressed: () async {
                                  await SharePlus.instance.share(
                                    ShareParams(files: [XFile(path)]),
                                  );
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240, maxWidth: 260),
              child: imageWidget(path, BoxFit.cover),
            ),
          ),
        );
      },
    );
  }
}

/// کارت فایل/سند سبک تلگرام
class TelegramFileTile extends StatelessWidget {
  final String name;
  final String url;
  final String label;
  final bool mine;
  final TelegramPalette p;
  const TelegramFileTile({
    super.key,
    required this.name,
    required this.url,
    required this.label,
    required this.mine,
    required this.p,
  });

  @override
  Widget build(BuildContext context) {
    final ext = label.contains('.')
        ? label.split('.').last.toUpperCase()
        : 'FILE';
    final badge = mine && !p.dark ? p.outMeta : p.brand;
    return GestureDetector(
      onTap: () async {
        final path = await ChatService.ensureMedia(name, url);
        if (path == null) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('فایل در دسترس نیست')),
            );
          }
          return;
        }
        if (kIsWeb) {
          final res = await saveMediaFile(pathOrUrl: path, fileName: label);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(res.message)),
            );
          }
          return;
        }
        await SharePlus.instance.share(
          ShareParams(files: [XFile(path)], text: label),
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: badge, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Text(
              ext.length > 4 ? ext.substring(0, 4) : ext,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: mine && p.dark ? Colors.white : p.text,
                  ),
                ),
                Text(
                  kIsWeb ? 'برای دانلود لمس کنید' : 'برای ذخیره یا اشتراک لمس کنید',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: mine ? p.outMeta : p.inMeta,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'دانلود',
            icon: Icon(Icons.download_rounded, color: badge, size: 20),
            onPressed: () async {
              final path = await ChatService.ensureMedia(name, url);
              if (path == null) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('فایل در دسترس نیست')),
                  );
                }
                return;
              }
              final res = await saveMediaFile(pathOrUrl: path, fileName: label);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(res.message)),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

/// کارت نظرسنجی داخل چت (سبک تلگرام با نوار درصد انیمیشنی)
class TelegramPollCard extends StatelessWidget {
  final Map<String, dynamic> poll;
  final Map<String, String> votes; // userId -> optionId
  final String myId;
  final TelegramPalette p;
  final bool mine;
  final ValueChanged<String> onVote;

  const TelegramPollCard({
    super.key,
    required this.poll,
    required this.votes,
    required this.myId,
    required this.p,
    required this.mine,
    required this.onVote,
  });

  @override
  Widget build(BuildContext context) {
    final question = '${poll['q'] ?? 'نظرسنجی'}';
    final opts = ((poll['opts'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final counts = <String, int>{};
    for (final v in votes.values) {
      counts[v] = (counts[v] ?? 0) + 1;
    }
    final total = votes.length;
    final myChoice = votes[myId];
    final textCol = mine && p.dark ? Colors.white : p.text;
    final metaCol = mine ? p.outMeta : p.inMeta;

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 230, maxWidth: 290),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bar_chart_rounded, size: 17, color: p.brand),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  question,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: textCol,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text('نظرسنجی گفتگو', style: TextStyle(fontSize: 11, color: metaCol)),
          const SizedBox(height: 8),
          for (final o in opts) ...[
            Builder(builder: (_) {
              final oid = '${o['id'] ?? ''}';
              final label = '${o['t'] ?? ''}';
              final c = counts[oid] ?? 0;
              final pct = total == 0 ? 0.0 : c / total;
              final chosen = myChoice == oid;
              return GestureDetector(
                onTap: () => onVote(oid),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: p.dark
                        ? Colors.white.withValues(alpha: 0.07)
                        : Colors.black.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(9),
                    border: chosen
                        ? Border.all(color: p.brand, width: 1.2)
                        : null,
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: AnimatedFractionallySizedBox(
                            duration: const Duration(milliseconds: 300),
                            widthFactor: pct,
                            heightFactor: 1,
                            child: Container(
                              color: p.brand.withValues(alpha: chosen ? 0.34 : 0.18),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        child: Row(
                          children: [
                            if (chosen)
                              Padding(
                                padding: const EdgeInsets.only(left: 5),
                                child: Icon(Icons.check_circle_rounded,
                                    size: 15, color: p.brand),
                              ),
                            Expanded(
                              child: Text(label,
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: chosen
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                      color: textCol)),
                            ),
                            Text(
                              '${toFaDigits((pct * 100).round())}٪',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: p.brand,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
          Text('${toFaDigits(total)} رأی',
              style: TextStyle(fontSize: 11, color: metaCol)),
        ],
      ),
    );
  }
}

/// کارت ارتقایافتهٔ رأی‌گیری شورا (`VotingRegistry`) با گرافیک تلگرام
class TelegramElectionCard extends StatelessWidget {
  final Election election;
  final bool canVote;
  final bool canClose;
  final TelegramPalette p;
  final ValueChanged<String> onVote;
  final VoidCallback? onClose;

  const TelegramElectionCard({
    super.key,
    required this.election,
    required this.canVote,
    required this.canClose,
    required this.p,
    required this.onVote,
    this.onClose,
  });

  String _nameOf(String id) {
    final person = AppData.instance.byId(id);
    if (person == null) return id;
    return displayNameFor(person,
        myId: Session.myId, isAdmin: Session.isAdmin);
  }

  @override
  Widget build(BuildContext context) {
    final tally = election.tally();
    final total = election.votes.length;
    final myVote = election.votes[Session.myId];
    final isClosed = election.status == 'closed';
    final winnerId = election.winner();

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: (isClosed ? p.unread : p.warning).withValues(alpha: 0.45),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.dark ? 0.25 : 0.05),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: (isClosed ? p.unread : p.warning).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(Icons.how_to_vote_rounded,
                    size: 18, color: isClosed ? p.unread : p.warning),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      election.title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: p.textStrong,
                      ),
                    ),
                    Text(
                      isClosed
                          ? 'پایان‌یافته${winnerId != null ? ' · منتخب: ${_nameOf(winnerId)}' : ''}'
                          : 'رأی‌گیری شورا · ${toFaDigits(total)} رأی ثبت‌شده',
                      style: TextStyle(fontSize: 11, color: p.muted),
                    ),
                  ],
                ),
              ),
              if (!isClosed && canClose && onClose != null)
                TextButton(
                  onPressed: onClose,
                  child: Text('پایان',
                      style: TextStyle(
                          fontSize: 11.5,
                          color: p.danger,
                          fontWeight: FontWeight.bold)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final cand in election.candidateIds) ...[
            Builder(builder: (_) {
              final count = tally[cand] ?? 0;
              final pct = total == 0 ? 0.0 : count / total;
              final selected = myVote == cand;
              final isWin = isClosed && winnerId == cand;
              return GestureDetector(
                onTap: (!isClosed && canVote) ? () => onVote(cand) : null,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: p.surfaceSoft,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: isWin
                          ? p.unread
                          : (selected ? p.brand : Colors.transparent),
                      width: 1.2,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: AnimatedFractionallySizedBox(
                            duration: const Duration(milliseconds: 300),
                            widthFactor: pct,
                            heightFactor: 1,
                            child: Container(
                              color: (isWin ? p.unread : p.brand)
                                  .withValues(alpha: selected || isWin ? 0.28 : 0.14),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 7),
                        child: Row(
                          children: [
                            if (isWin)
                              const Padding(
                                padding: EdgeInsets.only(left: 5),
                                child: Text('🏆', style: TextStyle(fontSize: 13)),
                              )
                            else if (selected)
                              Padding(
                                padding: const EdgeInsets.only(left: 5),
                                child: Icon(Icons.check_circle_rounded,
                                    size: 15, color: p.brand),
                              ),
                            Expanded(
                              child: Text(
                                _nameOf(cand),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: selected || isWin
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: p.text,
                                ),
                              ),
                            ),
                            Text(
                              '${toFaDigits(count)} (${toFaDigits((pct * 100).round())}٪)',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: isWin ? p.unread : p.brand,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

/// چیپ‌های واکنش زیر حباب پیام
class TelegramReactionChips extends StatelessWidget {
  final Map<String, Set<String>> reactions; // emoji -> userIds
  final String myId;
  final bool mine;
  final TelegramPalette p;
  final ValueChanged<String> onToggle;

  const TelegramReactionChips({
    super.key,
    required this.reactions,
    required this.myId,
    required this.mine,
    required this.p,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final entries = reactions.entries.where((e) => e.value.isNotEmpty).toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final e in entries)
          Builder(builder: (_) {
            final active = e.value.contains(myId);
            return GestureDetector(
              onTap: () => onToggle(e.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: active
                      ? p.brand
                      : (mine ? p.reactOutBg : p.reactInBg),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(e.key, style: const TextStyle(fontSize: 12.5)),
                    const SizedBox(width: 3),
                    Text(
                      toFaDigits(e.value.length),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: active
                            ? Colors.white
                            : (mine ? p.outMeta : p.brand),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

/// پنل انتخاب ایموجی سبک تلگرام
Future<String?> showTelegramEmojiPicker(
    BuildContext context, TelegramPalette p) {
  const cats = {
    '😀': [
      '😀', '😃', '😄', '😁', '😆', '😅', '🤣', '😂',
      '🙂', '😉', '😊', '🥰', '😍', '🤩', '😘', '😎',
      '🥳', '😔', '😢', '😭', '😡', '🤯', '🥺', '🤔',
    ],
    '👍': [
      '👍', '👎', '👏', '🙌', '🙏', '🤝', '💪', '✌️',
      '❤️', '💚', '💙', '💜', '🔥', '⭐', '✨', '🎉',
      '💯', '🚀', '⚡', '🎯', '🏆', '✅', '❌', '🌹',
    ],
    '📌': [
      '📎', '📷', '🎥', '🎙️', '🎵', '📁', '📝', '📌',
      '🔍', '💡', '🔔', '🔒', '🕒', '📊', '🌐', '💻',
    ],
  };
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: p.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      var active = '😀';
      return StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: SizedBox(
            height: 290,
            child: Column(
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      for (final k in cats.keys)
                        GestureDetector(
                          onTap: () => setS(() => active = k),
                          child: Container(
                            margin: const EdgeInsets.only(left: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: active == k ? p.brandSoft : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(k, style: const TextStyle(fontSize: 18)),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: GridView.count(
                    crossAxisCount: 8,
                    padding: const EdgeInsets.all(8),
                    children: [
                      for (final em in cats[active]!)
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => Navigator.pop(ctx, em),
                          child: Center(
                            child: Text(em, style: const TextStyle(fontSize: 24)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
