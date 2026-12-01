class ProfileRestoreReconciler {
 static bool shouldAdoptCloudValue({required Object? cachedValue,required Object? queuedValue,required Object? cloudValue})=>cloudValue!=null && cachedValue==queuedValue;
}
