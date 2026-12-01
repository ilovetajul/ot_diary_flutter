import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/restore_summary.dart';

void main() {
  test('uses zero defaults for optional restore outcome counters', () {
    const summary = RestoreSummary(
      otRecords: 0,
      targets: 0,
      holidays: 0,
      profileFields: 0,
      pendingSync: false,
    );

    expect(summary.restoredTotal, 0);
    expect(summary.alreadyPresent, 0);
    expect(summary.queuedForSync, 0);
    expect(summary.skipped, 0);
    expect(summary.pendingSync, isFalse);
  });

  test('summarizes restored, already-present, queued and skipped records', () {
    const summary = RestoreSummary(
      otRecords: 4,
      targets: 2,
      holidays: 1,
      profileFields: 3,
      alreadyPresent: 5,
      queuedForSync: 6,
      skipped: 2,
      pendingSync: true,
    );

    expect(summary.restoredTotal, 10);
    expect(summary.alreadyPresent, 5);
    expect(summary.queuedForSync, 6);
    expect(summary.skipped, 2);
    expect(summary.pendingSync, isTrue);
  });
}
