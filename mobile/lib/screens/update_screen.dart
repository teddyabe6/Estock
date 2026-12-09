import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/version.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

/// In place of everything else when the platform says this version of the
/// app may no longer be used.
///
/// Nothing is lost: work not yet sent stays queued on the phone, and the new
/// version — installed over this one — sends it.  What would lose it is
/// deleting this app first, so the screen says not to.
class UpdateScreen extends StatelessWidget {
  const UpdateScreen({super.key});

  Future<void> _open(BuildContext context, String link) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      messenger.showSnackBar(SnackBar(
        content: Text(tr('This phone has nothing to open that with.')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final link = state.update.downloadUrl;
    final waiting = state.sync.pendingCount;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
          children: [
            Icon(Icons.system_update_rounded, size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              tr('Get the new Suqe'),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            Text(
              tr('This version of Suqe can no longer be used. Get the new one, then open Suqe again.'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (waiting > 0) ...[
                      Text(
                        tr('{count} waiting on this phone. They are sent once the new one is in.',
                            {'count': countOf(waiting, 'item|queued')}),
                        key: const Key('updateWaiting'),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      tr('Install the new one over this one. Do not delete this one first.'),
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (link != null)
              FilledButton.icon(
                key: const Key('getUpdate'),
                onPressed: () => _open(context, link),
                icon: const Icon(Icons.download_rounded),
                label: Text(tr('Get the new Suqe')),
              )
            else
              Text(
                tr('Ask Suqe support for the new one.'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('checkUpdateAgain'),
              onPressed: state.checkForUpdate,
              child: Text(tr('Check again')),
            ),
            const SizedBox(height: 24),
            Text(
              tr('This version: {version}', {'version': appVersion}),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: context.palette.muted),
            ),
          ],
        ),
      ),
    );
  }
}
