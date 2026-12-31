import 'package:flutter/material.dart';
import 'i18n.dart';
import 'data.dart';
import 'engine.dart';
import 'kinship.dart';
import 'privacy.dart';
import 'session.dart';
import 'theme.dart';

String _nameOf(String id) {
  final per = AppData.instance.byId(id);
  if (per == null) return id;
  return displayNameFor(per,
      myId: Session.myId, isAdmin: Session.isAdmin, comparison: true);
}

/// مسیرهای واقعی: هر نیایی که روی مسیر نیای دیگر است، جداگانه حساب نمی‌شود
/// (نقطه‌ی اشتراک پدری همیشه یک مسیر است؛ مسیرهای مادری ممکن است چند مسیر مستقل باشند)
List<CommonLink> distinctCommons(List<CommonLink> commons) {
  final data = AppData.instance;
  final ids = commons.map((c) => c.id).toList();
  final ancOf = <String, Set<String>>{};
  for (final id in ids) {
    final per = data.byId(id);
    ancOf[id] = per == null ? <String>{} : ancestorMap(per).keys.toSet();
  }
  final keep = <CommonLink>[];
  for (final c in commons) {
    var redundant = false;
    for (final o in commons) {
      if (o.id == c.id) continue;
      // هرگز یک مسیر خالص خط پدری را به‌خاطر مسیر مادری/ترکیبیِ پایین‌تر حذف نکن!
      if (c.isPurePatrilineal && !o.isPurePatrilineal) continue;
      // اگر c نیای o باشد (o پایین‌تر از همان مسیر است) → c تکراری است
      if (ancOf[o.id]!.contains(c.id)) {
        redundant = true;
        break;
      }
    }
    if (!redundant) keep.add(c);
  }
  return keep;
}

class RelationPathsCard extends StatelessWidget {
  final String aId;
  final String bId;
  const RelationPathsCard({super.key, required this.aId, required this.bId});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final a = data.byId(aId);
    final b = data.byId(bId);
    if (a == null || b == null) return const SizedBox.shrink();
    final k = kinship(a, b,
        you: a.id == Session.myId ? tr('شما') : _nameOf(a.id));
    if (a.id == b.id) {
      return _note(tr('هر دو نفر یک شخص هستید.'));
    }
    // خانوادهٔ مستقیم (پدر/فرزند، برادر/خواهر): نسبت مستقیم کافی است؛
    // نقطهٔ اشتراک نیاکان فقط برای بستگان دورتر نمایش داده می‌شود.
    if (isDirectFamily(a, b)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kinshipBox(a, b, k),
          const SizedBox(height: 6),
          _note(
              tr('شما عضو خانوادهٔ مستقیم هستید؛ نسبت شما همین‌جا روشن است و ') +
              tr('نقطهٔ اشتراک نیاکان برای بستگان دورتر نمایش داده می‌شود.')),
        ],
      );
    }
    var commons = distinctCommons(commonLinks(a, b));
    commons.sort((x, y) {
      final pr = x.priorityRank.compareTo(y.priorityRank);
      if (pr != 0) return pr;
      final ms = x.maternalSteps.compareTo(y.maternalSteps);
      if (ms != 0) return ms;
      final d = (x.dA + x.dB).compareTo(y.dA + y.dB);
      if (d != 0) return d;
      return x.dA.compareTo(y.dA);
    });
    if (commons.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kinshipBox(a, b, k),
        ],
      );
    }
    final primary = commons.first;
    final others = commons.skip(1).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _kinshipBox(a, b, k),
        const SizedBox(height: 12),
        _Section(a: a, b: b, link: primary, primary: true),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 12),
          _OtherPaths(a: a, b: b, others: others),
        ],
      ],
    );
  }

  /// جعبهٔ نسبت: عنوان + توضیح چندخطیِ بولدشده
  Widget _kinshipBox(Person a, Person b, Kinship k) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF4F2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            a.id == Session.myId
                ? trf('نسبت شما با {0}: {1}', [_nameOf(b.id), k.term])
                : trf('نسبت {0} به {1}: {2}', [_nameOf(b.id), _nameOf(a.id), k.term]),
            style: const TextStyle(
                fontSize: 13.5, fontWeight: FontWeight.w900, color: Brand.navy),
          ),
          const SizedBox(height: 6),
          ...k.explanation.split('\n').where((l) => l.trim().isNotEmpty).map(
                (line) => Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    line,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 2,
                      fontWeight: k.bold.contains(line)
                          ? FontWeight.w900
                          : FontWeight.normal,
                      color: k.bold.contains(line)
                          ? Brand.navy
                          : Colors.black87,
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _note(String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F1EC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text, style: const TextStyle(fontSize: 12, height: 1.8)),
    );
  }
}

