import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/models/information_model.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

class InformationProviderModel {
  final InformationModel? model;
  final bool loading;
  InformationProviderModel({
    this.model,
    this.loading = false,
  });

  InformationProviderModel copyWith({
    InformationModel? model,
    bool? loading,
  }) {
    return InformationProviderModel(
      model: model ?? this.model,
      loading: loading ?? this.loading,
    );
  }
}

final informationProvider =
    StateNotifierProvider.autoDispose.family<InformationNotifier, InformationProviderModel, String>((ref, id) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return InformationNotifier(ref);
});

class InformationNotifier extends StateNotifier<InformationProviderModel> {
  InformationNotifier(this.ref) : super(InformationProviderModel());

  final Ref ref;

  JellyService get api => ref.read(jellyApiProvider);

  Future<Response?> getItemInformation(ItemBaseModel item) async {
    state = state.copyWith(loading: true);
    try {
      final response = await api.usersUserIdItemsItemIdGetBaseItem(itemId: item.id);
      if (!mounted) return response;
      await Future.delayed(const Duration(milliseconds: 250));
      if (!mounted) return response;
      state = state.copyWith(model: InformationModel.fromResponse(response.body));
      return response;
    } catch (_) {
      return null;
    } finally {
      if (mounted) {
        state = state.copyWith(loading: false);
      }
    }
  }
}
