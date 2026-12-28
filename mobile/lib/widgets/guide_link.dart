import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../l10n/strings.dart';
import 'support_contact.dart';

/// [url], a page of the web app, asked for in the language this app speaks.
///
/// The phone's browser has a language of its own, and on most phones it is
/// English: without this, somebody using the app in Amharic was handed an
/// English page.
Uri pageInAppLanguage(String url) {
  final page = Uri.parse(url);
  return page.replace(queryParameters: {
    ...page.queryParameters,
    'lang': currentLanguage.locale.languageCode,
  });
}

/// The guide's first page, or one [topic] of it ("sell", "end-of-day"), in
/// the app's language.
Uri guidePage(String guideUrl, [String? topic]) => pageInAppLanguage(
    topic == null ? guideUrl : '${guideUrl.replaceFirst(RegExp(r'/+$'), '')}/$topic');

/// "How to use Suqe": opens the guide in the phone's browser.  With a
/// [topic], "Read more in the guide", where that is explained; `npm run
/// check:guide` in web/ fails on a topic that is not there.
///
/// Nothing until the app knows where the guide is — it asks the server on
/// start, and keeps the answer — rather than a link that goes nowhere.
class GuideLink extends StatelessWidget {
  const GuideLink({super.key, this.topic});

  /// Open the guide at this topic rather than at its first page.
  final String? topic;

  @override
  Widget build(BuildContext context) {
    final guide = AppScope.of(context).about.guideUrl;
    if (guide == null) return const SizedBox.shrink();
    return TextButton.icon(
      icon: const Icon(Icons.menu_book_outlined, size: 20),
      label: Text(topic == null ? tr('How to use Suqe') : tr('Read more in the guide')),
      onPressed: () => openLink(context, guidePage(guide, topic)),
    );
  }
}
