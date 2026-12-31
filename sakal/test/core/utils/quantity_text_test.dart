import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/utils/quantity_text.dart';

void main() {
  group('QuantityText', () {
    test('reads plain numbers and treats blank as zero', () {
      expect(QuantityText.parse('2.5'), 2.5);
      expect(QuantityText.parse(' 12 '), 12);
      expect(QuantityText.parse('.5'), 0.5);
      expect(QuantityText.parse(''), 0);
      expect(QuantityText.parse('0'), 0);
    });

    test('refuses a comma, letters, signs and a lone point', () {
      for (final bad in ['2,5', '1,500', 'abc', '-1', '1e3', '.', '1.2.3']) {
        expect(QuantityText.parse(bad), isNull, reason: bad);
      }
    });

    test('names the first bad field', () {
      expect(
          QuantityText.problem([
            ('Pack', 'Soap', '2'),
            ('Loose', 'Soap', '2,5'),
          ]),
          contains('Loose for Soap is "2,5"'));
      expect(QuantityText.problem([('Pack', 'Soap', '2')]), isNull);
    });
  });

  group('PackSplit', () {
    test('keeps 13 units at 12 per carton exact in pack-only mode', () {
      final split = PackSplit.of(13, 12, packOnly: true);
      expect(split.packText, '1.08');
      expect(split.base, 13);
      expect(split.shows('1.08', '0.00'), isTrue);
      expect(split.shows('1.00', '0.00'), isFalse);
    });

    test('splits into whole packs and loose units', () {
      for (final (base, pack, loose) in [(13.0, 1.0, 1.0), (14.0, 1.0, 2.0), (30.0, 2.0, 6.0)]) {
        final split = PackSplit.of(base, 12, packOnly: false);
        expect((split.pack, split.loose), (pack, loose), reason: '$base');
      }
    });
  });

  group('BatchStock', () {
    test('adds the same batch up across lines', () {
      expect(
          BatchStock.overAllocated([
            ('p1', 'B1', 'batch B1', 2, 3),
            ('p1', 'B1', 'batch B1', 2, 3),
          ]),
          contains('Only 3.00 of batch B1'));
      expect(BatchStock.overAllocated([('p1', 'B1', 'batch B1', 3, 3)]), isNull);
    });
  });
}
