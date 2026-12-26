/// Safe reads from server JSON (numbers may arrive as text from Postgres).
typedef Json = Map<String, dynamic>;

extension JsonRead on Json {
  Json? m(String k) {
    final v = this[k];
    return v is Map ? v.cast<String, dynamic>() : null;
  }

  List<Json> l(String k) {
    final v = this[k];
    if (v is! List) return const [];
    return [for (final x in v) if (x is Map) x.cast<String, dynamic>()];
  }

  List<String> strings(String k) {
    final v = this[k];
    return v is List ? [for (final x in v) if (x != null) '$x'] : const [];
  }

  int i(String k, [int or = 0]) {
    final v = this[k];
    if (v is num) return v.round();
    return num.tryParse('${v ?? ''}')?.round() ?? or;
  }

  int? iOrNull(String k) {
    final v = this[k];
    if (v == null) return null;
    if (v is num) return v.round();
    return num.tryParse('$v')?.round();
  }

  double? dOrNull(String k) {
    final v = this[k];
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse('$v');
  }

  String s(String k, [String or = '']) {
    final v = this[k];
    return v == null ? or : '$v';
  }

  String? sOrNull(String k) {
    final v = this[k];
    if (v == null) return null;
    final t = '$v';
    return t.isEmpty ? null : t;
  }

  bool b(String k) => this[k] == true;

  /// A timestamp, in India time.
  DateTime? time(String k) {
    final v = this[k];
    if (v == null) return null;
    final t = DateTime.tryParse('$v');
    return t?.toUtc().add(const Duration(hours: 5, minutes: 30));
  }
}
