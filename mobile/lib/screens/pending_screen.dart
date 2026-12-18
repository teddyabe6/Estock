import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/money.dart';
import '../core/offline/outbox.dart';
import '../widgets/common.dart';
import '../l10n/strings.dart';

/// Work captured on this device: what is waiting, and what the server refused.
///
/// A refused item is never discarded quietly. What to do about a sale that
/// could not be posted — because the stock ran out while the phone was offline,
/// say — is a decision for a person, not the app.
class PendingScreen extends StatefulWidget {
  const PendingScreen({super.key});

  @override
  State<PendingScreen> createState() => _PendingScreenState();
}

class _PendingScreenState extends State<PendingScreen> {
  List<OutboxEntry> _entries = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final entries = await AppScope.of(context).outbox.all();
    if (!mounted) return;
    setState(() {
      _entries = entries.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final rejected =
        _entries.where((e) => e.status == OutboxStatus.rejected).toList();
    final pending =
        _entries.where((e) => e.status == OutboxStatus.pending).toList();
    final synced =
        _entries.where((e) => e.status == OutboxStatus.synced).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Waiting to sync')),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: tr('Try now'),
            onPressed: state.sync.isSyncing
                ? null
                : () async {
                    await state.sync.sync();
                    await _load();
                  },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
              ? EmptyState(
                  icon: Icons.cloud_done_outlined,
                  title: tr('Everything is synced'),
                  message: tr('Nothing is waiting on this device.'),
                )
              : ListView(
                  children: [
                    if (rejected.isNotEmpty) ...[
                      SectionTitle(tr('Needs your attention')),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text(
                          tr('These could not be saved. Nothing has been posted to your records, and nothing has been thrown away.'),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                      ...rejected.map((entry) => _rejectedTile(context, entry)),
                    ],
                    if (pending.isNotEmpty) ...[
                      SectionTitle(tr('Waiting for a connection')),
                      ...pending.map((entry) {
                        final whose = _whose(state, entry);
                        return ListTile(
                          leading: const Icon(Icons.schedule),
                          title: Text(entry.summary),
                          // Why it is still waiting, when the app knows:
                          // sign in again, get the new app, the server
                          // could not take it just now, or it is somebody
                          // else's to send.
                          isThreeLine: entry.lastError != null || whose.isNotEmpty,
                          subtitle: Text(
                            [
                              [
                                tr('Captured {time}',
                                    {'time': Money.dateTime(entry.createdAt)}),
                                if (entry.attempts > 0)
                                  tr('tried {times}', {
                                    'times': countOf(entry.attempts, 'time'),
                                  }),
                              ].join(' · '),
                              ...whose,
                              if (entry.lastError != null) entry.lastError!,
                            ].join('\n'),
                          ),
                        );
                      }),
                    ],
                    if (synced.isNotEmpty) ...[
                      SectionTitle(tr('Recently synced')),
                      ...synced.map((entry) => ListTile(
                            leading: Icon(Icons.check_circle_outline,
                                color: Theme.of(context).colorScheme.primary),
                            title: Text(entry.summary),
                            subtitle: Text(entry.serverReference == null
                                ? tr('Saved to your records')
                                : tr('Saved as {reference}',
                                    {'reference': entry.serverReference})),
                          )),
                    ],
                  ],
                ),
    );
  }

  /// Whose it is, when not the person signed in: on a shared phone each
  /// sale stays its maker's, and another shop's waits for that shop.
  List<String> _whose(AppState state, OutboxEntry entry) {
    final session = state.session;
    if (entry.madeIn != null && entry.madeIn != session?.tenantId) {
      return [
        tr('Made in {shop}. It is sent when someone from that shop signs in.', {
          'shop': entry.madeInName ?? '',
        }),
      ];
    }
    if (entry.madeBy != null && entry.madeBy != session?.userId) {
      return [tr('Made by {name}', {'name': entry.madeByName ?? ''})];
    }
    return const [];
  }

  Widget _rejectedTile(BuildContext context, OutboxEntry entry) {
    final state = AppScope.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline,
                    color: Theme.of(context).colorScheme.error, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.summary,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(entry.lastError ?? tr('The server refused this.')),
            const SizedBox(height: 4),
            Text(
              [
                tr('Captured {time}', {'time': Money.dateTime(entry.createdAt)}),
                ..._whose(state, entry),
              ].join('\n'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 10),
            // Equal halves: the app's filled buttons ask for the full width,
            // so a right-aligned row overflows and draws nothing at all.
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      await state.sync.dismissRejected(entry.id);
                      await _load();
                    },
                    child: Text(tr('Discard')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: () async {
                      await state.sync.retryRejected(entry.id);
                      await _load();
                    },
                    child: Text(tr('Try again')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