class _Section extends StatelessWidget {
  final Person a;
  final Person b;
  final CommonLink link;
  final bool primary;
  const _Section(
      {required this.a, required this.b, required this.link, required this.primary});

  @override
  Widget build(BuildContext context) {
    final commonName = _nameOf(link.id);
    final common = AppData.instance.byId(link.id);
    final sa = sideOfPath(link.pathA);
    final sb = sideOfPath(link.pathB);
    final secA =
        link.pathA.length > 2 ? sideOfPath(link.pathA.sublist(1)) : '';
    final secB =
        link.pathB.length > 2 ? sideOfPath(link.pathB.sublist(1)) : '';
    final mothersPaternal =
        sa == 'M' && sb == 'M' && secA == 'P' && secB == 'P';
    final sideLabel = link.isPurePatrilineal
        ? tr('مستقیم خط پدری (اولویت اول)')
        : link.type == 'P'
            ? tr('از طرف پدری')
            : link.type == 'M'
                ? (mothersPaternal
                    ? tr('از طرف مادری (از خط پدری مادر)')
                    : tr('از طرف مادری'))
                : tr('ترکیبی (پدری و مادری)');
    final accent = link.isPurePatrilineal
        ? Brand.teal
        : (primary ? Brand.coral : Brand.plum);

    final chainA = fullChain(a, link.id);
    final chainB = fullChain(b, link.id);

    // فرزندان نیای مشترک روی هر دو مسیر = پل ارتباطی (برادر/خواهر)
    final sibIds = <String>{};
    if (link.dA >= 1) sibIds.add(link.pathA[link.dA - 1]);
    if (link.dB >= 1) sibIds.add(link.pathB[link.dB - 1]);
    sibIds.remove(link.id);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: primary ? const Color(0xFFFFF6EC) : const Color(0xFFF5F0F7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: primary
                ? Brand.coral.withOpacity(0.35)
                : Brand.plum.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(primary ? Icons.link_rounded : Icons.wifi_tethering_rounded,
                  size: 17, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  trf('نقطه‌ی اشتراک {0}', [sideLabel]),
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                      color: accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _commonBox(commonName, accent),
              Text(
                trf('— {0} نسل از طرف {1} و {2} نسل از طرف {3}', [link.dA, _nameOf(a.id), link.dB, _nameOf(b.id)]),
                style: const TextStyle(fontSize: 10.5, color: Brand.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE5DED2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trf('نحوه‌ی اتصال: {0} از راه {1} و {2} از راه {3} — هر دو به {4} می‌رسند.', [_nameOf(a.id), sa == 'M' ? tr('مادرش') : tr('پدرش'), _nameOf(b.id), sb == 'M' ? tr('مادرش') : tr('پدرش'), commonName]),
                  style: const TextStyle(fontSize: 11, height: 1.9),
                ),
                if (link.dA >= 1 && link.dB >= 1) ...[
                  const SizedBox(height: 5),
                  _bridgeLine(link),
                ],
                if (common != null && common.gender == 'Female') ...[
                  const SizedBox(height: 4),
                  Text(
                    trf('این اشتراک از طریق یک بانو ({0}) است؛ نَسَب از طریق {1} او ادامه می‌یابد.', [commonName, secA == 'P' || secB == 'P' ? tr('پدر') : tr('خانواده')]),
                    style: const TextStyle(
                        fontSize: 11,
                        height: 1.9,
                        color: Brand.coral,
                        fontWeight: FontWeight.bold),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          _PersonBlock(
            title: trf('شجره‌ی کامل {0}', [_nameOf(a.id)]),
            chain: chainA,
            commonId: link.id,
            sibIds: sibIds,
            accent: accent,
            strong: !primary,
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: accent.withOpacity(0.25)),
          const SizedBox(height: 14),
          _PersonBlock(
            title: trf('شجره‌ی کامل {0}', [_nameOf(b.id)]),
            chain: chainB,
            commonId: link.id,
            sibIds: sibIds,
            accent: accent,
            strong: !primary,
          ),
        ],
      ),
    );
  }

  /// جملهٔ بولدِ پل ارتباطی: «X و Y برادر/خواهر بودند»
  Widget _bridgeLine(CommonLink link) {
    final data = AppData.instance;
    final y = data.byId(link.pathA[link.dA - 1]);
    final x = data.byId(link.pathB[link.dB - 1]);
    if (y == null || x == null || y.id == x.id) return const SizedBox.shrink();
    final sw = (y.gender == 'Male' && x.gender == 'Male')
        ? tr('برادر')
        : (y.gender == 'Female' && x.gender == 'Female')
            ? tr('خواهر')
            : tr('خواهر و برادر');
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: trf('{0} و {1} ', [_nameOf(y.id), _nameOf(x.id)]),
            style: const TextStyle(
                fontSize: 11.5,
                height: 1.9,
                fontWeight: FontWeight.w900,
                color: Brand.navy),
          ),
          TextSpan(
            text: trf('{0} بودند', [sw]),
            style: const TextStyle(
                fontSize: 11.5,
                height: 1.9,
                fontWeight: FontWeight.w900,
                color: Brand.coral),
          ),
          TextSpan(
            text: tr(' — همین دو نفر، پل ارتباطی خانوادهٔ شما هستند.'),
            style: const TextStyle(fontSize: 11, height: 1.9),
          ),
        ],
      ),
      textDirection: TextDirection.rtl,
    );
  }

  Widget _commonBox(String name, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
              color: accent.withOpacity(0.35),
              blurRadius: 8,
              offset: const Offset(0, 2)),
        ],
      ),
      child: Text(name,
          style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 12.5)),
    );
  }
}

