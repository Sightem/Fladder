import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/wrappers/players/lib_mpv.dart';

void main() {
  test('bitmap tracks always use MPV while text tracks respect the renderer preference', () {
    for (final useLibass in [false, true]) {
      for (final codec in ['pgssub', 'hdmv_pgs_subtitle', 'dvd_subtitle', 'dvb_subtitle']) {
        expect(LibMPV.needsNativeSubtitles(codec, useLibass: useLibass), isTrue, reason: codec);
      }
      for (final codec in ['ass', 'ssa']) {
        expect(LibMPV.needsNativeSubtitles(codec, useLibass: useLibass), useLibass, reason: codec);
      }
      for (final codec in ['subrip', 'webvtt', '']) {
        expect(LibMPV.needsNativeSubtitles(codec, useLibass: useLibass), isFalse, reason: codec);
      }
    }
  });
}
