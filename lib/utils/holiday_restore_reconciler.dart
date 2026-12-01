class HolidayRestoreReconciler {
 static bool applyCloudValue(Set<String> localDates,String date,{required bool cloudExists,Object? cloudValue}){
  if(!cloudExists)return false;
  if(cloudValue==true)return localDates.add(date);
  localDates.remove(date);return false;
 }
}