class _PersonBlock extends StatelessWidget {
  final String title;
  final List<String> chain;
  final String commonId;
  final Set<String> sibIds;
  final Color accent;
  final bool strong;
  const _PersonBlock(
      {required this.title,
      required this.chain,
      required this.commonId,
      this.sibIds = const {},
      required this.accent,
      required this.strong});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8E2D9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Brand.navy)),
          const SizedBox(height: 8),
          _ChainBar(
              chain: chain,
              commonId: commonId,
              sibIds: sibIds,
              accent: accent,
              strong: strong),
          const SizedBox(height: 8),
          _prose(chain, commonId, sibIds, accent),
        ],
      ),
    );
  }

  Widget _prose(List<String> chain, String commonId, Set<String> sibIds,
      Color accent) {
    final data = AppData.instance;
    final spans = <TextSpan>[];
    for (var i = 0; i < chain.length; i++) {
      final per = data.byId(chain[i]);
      final isCommon = chain[i] == commonId;
      final isSib = sibIds.contains(chain[i]) && !isCommon;
      final isEnd = i == chain.length - 1;
      spans.add(TextSpan(
        text: _nameOf(chain[i]),
        style: TextStyle(
          fontSize: 11.5,
          height: 2,
          fontWeight:
              (isCommon || isSib) ? FontWeight.w900 : FontWeight.normal,
          color: isCommon
              ? accent
              : isSib
                  ? Brand.navy
                  : (isEnd ? Brand.navy : Colors.black87),
        ),
      ));
      if (!isEnd) {
        final g = per?.gender ?? '';
        final conn = g == 'Male' ? tr('پسر') : g == 'Female' ? tr('دختر') : tr('فرزند');
        spans.add(TextSpan(
            text: i == 0 ? ' $conn ' : '، $conn ',
            style: const TextStyle(fontSize: 10.5, color: Brand.textMuted)));
      }
    }
    return Text.rich(
      TextSpan(children: spans),
      textDirection: TextDirection.rtl,
    );
  }
}

