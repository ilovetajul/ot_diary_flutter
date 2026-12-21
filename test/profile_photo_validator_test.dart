import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/profile_photo_validator.dart';

void main() {
  test('detects JPEG, PNG and WebP from file signatures', () {
    expect(
      ProfilePhotoValidator.detectExtension([0xFF, 0xD8, 0xFF, 0, 0, 0, 0, 0], 100),
      'jpg',
    );
    expect(
      ProfilePhotoValidator.detectExtension(
        [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
        100,
      ),
      'png',
    );
    expect(
      ProfilePhotoValidator.detectExtension(
        [82, 73, 70, 70, 0, 0, 0, 0, 87, 69, 66, 80],
        100,
      ),
      'webp',
    );
  });

  test('rejects unsupported signatures and unsafe file sizes', () {
    expect(ProfilePhotoValidator.detectExtension(List.filled(12, 0), 100), isNull);
    expect(ProfilePhotoValidator.detectExtension([0xFF, 0xD8, 0xFF], 100), isNull);
    expect(ProfilePhotoValidator.detectExtension([0xFF, 0xD8, 0xFF, 0, 0, 0, 0, 0], 0), isNull);
    expect(
      ProfilePhotoValidator.detectExtension(
        [0xFF, 0xD8, 0xFF, 0, 0, 0, 0, 0],
        ProfilePhotoValidator.maxBytes,
      ),
      isNull,
    );
  });
}
