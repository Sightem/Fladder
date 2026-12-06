import 'dart:async';
import 'dart:developer';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/models/items/channel_model.dart';
import 'package:fladder/models/items/channel_program.dart';
import 'package:fladder/models/live_tv_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

part 'live_tv_provider.g.dart';

@Riverpod(keepAlive: true)
class LiveTv extends _$LiveTv {
  JellyService get api => ref.read(jellyApiProvider);

  int _dashboardGeneration = 0;
  bool _hasLoadedDashboard = false;
  bool get hasLoadedDashboard => _hasLoadedDashboard;

  @override
  LiveTvModel build() {
    ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
    _dashboardGeneration++;
    _hasLoadedDashboard = false;
    final now = DateTime.now();
    final minutesSinceMidnight = now.hour * 60 + now.minute;
    final roundedTo15 = (minutesSinceMidnight ~/ 15) * 15;
    final startDate = DateTime(now.year, now.month, now.day).add(Duration(minutes: roundedTo15 - 15));
    final model = LiveTvModel(
      startDate: startDate,
      endDate: startDate.add(const Duration(hours: 16)),
    );
    Future.microtask(() {
      if (!ref.mounted) return;
      unawaited(fetchDashboard());
    });
    return model;
  }

  Future<LiveTvModel> fetchDashboard() async {
    final generation = ++_dashboardGeneration;
    try {
      final channelsResponse = await api.liveTvChannelsGet();
      if (!ref.mounted || generation != _dashboardGeneration) return state;
      final channels = channelsResponse.body?.items?.map((e) => ChannelModel.fromBaseDto(e, ref)).toList() ?? [];

      final now = DateTime.now();
      final minutesSinceMidnight = now.hour * 60 + now.minute;
      final roundedTo15 = (minutesSinceMidnight ~/ 15) * 15;
      final startDate = DateTime(now.year, now.month, now.day).add(Duration(minutes: roundedTo15 - 15));
      final endDate = startDate.add(const Duration(hours: 16));
      _hasLoadedDashboard = true;
      return state = state.copyWith(
        channels: channels,
        loadedChannelIds: {},
        loadingChannelIds: {},
        startDate: startDate,
        endDate: endDate,
      );
    } catch (e) {
      log('LiveTV fetchDashboard failed: $e');
      if (ref.mounted && generation == _dashboardGeneration) {
        _hasLoadedDashboard = true;
      }
      return state;
    }
  }

  Future<List<ChannelProgram>> fetchPrograms(ChannelModel channelProgram) async {
    if (state.channels.isEmpty && !_hasLoadedDashboard) {
      await fetchDashboard();
      if (!ref.mounted) return const [];
    }

    final generation = _dashboardGeneration;
    ChannelModel? existingChannel;
    for (final c in state.channels) {
      if (c.id == channelProgram.id) {
        existingChannel = c;
        break;
      }
    }

    if (state.loadedChannelIds.contains(channelProgram.id)) {
      return existingChannel?.programs ?? <ChannelProgram>[];
    }

    if (state.loadingChannelIds.contains(channelProgram.id)) {
      return existingChannel?.programs ?? <ChannelProgram>[];
    }
    final newLoading = {...state.loadingChannelIds}..add(channelProgram.id);
    state = state.copyWith(loadingChannelIds: newLoading);

    try {
      final programs = await fetchProgramsForChannel(
        channelProgram,
        startDate: state.startDate,
        endDate: state.endDate,
      );
      if (!ref.mounted || generation != _dashboardGeneration) return const [];

      final updatedChannels = state.channels.map((c) {
        if (c.id == channelProgram.id) {
          return c.copyChannelWith(programs: programs);
        }
        return c;
      }).toList();

      final newLoaded = {...state.loadedChannelIds}..add(channelProgram.id);
      final newLoadingAfter = {...state.loadingChannelIds}..remove(channelProgram.id);

      state = state.copyWith(
        channels: updatedChannels,
        loadedChannelIds: newLoaded,
        loadingChannelIds: newLoadingAfter,
      );
      return programs;
    } catch (e) {
      log('LiveTV fetchPrograms failed for ${channelProgram.id}: $e');
      return existingChannel?.programs ?? <ChannelProgram>[];
    } finally {
      if (ref.mounted && generation == _dashboardGeneration && state.loadingChannelIds.contains(channelProgram.id)) {
        final cleanedLoading = {...state.loadingChannelIds}..remove(channelProgram.id);
        state = state.copyWith(loadingChannelIds: cleanedLoading);
      }
    }
  }

  Future<List<ChannelProgram>> fetchProgramsForChannel(
    ChannelModel channelModel, {
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final effectiveStart = startDate ?? state.startDate;
    final effectiveEnd = (endDate ?? state.endDate).isAfter(effectiveStart)
        ? (endDate ?? state.endDate)
        : effectiveStart.add(const Duration(hours: 16));
    final programsResponse = await api.liveTvChannelPrograms(
      channelIds: [channelModel.id],
      maxStartDate: effectiveEnd.add(const Duration(hours: 2)).toUtc(),
      minEndDate: effectiveStart.toUtc(),
    );

    final programs = programsResponse.body?.items?.map((e) => ChannelProgram.fromBaseDto(e, ref)).toList() ?? [];

    return programs;
  }
}
