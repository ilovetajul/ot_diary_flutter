import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/holiday_restore_reconciler.dart';
void main(){group('HolidayRestoreReconciler',(){
 test('adds an active cloud holiday',(){final local=<String>{};expect(HolidayRestoreReconciler.applyCloudValue(local,'2026_11_30',cloudExists:true,cloudValue:true),isTrue);expect(local,contains('2026_11_30'));});
 test('removes stale local holiday when cloud has a deletion tombstone',(){final local=<String>{'2026_11_30'};expect(HolidayRestoreReconciler.applyCloudValue(local,'2026_11_30',cloudExists:true,cloudValue:false),isFalse);expect(local,isEmpty);});
 test('does not infer cloud state when unavailable',(){final local=<String>{'2026_11_30'};HolidayRestoreReconciler.applyCloudValue(local,'2026_11_30',cloudExists:false);expect(local,contains('2026_11_30'));});
});}
