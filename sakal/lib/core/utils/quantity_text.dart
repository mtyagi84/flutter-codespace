/// Quantities typed into a field.
///
/// The company number formats all use a point for decimals and a comma for
/// grouping, so "2,5" could mean 2.5 or be a grouped number. A comma is
/// therefore rejected with a message instead of guessed — reading "2,5" as
/// zero once turned a 30-unit receipt into 6 units without a word.
abstract final class QuantityText {
  static final _number = RegExp(r'^\d*\.?\d*$');

  /// The value of [text]: 0 when blank, null when it is not a plain number.
  static double? parse(String text) {
    final t = text.trim();
    if (t.isEmpty) return 0;
    if (t == '.' || !_number.hasMatch(t)) return null;
    return double.parse(t);
  }

  /// The value of [text], 0 when blank or not a number. Pair it with
  /// [problem] at save so a bad value is never silently saved as zero.
  static double value(String text) => parse(text) ?? 0;

  /// The first field that is not a plain number, as a message for the user.
  static String? problem(Iterable<(String label, String item, String text)> fields) {
    for (final (label, item, text) in fields) {
      if (parse(text) == null) {
        return '$label for $item is "${text.trim()}", which is not a number. '
            'Use digits and a point for decimals, for example 2.5.';
      }
    }
    return null;
  }
}

/// A base quantity filled into a pack + loose pair, kept exact until the
/// user edits either field.
///
/// Two-decimal field text cannot always hold the source quantity: in
/// pack-only mode, 13 units at 12 per carton shows as 1.08 cartons, and
/// 1.08 × 12 is 12.96 — a false 0.04 shortfall nobody entered.
class PackSplit {
  const PackSplit._(this.base, this.pack, this.loose, this.packText, this.looseText);

  /// Splits [base] for a unit of [factor] base units: whole packs plus
  /// loose units, or fractional packs when loose entry is switched off.
  factory PackSplit.of(double base, double factor, {required bool packOnly}) {
    if (factor <= 1) return PackSplit.saved(base: base, pack: base, loose: 0);
    final pack = packOnly ? base / factor : (base / factor).floorToDouble();
    final loose = packOnly ? 0.0 : base - pack * factor;
    return PackSplit.saved(base: base, pack: pack, loose: loose);
  }

  /// A quantity already saved, so reopening keeps the stored base quantity.
  factory PackSplit.saved({required double base, required double pack, required double loose}) =>
      PackSplit._(base, pack, loose, text(pack), text(loose));

  final double base, pack, loose;
  final String packText, looseText;

  static String text(double value) => value.toStringAsFixed(2);

  /// Whether the fields still show exactly what was filled in.
  bool shows(String pack, String loose) => pack == packText && loose == looseText;
}

/// Batches taken out of stock: a batch cannot give more than it holds now.
/// The same batch can sit on two lines (one product from two source
/// documents), so allocations are added up per product and batch first.
abstract final class BatchStock {
  /// [allocations] are (product id, batch no, label, allocated, available).
  /// A null available means the balance is not known (offline, nothing
  /// fetched): that is not a confirmed zero, so it is not checked here —
  /// the server checks real stock at approval.
  static String? overAllocated(
      Iterable<(String product, String batch, String label, double allocated, num? available)> allocations) {
    final total = <String, double>{};
    final have = <String, num?>{};
    final names = <String, String>{};
    for (final (product, batch, label, allocated, available) in allocations) {
      if (allocated <= 0) continue;
      final key = '$product|$batch';
      total[key] = (total[key] ?? 0) + allocated;
      have[key] = available;
      names[key] = label;
    }
    for (final e in total.entries) {
      final inStock = have[e.key];
      if (inStock != null && e.value > inStock + 0.0001) {
        return 'Only ${inStock.toStringAsFixed(2)} of ${names[e.key]} is in stock, '
            'but ${e.value.toStringAsFixed(2)} is allocated.';
      }
    }
    return null;
  }
}
