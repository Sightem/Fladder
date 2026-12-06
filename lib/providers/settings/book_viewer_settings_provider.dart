import 'dart:convert';

import 'package:flutter/widgets.dart';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:fladder/util/screen_brightness_helper.dart';

import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/util/debouncer.dart';

enum ReadDirection {
  leftToRight,
  rightToLeft;

  String toMap() => name;
  static ReadDirection fromMap(String? map) {
    return ReadDirection.values.firstWhereOrNull((element) => element.name == map) ?? ReadDirection.leftToRight;
  }
}

enum InitZoomState {
  contained,
  covered;

  String toMap() => name;

  static InitZoomState fromMap(String? map) {
    return InitZoomState.values.firstWhereOrNull((element) => element.name == map) ?? InitZoomState.contained;
  }
}

enum GestureCache {
  contained,
  covered;

  String toMap() => name;

  static InitZoomState fromMap(String? map) {
    return InitZoomState.values.firstWhereOrNull((element) => element.name == map) ?? InitZoomState.contained;
  }
}

class BookViewerSettingsModel {
  final double? screenBrightness;
  final ReadDirection readDirection;
  final InitZoomState initZoomState;
  final bool cachePageZoom;
  final bool keepPageZoom;
  final bool disableScrollOnZoom;

  BookViewerSettingsModel({
    this.screenBrightness,
    this.readDirection = ReadDirection.leftToRight,
    this.initZoomState = InitZoomState.contained,
    this.cachePageZoom = false,
    this.keepPageZoom = true,
    this.disableScrollOnZoom = false,
  });

  BookViewerSettingsModel copyWith({
    ValueGetter<double?>? screenBrightness,
    ReadDirection? readDirection,
    InitZoomState? initZoomState,
    bool? cachePageZoom,
    bool? keepPageZoom,
    bool? disableScrollOnZoom,
  }) {
    return BookViewerSettingsModel(
      screenBrightness: screenBrightness != null ? screenBrightness.call() : this.screenBrightness,
      readDirection: readDirection ?? this.readDirection,
      initZoomState: initZoomState ?? this.initZoomState,
      cachePageZoom: cachePageZoom ?? this.cachePageZoom,
      keepPageZoom: keepPageZoom ?? this.keepPageZoom,
      disableScrollOnZoom: disableScrollOnZoom ?? this.disableScrollOnZoom,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'screenBrightness': screenBrightness,
      'readDirection': readDirection.toMap(),
      'initZoomState': initZoomState.toMap(),
      'cachePageZoom': cachePageZoom,
      'keepPageZoom': keepPageZoom,
      'disableScrollOnZoom': disableScrollOnZoom,
    };
  }

  factory BookViewerSettingsModel.fromMap(Map<String, dynamic> map) {
    return BookViewerSettingsModel(
      screenBrightness: (map['screenBrightness'] as num?)?.toDouble(),
      readDirection: ReadDirection.fromMap(map['readDirection'] as String?),
      initZoomState: InitZoomState.fromMap(map['initZoomState'] as String?),
      cachePageZoom: map['cachePageZoom'] as bool? ?? false,
      keepPageZoom: map['keepPageZoom'] as bool? ?? true,
      disableScrollOnZoom: map['disableScrollOnZoom'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BookViewerSettingsModel &&
        other.screenBrightness == screenBrightness &&
        other.readDirection == readDirection &&
        other.initZoomState == initZoomState &&
        other.cachePageZoom == cachePageZoom &&
        other.keepPageZoom == keepPageZoom &&
        other.disableScrollOnZoom == disableScrollOnZoom;
  }

  @override
  int get hashCode => Object.hash(
        screenBrightness,
        readDirection,
        initZoomState,
        cachePageZoom,
        keepPageZoom,
        disableScrollOnZoom,
      );

  String toJson() => json.encode(toMap());

  factory BookViewerSettingsModel.fromJson(String source) => BookViewerSettingsModel.fromMap(json.decode(source));
}

final bookViewerSettingsProvider = StateNotifierProvider<BookViewerSettingsNotifier, BookViewerSettingsModel>((ref) {
  return BookViewerSettingsNotifier(ref);
});

class BookViewerSettingsNotifier extends StateNotifier<BookViewerSettingsModel> {
  BookViewerSettingsNotifier(this.ref) : super(BookViewerSettingsModel());

  final Ref ref;

  final Debouncer _debouncer = Debouncer(const Duration(seconds: 1));

  @override
  set state(BookViewerSettingsModel value) {
    super.state = value;
    _debouncer.run(() {
      if (!mounted) return;
      ref.read(sharedUtilityProvider).bookViewSettings = state;
    });
  }

  @override
  void dispose() {
    _debouncer.dispose();
    super.dispose();
  }

  void setScreenBrightness(double? value) async {
    if (!canControlScreenBrightness) return;
    state = state.copyWith(
      screenBrightness: () => value,
    );
    if (state.screenBrightness != null) {
      await setAppScreenBrightness(state.screenBrightness!);
    } else {
      await resetAppScreenBrightness();
    }
  }

  void setSavedBrightness() {
    if (state.screenBrightness != null) {
      setAppScreenBrightness(state.screenBrightness!);
    }
  }

  void update(BookViewerSettingsModel Function(BookViewerSettingsModel state) outgoing) => state = outgoing(state);
}
