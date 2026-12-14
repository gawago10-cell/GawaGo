/// The worker's "work finished" confirmation on a hired application, with its
/// optional note and proof (panel feedback, 2026-12-07). The household's
/// confirmation is marking the job done.
class CompletionProof {
  const CompletionProof({
    required this.id,
    required this.kind,
    required this.url,
  });

  final int id;

  /// 'photo' or 'video'.
  final String kind;
  final String url;

  bool get isVideo => kind == 'video';

  static CompletionProof? fromJson(dynamic json) {
    if (json is! Map) return null;
    final id = json['id'];
    return CompletionProof(
      id: id is num ? id.toInt() : int.tryParse('$id') ?? 0,
      kind: '${json['kind'] ?? ''}',
      url: '${json['url'] ?? ''}',
    );
  }

  static List<CompletionProof> listFrom(dynamic json) => [
    if (json is List)
      for (final item in json)
        ?CompletionProof.fromJson(item),
  ];
}
