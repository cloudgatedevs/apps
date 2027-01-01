import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _fontNotices = {
  'Outfit': 'assets/Outfit-LICENSE.txt',
  'Nest Han': 'assets/fonts/NestHan-LICENSE.txt',
  'Nest Numerals': 'assets/fonts/NestNumerals-LICENSE.txt',
  'Noto Color Emoji': 'assets/fonts/NotoColorEmoji-LICENSE.txt',
};

bool _registered = false;

// Register once per app, outside widget rebuilds and account changes. Read the
// bundled texts only when the registry is opened, including any format notes.
void registerNestFontLicenses() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    for (final notice in _fontNotices.entries) {
      yield LicenseEntryWithLineBreaks([
        notice.key,
      ], await rootBundle.loadString(notice.value));
    }
  });
}
