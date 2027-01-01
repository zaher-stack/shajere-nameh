import 'package:flutter/material.dart';
import 'i18n.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'data.dart';
import 'privacy.dart';
import 'invite_code.dart';
import 'session.dart';
import 'theme.dart';

class InviteSheet extends StatefulWidget {
  final Person person;
  const InviteSheet({super.key, required this.person});

  @override
  State<InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<InviteSheet> {
  late Future<String> _codeFuture;

  @override
  void initState() {
    super.initState();
    _codeFuture = makeInviteCode(widget.person.id, Session.myId);
  }

  void _regenerate() {
    setState(() {
      _codeFuture = makeInviteCode(widget.person.id, Session.myId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final person = widget.person;
    if (isLineageMember(person) &&
        !canIssueInviteFor(person, Session.myId, Session.isAdmin)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
                  Text(tr('🔒 محدودیت صدور کد دعوت'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
                  Text(
              tr('برای امنیت بیشتر شبکه، فقط اعضای خانواده، عمو/عمه و عموزاده‌های نزدیک (تا سقف تعیین‌شده توسط مدیر) می‌توانند برای یکدیگر کد دعوت صادر کنند.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.8, color: Brand.textMuted),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child:       Text(tr('متوجه شدم')),
              ),
            ),
          ],
        ),
      );
    }
    if (!isLineageMember(person)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
                  Text(tr('🚫 دعوت فقط برای فرزندان پدری طایفه'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
                  Text(
              tr('برای حفظ امنیت شبکه‌ی خانواده، کد دعوت فقط برای فرزندان پدری طایفهی میر محمد خان ساخته می‌شود. نسل این شخص از پدر، به طایفه نمی‌رسد.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.8, color: Brand.textMuted),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child:       Text(tr('متوجه شدم')),
              ),
            ),
          ],
        ),
      );
    }
    if (person.deceased) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
                  Text(tr('🚫 برای افراد فوت‌شده دعوت صادر نمی‌شود'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
                  Text(
              tr('کد دعوت فقط برای افراد زنده ساخته می‌شود و ورود به پروفایل افراد فوت‌شده ممکن نیست.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.8, color: Brand.textMuted),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child:       Text(tr('متوجه شدم')),
              ),
            ),
          ],
        ),
      );
    }
    return FutureBuilder<String>(
      future: _codeFuture,
      builder: (ctx, snap) {
        final code = snap.data ?? '…';
        final creatorName =
            AppData.instance.byId(Session.myId)?.displayName ?? '';
        final msg = inviteMessage(person.displayName, code, creatorName);
        return Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
                    Text(tr('🎁 کد دعوت'),
                  style:
                      TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 6),
              Text(trf('برای: {0}', [person.displayName]),
                  style:
                      const TextStyle(fontSize: 12, color: Brand.textMuted)),
              const SizedBox(height: 16),
              if (snap.hasData) ...[
                const SizedBox(height: 10),
                Text(
                  trf('⏳ این کد فقط تا {0} روز (تا انتهای فردا) معتبر است.', [faDigits(inviteValidDays)]),
                  style: const TextStyle(fontSize: 11, color: Brand.textMuted),
                ),
              ],
              if (snap.hasData)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE0DAD2)),
                  ),
                  child: QrImageView(
                    data: code,
                    size: 170,
                    backgroundColor: Colors.white,
                  ),
                ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF4F2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  code,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2),
                ),
              ),
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: _regenerate,
                icon: Icon(Icons.refresh_rounded),
                label:       Text(tr('ساخت کد جدید')),
              ),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Brand.coral),
                      icon: const Icon(Icons.share_rounded),
                      label:       Text(tr('اشتراک‌گذاری')),
                      onPressed: () => Share.share(msg),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.copy_rounded),
                      label:       Text(tr('کپی کد')),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: code));
                        ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
                            content: Text(tr('کد کپی شد ✓'))));
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

void showInviteSheet(BuildContext context, Person person) {
  showModalBottomSheet(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => InviteSheet(person: person),
  );
}
