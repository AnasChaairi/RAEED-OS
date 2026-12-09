import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/raeed_theme.dart';
import '../web/browser.dart';
import 'push.dart';

/// Web app only (the iPhone Home Screen version): a strip above the tabs that helps turn on
/// notifications. On iPhone, Safari only allows them once رائد is opened from its Home
/// Screen icon, and only asks after a tap, so the app cannot ask by itself.
class WebPushBanner extends StatefulWidget {
  const WebPushBanner({super.key});

  @override
  State<WebPushBanner> createState() => _WebPushBannerState();
}

class _WebPushBannerState extends State<WebPushBanner> {
  bool _closed = false;

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || _closed) return const SizedBox.shrink();
    final push = PushScope.of(context);
    final String message;
    Widget? action;
    if (Browser.needsHomeScreen) {
      message = 'لتصلك الإشعارات على iPhone: اضغط زر المشاركة في Safari ثم «إضافة إلى الشاشة الرئيسية»، '
          'وافتح رائد من أيقونته.';
    } else if (push.state == PushState.unknown) {
      message = 'فعّل الإشعارات لتصلك الحصص والغيابات والملاحظات.';
      action = FilledButton(
        key: const Key('web-enable-push'),
        onPressed: () => push.register(fromTap: true),
        child: const Text('تفعيل'),
      );
    } else {
      return const SizedBox.shrink();
    }
    final text = Theme.of(context).textTheme;
    return Material(
      color: RaeedColors.surfaceAlt,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 4, 8),
        child: Row(
          children: [
            const Icon(Icons.notifications_active_outlined, color: RaeedColors.blue),
            const SizedBox(width: 10),
            Expanded(child: Text(message, style: text.bodySmall?.copyWith(color: RaeedColors.ink))),
            if (action != null) ...[const SizedBox(width: 8), action],
            IconButton(
              tooltip: 'إغلاق',
              onPressed: () => setState(() => _closed = true),
              icon: const Icon(Icons.close, size: 18, color: RaeedColors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
