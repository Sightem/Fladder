import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/models/items/channel_model.dart';
import 'package:fladder/models/items/channel_program.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

part 'channel_details_provider.g.dart';

@riverpod
class ChannelDetails extends _$ChannelDetails {
  JellyService get api => ref.read(jellyApiProvider);
  int _fetchId = 0;

  @override
  ChannelModel? build(String id) {
    ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
    return null;
  }

  @override
  bool updateShouldNotify(ChannelModel? previous, ChannelModel? next) => !identical(previous, next);

  Future<void> fetchDetails(String id) async {
    final fetchId = ++_fetchId;
    final channelResponse = await api.usersUserIdItemsItemIdGet(itemId: id);
    if (!ref.mounted || fetchId != _fetchId) return;
    final channelModel = channelResponse.body;
    if (channelModel is! ChannelModel) return;
    state = channelModel;

    final programsResponse = await api.liveTvChannelPrograms(
      channelIds: [state?.id ?? id],
      minEndDate: DateTime.now(),
    );
    if (!ref.mounted || fetchId != _fetchId) return;

    state = state?.copyChannelWith(
      programs: programsResponse.body?.items?.map((e) => ChannelProgram.fromBaseDto(e, ref)).toList() ?? [],
    );
  }
}
