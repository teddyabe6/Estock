import 'money_in.dart' show transfers;

class Branch {
  const Branch({
    required this.id,
    required this.name,
    this.isDefault = false,
    this.isActive = true,
  });

  final String id;
  final String name;
  final bool isDefault;

  /// Open for business.  A closed branch is still one somebody may look
  /// at, but nobody sells there until it opens again.
  final bool isActive;

  factory Branch.fromJson(Map<String, dynamic> json) => Branch(
        id: json['id'] as String,
        name: json['name'] as String,
        isDefault: json['is_default'] as bool? ?? false,
        isActive: json['is_active'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'is_default': isDefault,
        'is_active': isActive,
      };
}

/// Who is signed in, for which business, and what they are allowed to see.
///
/// The permission list mirrors what the server enforces; it decides what to
/// show, never what is allowed.
class UserSession {
  const UserSession({
    required this.userId,
    required this.fullName,
    this.email,
    required this.tenantId,
    required this.tenantName,
    required this.currency,
    required this.role,
    required this.permissions,
    required this.branches,
    this.readOnly = false,
    this.subscriptionMessage,
    this.paymentUnderReview = false,
    this.defaultTaxRate,
    this.deletionDueOn,
    this.relatedAtTill = false,
    this.checkedWays = const {},
    this.asksForNumber = false,
    this.eveningIsReady = false,
    this.eveningIsOn = false,
  });

  final String userId;
  final String fullName;

  /// Empty for somebody who signed up, or joined, with only a phone number.
  final String? email;
  final String tenantId;
  final String tenantName;
  final String currency;
  final String role;
  final List<String> permissions;
  final List<Branch> branches;
  final bool readOnly;
  final String? subscriptionMessage;

  /// A slip the owner sent for the plan that Suqe has not checked yet.
  final bool paymentUnderReview;

  /// The tax a sale adds when a product has no rate of its own, as a share
  /// (0.15 is 15%); null when the shop charges none.  The till needs it to
  /// show the total the server will work out.
  final double? defaultTaxRate;

  /// The day this shop is erased, because its only owner deleted their
  /// account; null otherwise.  Every screen says so until then.
  final DateTime? deletionDueOn;

  /// The owner chose to show, at the till, what goes with an item just
  /// added. Off unless turned on.
  final bool relatedAtTill;

  /// The ways of paying whose money the till waits to see: those of the
  /// banks that some owner's phone reads.  None while the check is off.
  final Set<String> checkedWays;

  /// The owner has the till check, and no phone of theirs reads messages
  /// (an iPhone cannot): whoever serves types the number of the payment,
  /// and one that was used before is refused.
  final bool asksForNumber;

  /// The evening message can come on Telegram, for somebody who sees the
  /// day's sales, and whether it comes to this person.
  final bool eveningIsReady;
  final bool eveningIsOn;

  /// Whether the till stops for money paid by [method] before it saves.
  bool checks(String? method) =>
      asksForNumber ? transfers.contains(method) : checkedWays.contains(method);

  bool get isOwner => role == 'owner';

  bool can(String permission) => permissions.contains(permission);

  factory UserSession.fromJson(Map<String, dynamic> json) {
    final user = Map<String, dynamic>.from(json['user'] as Map);
    final subscription =
        Map<String, dynamic>.from((json['subscription'] as Map?) ?? const {});
    return UserSession(
      userId: user['id'] as String,
      fullName: user['full_name'] as String,
      email: user['email'] as String?,
      tenantId: json['tenant_id'] as String,
      tenantName: json['tenant_name'] as String,
      currency: json['currency'] as String? ?? 'ETB',
      role: json['role'] as String? ?? '',
      permissions: ((json['permissions'] as List<dynamic>?) ?? const [])
          .map((item) => item.toString())
          .toList(),
      branches: ((json['branches'] as List<dynamic>?) ?? const [])
          .map((item) => Branch.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList(),
      readOnly: subscription['read_only'] as bool? ?? false,
      subscriptionMessage: subscription['message'] as String?,
      paymentUnderReview: subscription['payment_under_review'] as bool? ?? false,
      defaultTaxRate: double.tryParse('${json['default_tax_rate']}'),
      deletionDueOn: DateTime.tryParse('${json['deletion_due_on'] ?? ''}'),
      relatedAtTill: json['related_at_till'] as bool? ?? false,
      checkedWays: {
        if (json['payment_check'] case {'at_till': true, 'ways': final List<dynamic> ways})
          ...ways.cast<String>(),
      },
      asksForNumber: switch (json['payment_check']) {
        {'at_till': true, 'ways': final List<dynamic> ways} => ways.isEmpty,
        _ => false,
      },
      eveningIsReady: _says(json['evening_message'], 'is_ready'),
      eveningIsOn: _says(json['evening_message'], 'is_on'),
    );
  }

  Map<String, dynamic> toJson() => {
        'user': {'id': userId, 'full_name': fullName, 'email': email},
        'tenant_id': tenantId,
        'tenant_name': tenantName,
        'currency': currency,
        'role': role,
        'permissions': permissions,
        'branches': branches.map((branch) => branch.toJson()).toList(),
        'subscription': {
          'read_only': readOnly,
          'message': subscriptionMessage,
          'payment_under_review': paymentUnderReview,
        },
        'default_tax_rate': defaultTaxRate,
        'deletion_due_on': deletionDueOn == null
            ? null
            : '${deletionDueOn!.year.toString().padLeft(4, '0')}-'
                '${deletionDueOn!.month.toString().padLeft(2, '0')}-'
                '${deletionDueOn!.day.toString().padLeft(2, '0')}',
        'related_at_till': relatedAtTill,
        'payment_check': {
          'at_till': asksForNumber || checkedWays.isNotEmpty,
          'ways': checkedWays.toList(),
        },
        'evening_message': {'is_ready': eveningIsReady, 'is_on': eveningIsOn},
      };
}

/// A server from before there was an evening message says nothing of it.
bool _says(Object? part, String what) => part is Map && part[what] == true;