class _ChainBar extends StatelessWidget {
  final List<String> chain;
  final String commonId;
  final Set<String> sibIds;
  final Color accent;
  final bool strong;
  const _ChainBar(
      {required this.chain,
      required this.commonId,
      this.sibIds = const {},
      required this.accent,
      required this.strong});

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < chain.length; i++) {
      if (i > 0) {
        children.add(const Text('←',
            style: TextStyle(color: Brand.coral, fontSize: 11)));
      }
      final isCommon = chain[i] == commonId;
      final isSib = sibIds.contains(chain[i]) && !isCommon;
      final isHead = i == 0;
      final isRoot = i == chain.length - 1 && chain.length > 1;
      Color bg = Colors.white;
      Color fg = Colors.black87;
      var bold = FontWeight.normal;
      var border = Border.all(color: const Color(0xFFE0DAD2));
      var size = 10.5;
      if (isCommon) {
        bg = accent;
        fg = Colors.white;
        bold = FontWeight.w900;
        border = Border.all(color: accent, width: strong ? 2.5 : 1.5);
        size = strong ? 12.5 : 11.5;
      } else if (isSib) {
        // پل ارتباطی (برادر/خواهرِ نیای مشترک) — متمایز و بولد
        bg = Brand.navy;
        fg = Colors.white;
        bold = FontWeight.w900;
        border = Border.all(color: Brand.navy, width: 1.5);
        size = 11;
      } else if (isRoot) {
        bg = const Color(0xFFE8EEF8);
        fg = Brand.navy;
        bold = FontWeight.bold;
      } else if (isHead) {
        bg = const Color(0xFFEAF4F2);
        fg = Brand.navy;
        bold = FontWeight.bold;
      }
      children.add(Container(
        padding: EdgeInsets.symmetric(
            horizontal: 9, vertical: strong && isCommon ? 7 : 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: border,
          boxShadow: isCommon && strong
              ? [
                  BoxShadow(
                      color: accent.withOpacity(0.4),
                      blurRadius: 10,
                      offset: const Offset(0, 3)),
                ]
              : null,
        ),
        child: Text(_nameOf(chain[i]),
            style: TextStyle(
                fontSize: size,
                color: fg,
                fontWeight: isCommon ? FontWeight.w900 : bold)),
      ));
    }
    return Wrap(
      spacing: 4,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}


class _OtherPaths extends StatefulWidget {
  final Person a;
  final Person b;
  final List<CommonLink> others;
  const _OtherPaths(
      {required this.a, required this.b, required this.others});

  @override
  State<_OtherPaths> createState() => _OtherPathsState();
}

class _OtherPathsState extends State<_OtherPaths> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final patCount = widget.others.where((c) => c.type == 'P').length;
    final matCount = widget.others.where((c) => c.type == 'M').length;
    final mixCount = widget.others.where((c) => c.type == 'X').length;
    final kinds = <String>[
      if (patCount > 0) trf('{0} پدری', [patCount]),
      if (mixCount > 0) trf('{0} ترکیبی', [mixCount]),
      if (matCount > 0) trf('{0} مادری', [matCount]),
    ].join(' · ');
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF3F8F7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.teal.withOpacity(0.45), width: 1.4),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => open = !open),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Brand.teal.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.alt_route_rounded,
                        size: 18, color: Brand.teal),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trf('{0} نسبت و مسیر مشترک دیگر نیز وجود دارد', [widget.others.length]),
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                              color: Brand.navy),
                        ),
                        if (kinds.isNotEmpty)
                          Text(
                            trf('{0} — برای باز کردن ضربه بزنید', [kinds]),
                            style: TextStyle(
                                fontSize: 11, color: Colors.grey.shade700),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Brand.teal,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          open ? tr('بستن') : tr('مشاهده'),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold),
                        ),
                        Icon(
                          open
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Column(
                children: [
                  for (final c in widget.others)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _Section(
                          a: widget.a, b: widget.b, link: c, primary: false),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
