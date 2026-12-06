import 'package:flutter/foundation.dart';

import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';

bool get canControlScreenBrightness =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

Future<void> setAppScreenBrightness(double brightness) async {
  if (!canControlScreenBrightness) return;
  await ScreenBrightnessPlatform.instance.setApplicationScreenBrightness(brightness);
}

Future<void> resetAppScreenBrightness() async {
  if (!canControlScreenBrightness) return;
  await ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
}
