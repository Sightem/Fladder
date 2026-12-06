import 'package:flutter/foundation.dart';

import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';

bool get canControlScreenBrightness =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

Future<double?> getAppScreenBrightness() async {
  if (!canControlScreenBrightness) return null;
  try {
    final value = await ScreenBrightnessPlatform.instance.application;
    if (value.isFinite) return value.clamp(0.0, 1.0).toDouble();
  } catch (_) {}
  try {
    final value = await ScreenBrightnessPlatform.instance.system;
    if (value.isFinite) return value.clamp(0.0, 1.0).toDouble();
  } catch (_) {}
  return null;
}

Future<void> setAppScreenBrightness(double brightness) async {
  if (!canControlScreenBrightness) return;
  try {
    await ScreenBrightnessPlatform.instance.setApplicationScreenBrightness(brightness.clamp(0.0, 1.0).toDouble());
  } catch (_) {}
}

Future<void> resetAppScreenBrightness() async {
  if (!canControlScreenBrightness) return;
  try {
    await ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
  } catch (_) {}
}
