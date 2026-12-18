/// A trusted person who receives alerts.
class Guardian {
  const Guardian({
    required this.id,
    required this.name,
    required this.phone,
    required this.relation,
    this.canSeeLocation = true,
  });

  /// Format validation only. No call or SMS is sent.
  static bool validPhone(String phone) {
    final value = phone.trim();
    if (!RegExp(r'^\+?[0-9]+(?:[ -][0-9]+)*$').hasMatch(value)) return false;
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length >= 10 &&
        digits.length <= 15 &&
        !value.startsWith('+0') &&
        RegExp(r'[1-9]').hasMatch(digits);
  }

  bool get isValid => name.trim().isNotEmpty && validPhone(phone);

  final String id;
  final String name;
  final String phone;
  final String relation;

  /// Per-guardian privacy switch: can this person see live location and journey?
  final bool canSeeLocation;

  Guardian copyWith({
    String? id,
    String? name,
    String? phone,
    String? relation,
    bool? canSeeLocation,
  }) {
    return Guardian(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      relation: relation ?? this.relation,
      canSeeLocation: canSeeLocation ?? this.canSeeLocation,
    );
  }

  factory Guardian.fromJson(Map<String, dynamic> json) => Guardian(
    id: json['id'] as String,
    name: json['name'] as String,
    phone: json['phone'] as String,
    relation: json['relation'] as String? ?? 'Other',
    canSeeLocation: json['canSeeLocation'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'relation': relation,
    'canSeeLocation': canSeeLocation,
  };
}
