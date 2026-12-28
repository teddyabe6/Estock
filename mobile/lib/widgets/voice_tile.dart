import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/voice.dart';
import '../l10n/strings.dart';
import 'common.dart';

/// Whether this phone says it aloud when money comes in.  Turned on, it says
/// one, so whoever turned it on hears how it sounds.
class VoiceTile extends StatelessWidget {
  const VoiceTile({super.key});

  /// What it says to be heard: a sum with thousands, hundreds and tens in it.
  static const example = 1250.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ValueListenableBuilder<bool>(
      valueListenable: Voice.isOn,
      builder: (context, isOn, _) => SwitchListTile(
        key: const Key('voiceSwitch'),
        secondary: IconBadge(
          isOn ? Icons.volume_up_outlined : Icons.volume_off_outlined,
          colour: isOn ? palette.good : palette.muted,
        ),
        title: Text(tr('Say it aloud')),
        subtitle: Text(tr('When money comes in, this phone says how much.')),
        value: isOn,
        onChanged: (on) async {
          await Voice.turn(on);
          if (on) await Voice.moneyIn(example);
        },
      ),
    );
  }
}
