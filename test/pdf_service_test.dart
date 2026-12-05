import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/services/pdf_service.dart';

void main() {
  test('maps one-based month numbers to the correct PDF month names', () {
    expect(PdfService.monthNameFor(1), 'January');
    expect(PdfService.monthNameFor(2), 'February');
    expect(PdfService.monthNameFor(12), 'December');
  });

  test('rejects invalid PDF month numbers instead of indexing out of range', () {
    expect(() => PdfService.monthNameFor(0), throwsArgumentError);
    expect(() => PdfService.monthNameFor(13), throwsArgumentError);
  });
}
