/// A worker's counter offer: a different rate and/or start date proposed on
/// an application or invitation (panel feedback, 2026-12-07).
class CounterOffer {
  const CounterOffer({
    required this.id,
    required this.proposedRate,
    required this.proposedStartDate,
    required this.message,
    required this.status,
  });

  final int id;
  final double? proposedRate;

  /// "YYYY-MM-DD" or ''.
  final String proposedStartDate;
  final String message;

  /// pending, accepted, declined or withdrawn.
  final String status;

  bool get isPending => status == 'pending';

  static CounterOffer? fromJson(dynamic json) {
    if (json is! Map) return null;
    final id = json['id'];
    final rate = json['proposed_rate'];
    return CounterOffer(
      id: id is num ? id.toInt() : int.tryParse('$id') ?? 0,
      proposedRate: rate == null ? null : double.tryParse('$rate'),
      proposedStartDate: '${json['proposed_start_date'] ?? ''}',
      message: '${json['message'] ?? ''}',
      status: '${json['status'] ?? 'pending'}',
    );
  }
}
