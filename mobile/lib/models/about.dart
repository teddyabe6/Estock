/// Who runs Suqe and how to reach its support (GET /app/about).
///
/// Set in the platform console, so a new support number needs no new app.
/// Kept on the phone too, so the help screen still has a number to call
/// when there is no connection.
class About {
  const About({
    this.operatorName = 'Suqe',
    this.supportPhone,
    this.supportTelegram,
    this.supportEmail,
    this.taxNotice = true,
    this.guideUrl,
    this.privacyUrl,
    this.termsUrl,
    this.deleteAccountUrl,
  });

  final String operatorName;

  /// "+2519…", or null when the operator has not given one.
  final String? supportPhone;

  /// The bare Telegram username, "suqe_support".
  final String? supportTelegram;
  final String? supportEmail;

  /// Whether receipts and proformas say they are not tax documents.  On
  /// until the operator, with an accountant's word, turns it off.
  final bool taxNotice;

  /// The pages the web app serves, opened in the phone's browser.  The
  /// guide says how to use Suqe, step by step; a topic of it is one more
  /// word on the end of its address.
  final String? guideUrl;
  final String? privacyUrl;
  final String? termsUrl;
  final String? deleteAccountUrl;

  bool get hasSupport =>
      supportPhone != null || supportTelegram != null || supportEmail != null;

  factory About.fromJson(Map<String, dynamic> json) {
    final support =
        Map<String, dynamic>.from((json['support'] as Map?) ?? const {});
    final links = Map<String, dynamic>.from((json['links'] as Map?) ?? const {});
    String? text(Object? value) {
      final typed = (value as String?)?.trim();
      return typed == null || typed.isEmpty ? null : typed;
    }

    return About(
      operatorName: text(json['operator_name']) ?? 'Suqe',
      supportPhone: text(support['phone']),
      supportTelegram: text(support['telegram']),
      supportEmail: text(support['email']),
      taxNotice: json['tax_notice'] as bool? ?? true,
      guideUrl: text(links['guide']),
      privacyUrl: text(links['privacy']),
      termsUrl: text(links['terms']),
      deleteAccountUrl: text(links['delete_account']),
    );
  }

  Map<String, dynamic> toJson() => {
        'operator_name': operatorName,
        'support': {
          'phone': supportPhone,
          'telegram': supportTelegram,
          'email': supportEmail,
        },
        'tax_notice': taxNotice,
        'links': {
          'guide': guideUrl,
          'privacy': privacyUrl,
          'terms': termsUrl,
          'delete_account': deleteAccountUrl,
        },
      };
}
