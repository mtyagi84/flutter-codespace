import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/theme/mobile_document_theme.dart';
import 'package:sakal/core/utils/responsive.dart';

import '../../test_helpers/pump_app.dart';

/// Records offline saves. A re-save of a LOCAL- draft replaces it in place,
/// as SyncEngine.queueDraft does against the real queue.
class TouchQueue extends SyncEngine {
  TouchQueue() : super(null);
  final payloads = <Map<String, dynamic>>[];
  final ids = <String>[];
  int _next = 0;

  @override
  Future<void> enqueue(
      {required String documentType,
      required String documentId,
      required String endpoint,
      required Map<String, dynamic> payload}) async {
    ids.add(documentId);
    payloads.add(payload);
  }

  @override
  Future<String> queueDraft(
      {required String documentType,
      required String numberField,
      required String endpoint,
      required Map<String, dynamic> payload,
      required Future<void> Function(String localId) cache}) async {
    final number = (payload['p_header'] as Map<String, dynamic>)[numberField] as String?;
    if (number != null && number.startsWith('LOCAL-')) {
      final i = ids.indexOf(number);
      expect(i, isNot(-1), reason: 'a pending draft can only replace itself');
      payloads[i] = payload;
      await cache(number);
      return number;
    }
    final id = 'LOCAL-${++_next}-abcdef';
    await enqueue(documentType: documentType, documentId: id, endpoint: endpoint, payload: payload);
    await cache(id);
    return id;
  }

  @override
  Future<bool> replacePending(
      {required String documentType, required String documentId, required Map<String, dynamic> payload}) async {
    final i = ids.indexOf(documentId);
    if (i == -1) return false;
    payloads[i] = payload;
    return true;
  }

  @override
  Future<Set<String>> pendingDocumentIds(String documentType) async => ids.toSet();

  @override
  Stream<bool> watchIsPending(String documentType, String documentId) => Stream.value(ids.contains(documentId));
}

Override touchMenu(String route, {bool add = true, bool edit = true, bool approve = true}) =>
    menuProvider.overrideWith((ref) => [
          MenuModule(moduleCode: 'FIN', moduleName: 'Finance', serialNo: 1, groups: [
            MenuGroup(groupCode: 'FIN-VCH', groupName: 'Vouchers', serialNo: 1, features: [
              MenuFeature(
                  featureCode: route,
                  featureName: route,
                  screenName: route,
                  serialNo: 1,
                  addAllowed: add,
                  editAllowed: edit,
                  approveAllowed: approve,
                  copyAllowed: add,
                  excelUploadAllowed: false)
            ])
          ])
        ]);

Future<void> startTouch(WidgetTester t, Widget page, List<Override> overrides,
    {bool offline = false, Size size = const Size(390, 844)}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  await pumpApp(t, TouchLayoutScope(enabled: true, child: MobileDocumentTheme(enabled: true, child: page)),
      overrides: overrides, session: testSession(offlineMode: offline));
  await t.pumpAndSettle();
}

Future<void> tapText(WidgetTester t, String label, {bool first = false}) async {
  final f = first ? find.text(label).first : find.text(label).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder labelled(String name) =>
    find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == name);

Future<void> enterLabelled(WidgetTester t, String field, String value, {int index = 0}) async {
  if (labelled(field).evaluate().length <= index) {
    await t.scrollUntilVisible(labelled(field).at(index), 160, scrollable: find.byType(Scrollable).first);
  }
  final f = labelled(field).at(index);
  await t.ensureVisible(f);
  await t.enterText(f, value);
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pumpAndSettle();
}

/// Rotate, widen to a tablet and return to a phone with data entered.
Future<void> rotateTouch(WidgetTester t) async {
  for (final size in [const Size(844, 390), const Size(1024, 1366), const Size(390, 844)]) {
    t.view.physicalSize = size;
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }
}
