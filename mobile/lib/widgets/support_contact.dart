import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_state.dart';
import '../core/phone.dart';
import '../l10n/strings.dart';

/// Open [uri] in whatever the phone uses for it — the dialler, Telegram,
/// mail, the browser — or say plainly that nothing on the phone can.
Future<void> openLink(BuildContext context, Uri uri) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened) {
    messenger.showSnackBar(SnackBar(
      content: Text(tr('This phone has nothing to open that with.')),
    ));
  }
}

/// How to reach Suqe support: call, Telegram or email, each one tap away.
///
/// Nothing at all until the operator has set a contact in the console: a
/// line that names no way to reach anybody helps nobody.  The contact is
/// kept on the phone, so it still shows with no connection.
class SupportContact extends StatelessWidget {
  const SupportContact({super.key, this.lead});

  /// The line above the ways to reach support.
  final String? lead;

  @override
  Widget build(BuildContext context) {
    final about = AppScope.of(context).about;
    if (!about.hasSupport) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final phone = about.supportPhone;
    final telegram = about.supportTelegram;
    final email = about.supportEmail;
    return Column(
      key: const Key('supportContact'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          lead ?? tr('Need help? Call Suqe support:'),
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 4,
          runSpacing: 0,
          children: [
            if (phone != null)
              TextButton.icon(
                key: const Key('supportCall'),
                icon: const Icon(Icons.call_outlined, size: 18),
                label: Text(localPhone(phone)),
                onPressed: () => openLink(context, Uri(scheme: 'tel', path: phone)),
              ),
            if (telegram != null)
              TextButton.icon(
                key: const Key('supportTelegram'),
                icon: const Icon(Icons.send_outlined, size: 18),
                label: Text('@$telegram'),
                onPressed: () =>
                    openLink(context, Uri.parse('https://t.me/$telegram')),
              ),
            if (email != null)
              TextButton.icon(
                key: const Key('supportEmail'),
                icon: const Icon(Icons.mail_outline, size: 18),
                label: Text(email),
                onPressed: () =>
                    openLink(context, Uri(scheme: 'mailto', path: email)),
              ),
          ],
        ),
      ],
    );
  }
}
