import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';
import '../widgets/getting_started.dart';

/// The getting-started steps on a screen of their own, from More: for an
/// owner who put the card on Home away and wants it back, or just wants to
/// see what is left.
class GettingStartedScreen extends StatefulWidget {
  const GettingStartedScreen({super.key});

  @override
  State<GettingStartedScreen> createState() => _GettingStartedScreenState();
}

class _GettingStartedScreenState extends State<GettingStartedScreen> {
  List<dynamic>? _setup;
  bool _offline = false;
  int? _loadedVersion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// A step done somewhere else — the shop's details saved, say — moves
  /// the figures; ask again, so its tick appears on coming back.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final version = AppScope.of(context).dataVersion;
    if (_loadedVersion != null && version != _loadedVersion) _load();
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    _loadedVersion = state.dataVersion;
    try {
      final dynamic steps = await state.api.get('/setup-progress');
      if (!mounted) return;
      setState(() {
        _setup = steps as List<dynamic>;
        _offline = false;
      });
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _offline = exception.isNetworkError || _setup == null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Getting started'))),
      body: SafeArea(
        child: _setup == null
            ? (_offline
                ? NeedsConnection(onRetry: _load)
                : const Center(child: CircularProgressIndicator()))
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    GettingStartedCard(setup: _setup, onHome: false),
                    const SizedBox(height: 8),
                    TileGroup(
                      children: [
                        SwitchListTile(
                          key: const Key('guideOnHome'),
                          title: Text(tr('Show it on Home')),
                          value: !state.guideHidden,
                          onChanged: (show) => state.hideGuide(!show),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
