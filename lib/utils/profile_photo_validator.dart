/// Validates the binary signature and size of profile images before upload.
class ProfilePhotoValidator {
  static const int maxBytes = 5 * 1024 * 1024;

  static String? detectExtension(List<int> header, int fileSize) {
    if (fileSize <= 0 || fileSize >= maxBytes || header.length < 8) {
      return null;
    }
    if (header.length >= 3 &&
        header[0] == 0xFF &&
        header[1] == 0xD8 &&
        header[2] == 0xFF) {
      return 'jpg';
    }
    const png = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    if (header.length >= png.length &&
        List<int>.generate(png.length, (i) => header[i]).join(',') ==
            png.join(',')) {
      return 'png';
    }
    if (header.length >= 12 &&
        String.fromCharCodes(header.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(header.sublist(8, 12)) == 'WEBP') {
      return 'webp';
    }
    return null;
  }
}
