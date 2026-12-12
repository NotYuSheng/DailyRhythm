/// Money spent on something that isn't a meal: a group event (a farewell
/// dinner, KTV, a wedding), a gift, or a cab ride. Kept apart from meals so
/// food spending means food.
class SpendingEntry {
  static const event = 'event';
  static const gift = 'gift';
  static const other = 'other';
  static const cab = 'cab';

  /// What the events-and-gifts screen offers; cabs have their own.
  static const categories = [event, gift, other];
  static const labels = {event: 'Event', gift: 'Gift', other: 'Other', cab: 'Cab'};

  /// Ways to get a cab, offered first; anything else can be typed.
  static const cabApps = ['Grab', 'Gojek', 'TADA', 'Zig', 'Ryde', 'Street taxi'];

  /// Why a cab was taken rather than something cheaper.
  static const cabReasons = {
    'late': 'Running late',
    'rain': 'Raining',
    'tired': 'Tired',
    'carrying': 'Carrying stuff',
    'others': 'With others',
    'night': 'Late night',
    'easier': 'Just easier',
  };

  final int? id;
  final DateTime date;
  final DateTime? time;
  final String label;
  final double amount;
  final String currency;
  final String category;
  final String? notes;
  final String? rawText; // original Daylio line, when imported

  /// For a cab: why it was taken ([cabReasons] keys, or typed words).
  final List<String> reasons;

  bool get isCab => category == cab;

  SpendingEntry({
    this.id,
    required this.date,
    this.time,
    required this.label,
    required this.amount,
    this.currency = 'SGD',
    this.category = event,
    this.notes,
    this.rawText,
    this.reasons = const [],
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'date': date.toIso8601String(),
        'time': time?.toIso8601String(),
        'label': label,
        'amount': amount,
        'currency': currency,
        'category': category,
        'notes': notes,
        'raw_text': rawText,
        'reasons': reasons.isEmpty ? null : reasons.join(','),
      };

  factory SpendingEntry.fromMap(Map<String, dynamic> map) => SpendingEntry(
        id: map['id'] as int?,
        date: DateTime.parse(map['date'] as String),
        time: map['time'] == null ? null : DateTime.parse(map['time'] as String),
        label: map['label'] as String,
        amount: (map['amount'] as num).toDouble(),
        currency: map['currency'] as String? ?? 'SGD',
        category: map['category'] as String? ?? event,
        notes: map['notes'] as String?,
        rawText: map['raw_text'] as String?,
        reasons: switch (map['reasons']) {
          final String r when r.isNotEmpty => r.split(','),
          _ => const [],
        },
      );
}
