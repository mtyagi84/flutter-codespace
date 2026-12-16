import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/errors/error_presenter.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';

DioException _postgrestError(Map<String, dynamic> body) {
  final options = RequestOptions(path: '/rih_grn_headers');
  return DioException(
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: 403, data: body),
    type: DioExceptionType.badResponse,
  );
}

void main() {
  group('ErrorPresenter — location access refusal (RLS 42501)', () {
    test('explains a refused write in terms of location access', () {
      final msg = ErrorPresenter.format(
        _postgrestError({'code': '42501', 'message': 'new row violates row-level security policy for table "rih_grn_headers"'}),
        action: 'save this GRN',
      );
      expect(msg, "You don't have access to this location, so you can't save this GRN.");
    });

    test('other PostgREST errors still show their own message', () {
      final msg = ErrorPresenter.format(
        _postgrestError({'code': 'P0001', 'message': 'Period is closed for 2026-01.'}),
        action: 'save this GRN',
      );
      expect(msg, 'Period is closed for 2026-01.');
    });
  });

  group('onlyAccessibleLocations', () {
    final all = [
      {'id': 'store', 'location_name': 'Store', 'group_id': 'g1'},
      {'id': 'shop-a', 'location_name': 'Shop A', 'group_id': 'g2'},
      {'id': 'shop-b', 'location_name': 'Shop B', 'group_id': 'g3'},
    ];

    test('keeps only permitted locations and preserves extra columns', () {
      final out = onlyAccessibleLocations(all, [
        {'id': 'shop-a', 'location_name': 'Shop A'},
      ]);
      expect(out, [
        {'id': 'shop-a', 'location_name': 'Shop A', 'group_id': 'g2'},
      ]);
    });

    test('no permitted locations yields an empty list, never everything', () {
      expect(onlyAccessibleLocations(all, const []), isEmpty);
    });
  });
}
