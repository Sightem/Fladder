import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart' as dto;
import 'package:fladder/localization_delegates.dart';
import 'package:fladder/models/home_model.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/items/series_model.dart';
import 'package:fladder/models/settings/home_settings_model.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/screens/dashboard/mobile_home_view.dart';
import 'package:fladder/screens/details_screens/mobile_detail_view.dart';

Widget phone(Widget home) => ProviderScope(
  overrides: [
    showSyncButtonProviderProvider.overrideWith((ref) => false),
    offlineStateProvider.overrideWith((ref) => false),
  ],
  child: MaterialApp(
    theme: ThemeData(platform: TargetPlatform.iOS),
    localizationsDelegates: FladderLocalizations.localizationsDelegates,
    home: home,
  ),
);

void main() {
  testWidgets('Home requests its shelves on entry and the hamburger opens the drawer', (tester) async {
    var refreshes = 0;
    final loaded = ValueNotifier(false);
    addTearDown(loaded.dispose);
    final series = SeriesModel.fromBaseDto(const dto.BaseItemDto(name: 'Example series'), null);
    await tester.pumpWidget(
      phone(
        Scaffold(
          drawer: const Drawer(child: Text('Library navigation')),
          body: ValueListenableBuilder<bool>(
            valueListenable: loaded,
            builder: (_, ready, _) => MobileHomeView(
              dashboardData: HomeModel(loading: !ready),
              homeCarouselItems: [if (ready) series],
              combinedItems: const [],
              visibleSections: const [],
              homeSettings: HomeSettingsModel(),
              onRefresh: () async {
                refreshes++;
                loaded.value = true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(refreshes, 1);
    expect(find.text('Example series'), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.menu));
    await tester.pumpAndSettle();
    expect(find.text('Library navigation').hitTestable(), findsOneWidget);
    expect(refreshes, 1);
  });

  testWidgets('Series details render episode controls with and without media tracks', (tester) async {
    final episode = EpisodeModel.fromBaseDto(const dto.BaseItemDto(name: 'Example episode', indexNumber: 1), null);
    final tracks = VersionStreamModel(
      name: 'Example',
      index: 0,
      defaultAudioStreamIndex: null,
      defaultSubStreamIndex: null,
      videoStreams: [VideoStreamModel.fromMediaStream(const dto.MediaStream(height: 1080))],
      audioStreams: [AudioStreamModel.fromMediaStream(const dto.MediaStream(channels: 6))],
      subStreams: [],
    );
    for (final hasTracks in [false, true]) {
      final streams = MediaStreamsModel(versionStreams: [if (hasTracks) tracks]);
      final series = SeriesModel.fromBaseDto(
        const dto.BaseItemDto(name: 'Example series'),
        null,
      ).copyWith(availableEpisodes: [episode.copyWith(mediaStreams: streams)]);
      await tester.pumpWidget(
        phone(MobileSeriesDetailView(details: series, onRefresh: () async {}, extraActions: (_) => [])),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('1080p'), hasTracks ? findsOneWidget : findsNothing);
      expect(find.text('5.1'), hasTracks ? findsOneWidget : findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Play S${episode.season}:E${episode.episode}'), findsOneWidget);
    }
  });
}
