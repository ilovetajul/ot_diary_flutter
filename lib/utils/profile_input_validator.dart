/// Shared client-side limits kept in sync with database.rules.json.
class ProfileInputValidator {
 static const double maxBasicSalary=100000000, maxAllowance=100000000, maxOtRate=1000000;
 static const int maxNameLength=100, maxIdLength=100, maxEmailLength=254;
 static double? parseNonNegativeFinite(String input,{double max=double.infinity}) {
  final value=double.tryParse(input.trim());
  if(value==null || !value.isFinite || value<0 || value>max) return null;
  return value;
 }
 static bool isValidName(String input){final v=input.trim();return v.isNotEmpty && v.length<=maxNameLength;}
 static bool isValidId(String input)=>input.trim().length<=maxIdLength;
 static bool isValidEmail(String input){final v=input.trim();return v.isNotEmpty && v.length<=maxEmailLength && v.contains('@') && !v.startsWith('@') && !v.endsWith('@');}
}
