/// Safe reads from server JSON (numbers may arrive as text from Postgres NUMERIC).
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
    return v is List ? [for (final x in v) '$x'] : const [];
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

  double d(String k, [double or = 0]) {
    final v = this[k];
    if (v is num) return v.toDouble();
    return double.tryParse('${v ?? ''}') ?? or;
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

  DateTime? date(String k) {
    final v = this[k];
    return v == null ? null : DateTime.tryParse('$v')?.toLocal();
  }
}

/// Plan kinds the server knows.
String planKindLabel(String? kind) => switch (kind) {
      'daily' => 'Daily plan',
      'alternate' => 'Alternate-day plan',
      'pack' => 'Jar pack',
      'monthly_bill' => 'Monthly bill',
      _ => 'Plan',
    };

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  final t = parts.take(2).map((p) => p[0].toUpperCase()).join();
  return t.isEmpty ? 'J' : t;
}
