import 'dart:developer';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform bridge for iOS storage hygiene (excluding offline media from iCloud Backup).
class IosStorageService {
  IosStorageService._();

  static const MethodChannel _channel = MethodChannel('nl.jknaapen.fladder/ios_storage');
  static final Set<String> _excludedPaths = <String>{};

  /// Marks [directoryPath] with `NSURLIsExcludedFromBackupKey` on iOS so synced
  /// media files are not uploaded to iCloud Backup.
  static Future<bool> excludeFromBackup(String directoryPath) async {
    if (kIsWeb || !Platform.isIOS || directoryPath.isEmpty) {
      return false;
    }
    if (_excludedPaths.contains(directoryPath)) {
      return true;
    }

    try {
      final result = await _channel.invokeMethod<bool>(
        'excludeFromBackup',
        <String, Object>{'path': directoryPath},
      );
      if (result == true) {
        _excludedPaths.add(directoryPath);
        return true;
      }
      return false;
    } catch (e) {
      log('Failed to exclude directory from iCloud backup ($directoryPath): $e');
      return false;
    }
  }

  /// Clears cached excluded-path tracking (for unit tests).
  static void resetCacheForTesting() {
    _excludedPaths.clear();
  }
}
