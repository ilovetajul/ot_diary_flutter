import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/profile_restore_reconciler.dart';
// Regression coverage for cloud/local restore precedence and late sync races.
void main(){group('ProfileRestoreReconciler',(){
 test('adopts cloud value after set-if-absent collision',(){expect(ProfileRestoreReconciler.shouldAdoptCloudValue(cachedValue:60000.0,queuedValue:60000.0,cloudValue:72000.0),isTrue);});
 test('does not overwrite a newer local edit after delayed sync',(){expect(ProfileRestoreReconciler.shouldAdoptCloudValue(cachedValue:65000.0,queuedValue:60000.0,cloudValue:72000.0),isFalse);});
 test('does not adopt a missing cloud value',(){expect(ProfileRestoreReconciler.shouldAdoptCloudValue(cachedValue:'backup',queuedValue:'backup',cloudValue:null),isFalse);});
});}
