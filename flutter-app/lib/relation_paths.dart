import 'package:flutter/material.dart';
import 'data.dart';
import 'engine.dart';
import 'privacy.dart';
import 'session.dart';
import 'theme.dart';

List<String>? upwardPathTo(Person from, String toId) {
  if (from.id == toId) return [from.id];
  final data = AppData.instance;
  final prev = <String, String>{from.id: from.id};
  final q = <String>[from.id];
  while (q.isNotEmpty) {
    final cur = q.removeAt(0);
    final per = data.byId(cur);
    if (per == null) continue;
    for (final par in [per.fatherId, per.motherId]) {
      if (par.isEmpty || prev.containsKey(par)) continue;
      prev[par] = cur;
      if (par == toId) {
        final path = <String>[toId];
        var c = prev[toId]!;
        while (c != from.id) {
          path.add(c);
          c = prev[c]!;
        }
        path.add(from.id);
        return path.reversed.toList();
      }
      q.add(par);
    }
  }
  return null;
}

String sideOfPath(List<String> path) {
  if (path.length < 2) return '';
  final data = AppData.instance;
  final child = data.byId(path[0]);
  if (child == null) return '';
  if (child.fatherId == path[1]) return 'P';
  if (child.motherId == path[1]) return 'M';
  return 'X';
}

class CommonLink {
  final String id;
  final int dA;
  final int dB;
  final List<String> pathA;
  final List<String> pathB;
  CommonLink(this.id, this.dA, this.dB, this.pathA, this.pathB);

  String get type {
    final sa = sideOfPath(pathA);
    final sb = sideOfPath(pathB);
    if (sa == 'P' && sb == 'P') return 'P';
    if (sa == 'M' && sb == 'M') return 'M';
    if (sa.isEmpty && sb.isNotEmpty) return sb;
    if (sb.isEmpty && sa.isNotEmpty) return sa;
    return 'X';
  }
}

List<CommonLink> commonLinks(Person a, Person b) {
  final ma = ancestorMap(a);
  final mb = ancestorMap(b);
  final out = <CommonLink>[];
  ma.forEach((id, d1) {
    final d2 = mb[id];
    if (d2 == null) return;
    final pa = upwardPathTo(a, id);
    final pb = upwardPathTo(b, id);
    if (pa == null || pb == null) return;
    out.add(CommonLink(id, d1, d2, pa, pb));
  });
  out.sort((x, y) => (x.dA + x.dB).compareTo(y.dA + y.dB));
  return out;
}

List<String> fullChain(Person p, String throughId) {
  final up = upwardPathTo(p, throughId) ?? [p.id];
  final node = AppData.instance.byId(throughId) ?? p;
  final tail = bestLineage(node);
  if (tail == null) return up;
  return [...up, ...tail.skip(1)];
}

String _nameOf(String id) {
  final per = AppData.instance.byId(id);
  if (per == null) return id;
  return displayNameFor(per, myId: Session.myId, isAdmin: Session.isAdmin);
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
    if (a.id == b.id) {
      return _note('هر دو نفر یک شخص هستید.');
    }
    final commons = commonLinks(a, b);
    if (commons.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _note(relationship(a, b)),
          const SizedBox(height: 6),
          _note('نیای مشترک ثبت‌نشده است؛ نسبت دقیق قابل محاسبه نیست.'),
        ],
      );
    }
    final primary = commons.first;
    CommonLink? secondary;
    if (primary.type != 'M') {
      for (final c in commons) {
        if (c.id != primary.id && c.type == 'M') {
          secondary = c;
          break;
        }
      }
    } else {
      for (final c in commons) {
        if (c.id != primary.id && c.type == 'P') {
          secondary = c;
          break;
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Section(a: a, b: b, link: primary, primary: true),
        if (secondary != null) ...[
          const SizedBox(height: 14),
          _Section(a: a, b: b, link: secondary, primary: false),
        ],
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF4F2),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'نسبت شما: ${relationship(a, b)}',
            style: const TextStyle(fontSize: 12, height: 1.8),
          ),
        ),
      ],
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
    final sideLabel = link.type == 'P'
        ? 'از طرف پدری'
        : link.type == 'M'
            ? 'از طرف مادری'
            : 'ترکیبی (پدری و مادری)';
    final accent = primary ? Brand.coral : Brand.plum;

    final chainA = fullChain(a, link.id);
    final chainB = fullChain(b, link.id);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: primary ? const Color(0xFFFFF6EC) : const Color(0xFFF5F0F7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: primary ? Brand.coral.withOpacity(0.35) : Brand.plum.withOpacity(0.35)),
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
                  'نقطه‌ی اشتراک $sideLabel',
                  style: TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 12.5, color: accent),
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
                '— ${link.dA} نسل از طرف ${_nameOf(a.id)} و ${link.dB} نسل از طرف ${_nameOf(b.id)}',
                style: const TextStyle(fontSize: 10.5, color: Brand.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _chainLabel('شجره‌ی کامل ${_nameOf(a.id)}'),
          const SizedBox(height: 6),
          _ChainBar(chain: chainA, commonId: link.id, accent: accent, strong: !primary),
          const SizedBox(height: 6),
          _prose(chainA, link.id, accent),
          const SizedBox(height: 12),
          _chainLabel('شجره‌ی کامل ${_nameOf(b.id)}'),
          const SizedBox(height: 6),
          _ChainBar(chain: chainB, commonId: link.id, accent: accent, strong: !primary),
          const SizedBox(height: 6),
          _prose(chainB, link.id, accent),
        ],
      ),
    );
  }

  Widget _chainLabel(String text) {
    return Text(text,
        style: const TextStyle(
            fontSize: 11, fontWeight: FontWeight.bold, color: Brand.navy));
  }

  Widget _commonBox(String name, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(color: accent.withOpacity(0.35), blurRadius: 8, offset: const Offset(0, 2)),
        ],
      ),
      child: Text(name,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5)),
    );
  }

  Widget _prose(List<String> chain, String commonId, Color accent) {
    final data = AppData.instance;
    final spans = <TextSpan>[];
    for (var i = 0; i < chain.length; i++) {
      final per = data.byId(chain[i]);
      final isCommon = chain[i] == commonId;
      final isEnd = i == chain.length - 1;
      spans.add(TextSpan(
        text: _nameOf(chain[i]),
        style: TextStyle(
          fontSize: 11.5,
          height: 2,
          fontWeight: isCommon ? FontWeight.w900 : FontWeight.normal,
          color: isCommon ? accent : (isEnd ? Brand.navy : Colors.black87),
        ),
      ));
      if (!isEnd) {
        final g = per?.gender ?? '';
        final conn =
            g == 'Male' ? 'پسر' : g == 'Female' ? 'دختر' : 'فرزند';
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
  final Color accent;
  final bool strong;
  const _ChainBar(
      {required this.chain,
      required this.commonId,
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
