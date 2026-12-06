import 'dart:convert';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/api_result.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/item_editing_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/screens/metadata/edit_item.dart';

final editItemProvider =
    StateNotifierProvider.autoDispose<EditItemNotifier, ItemEditingModel>((ref) => EditItemNotifier(ref));

class EditItemNotifier extends StateNotifier<ItemEditingModel> {
  EditItemNotifier(this.ref) : super(ItemEditingModel());

  final Ref ref;

  JellyService get api => ref.read(jellyApiProvider);

  Map<String, dynamic>? get getFields => state.editAbleFields();
  Map<String, dynamic>? get advancedFields => state.editAdvancedAbleFields(ref);

  Future<void> fetchInformation(String id) async {
    state = ItemEditingModel();
    final itemResponse = await api.usersUserIdItemsItemIdGet(
      itemId: id,
    );
    if (!mounted) return;
    final itemModel = itemResponse.body;
    if (itemModel == null) return;
    final images = await api.itemsItemIdImagesGet(itemId: itemModel.id);
    if (!mounted) return;

    Map<String, dynamic>? decodedJson;
    try {
      final raw = jsonDecode(itemResponse.bodyString);
      if (raw is Map<String, dynamic>) {
        decodedJson = raw;
      }
    } catch (_) {
      decodedJson = null;
    }

    state = state.copyWith(
      item: () => itemModel,
      json: () => decodedJson != null ? Map<String, dynamic>.from(decodedJson) : null,
      editedJson: () => decodedJson != null ? Map<String, dynamic>.from(decodedJson) : null,
      primary: state.primary.copyWith(
        serverImages: images.body
            ?.where((element) => element.imageType == ImageType.primary)
            .map((e) => EditingImageModel.fromImage(e, itemModel.id, ref))
            .toList(),
      ),
      logo: state.logo.copyWith(
        serverImages: images.body
            ?.where((element) => element.imageType == ImageType.logo)
            .map((e) => EditingImageModel.fromImage(e, itemModel.id, ref))
            .toList(),
      ),
      backdrop: state.backdrop.copyWith(
        serverImages: images.body
            ?.where((element) => element.imageType == ImageType.backdrop)
            .map((e) => EditingImageModel.fromImage(e, itemModel.id, ref))
            .toList(),
      ),
    );
    final response = await api.itemsItemIdMetadataEditorGet(itemId: id);
    if (!mounted) return;
    if (response.isSuccessful && response.body != null) {
      state = state.copyWith(
        editorInfo: () => response.body,
      );
    }
  }

  Future<Response<dynamic>?> fetchRemoteImages({ImageType type = ImageType.primary}) async {
    final currentItem = state.item;
    if (currentItem == null) return null;
    final response = await api.itemsItemIdRemoteImagesGet(
      itemId: currentItem.id,
      type: type,
      includeAllLanguages: state.includeAllImages,
    );
    if (!mounted) return response;
    final newImages = (response.body?.images ?? []).map((e) => EditingImageModel.fromDto(e)).toList();
    switch (type) {
      case ImageType.backdrop:
        state = state.copyWith(backdrop: state.backdrop.copyWith(images: newImages));
      case ImageType.logo:
        state = state.copyWith(logo: state.logo.copyWith(images: newImages));
      case ImageType.primary:
      default:
        state = state.copyWith(primary: state.primary.copyWith(images: newImages));
    }
    return response;
  }

  Future<void> updateField(MapEntry<String, dynamic> field) async {
    final editedJson = state.editedJson;
    if (editedJson == null) return;
    final updatedJson = <String, dynamic>{
      ...editedJson,
      field.key: field.value,
    };

    state = state.copyWith(
      editedJson: () => updatedJson,
    );
  }

  Future<void> resetChanged() async {
    final original = state.json;
    state = state.copyWith(
      editedJson: () => original != null ? Map<String, dynamic>.from(original) : null,
    );
  }

  Future<ApiResult<ItemBaseModel>?> saveInformation(Set<MetaEditOptions> options) async {
    final currentItem = state.item;
    if (currentItem == null) return null;
    final jsonBody = state.editedJson;
    if (jsonBody == null) return null;
    state = state.copyWith(saving: true);

    try {
      ApiError? failure;
      var anySucceeded = false;

      if (options.contains(MetaEditOptions.general) || options.contains(MetaEditOptions.advanced)) {
        final response = await api
            .itemsItemIdPost(
              itemId: currentItem.id,
              body: BaseItemDto.fromJson(jsonBody),
            )
            .apiResult;
        if (!mounted) return null;
        if (response.isSuccess) {
          anySucceeded = true;
        } else {
          failure ??= response.error ?? ApiError(message: response.errorMessage.isNotEmpty ? response.errorMessage : "Unknown error");
        }
      }

      if (options.contains(MetaEditOptions.primary)) {
        final hadSelection = state.primary.hasSelection;
        final error = await state.primary.setImage(
          ImageType.primary,
          uploadData: uploadImage,
          uploadUrl: _setImage,
        );
        if (!mounted) return null;
        if (error != null) {
          failure ??= ApiError(message: error);
        } else if (hadSelection) {
          anySucceeded = true;
        }
      }

      if (options.contains(MetaEditOptions.logo)) {
        final hadSelection = state.logo.hasSelection;
        final error = await state.logo.setImage(
          ImageType.logo,
          uploadData: uploadImage,
          uploadUrl: _setImage,
        );
        if (!mounted) return null;
        if (error != null) {
          failure ??= ApiError(message: error);
        } else if (hadSelection) {
          anySucceeded = true;
        }
      }

      if (options.contains(MetaEditOptions.backdrops)) {
        final hadSelection = state.backdrop.hasSelection;
        final error = await state.backdrop.setImage(
          ImageType.backdrop,
          uploadData: uploadImage,
          uploadUrl: _setImage,
        );
        if (!mounted) return null;
        if (error != null) {
          failure ??= ApiError(message: error);
        } else if (hadSelection) {
          anySucceeded = true;
        }
      }

      if (failure != null) {
        return ApiResult.failure(failure);
      }

      final newItem = await api.usersUserIdItemsItemIdGet(itemId: currentItem.id);
      if (!mounted) {
        return ApiResult.success(newItem.body ?? currentItem);
      }
      if (anySucceeded || options.isNotEmpty) {
        return ApiResult.success(newItem.body ?? currentItem);
      }
      return ApiResult.failure(ApiError(message: "Nothing selected to save"));
    } catch (e) {
      return ApiResult.failure(ApiError(message: e.toString()));
    } finally {
      if (mounted) {
        state = state.copyWith(saving: false);
      }
    }
  }

  Future<Response<dynamic>?> uploadImage(EditingImageModel? imageModel) async {
    final currentItem = state.item;
    final imageData = imageModel?.imageData;
    if (currentItem == null || imageModel == null || imageData == null) return null;
    final response = await api.itemIdImagesImageTypePost(
      imageModel.type,
      currentItem.id,
      imageData,
    );
    return response;
  }

  Future<Response<dynamic>?> _setImage(EditingImageModel? imageModel) async {
    final currentItem = state.item;
    if (currentItem == null || imageModel == null) return null;
    return await api.itemsItemIdRemoteImagesDownloadPost(
      itemId: currentItem.id,
      type: imageModel.type,
      imageUrl: imageModel.url,
    );
  }

  void selectImage(ImageType type, EditingImageModel? image) {
    switch (type) {
      case ImageType.primary:
        state = state.copyWith(
            primary: state.primary.copyWith(selected: () => state.primary.selected == image ? null : image));
      case ImageType.logo:
        state = state.copyWith(logo: state.logo.copyWith(selected: () => state.logo.selected == image ? null : image));
      default:
        if (image == null) return;
        state = state.copyWith(
          backdrop: state.backdrop.copyWith(
            selection: state.backdrop.selection.contains(image)
                ? (List.of(state.backdrop.selection)..remove(image))
                : [...state.backdrop.selection, image],
          ),
        );
        return;
    }
  }

  void setIncludeImages(bool value) => state = state.copyWith(includeAllImages: value);

  void addCustomImages(ImageType type, Iterable<EditingImageModel> list) {
    switch (type) {
      case ImageType.primary:
        state = state.copyWith(
          primary: state.primary.copyWith(
            customImages: [...state.primary.customImages, ...list],
            selected: () => list.firstOrNull,
          ),
        );
        return;
      case ImageType.logo:
        state = state.copyWith(
          logo: state.logo.copyWith(
            customImages: [...state.logo.customImages, ...list],
            selected: () => list.firstOrNull,
          ),
        );
        return;
      case ImageType.backdrop:
        state = state.copyWith(
          backdrop: state.backdrop.copyWith(
              customImages: [...state.backdrop.customImages, ...list],
              selection: [...state.backdrop.selection, ...list]),
        );
      default:
        return;
    }
  }

  Future<Response<dynamic>?> deleteImage(ImageType type, EditingImageModel image) async {
    final currentItem = state.item;
    if (currentItem == null) return null;
    final response = await api.itemsItemIdImagesImageTypeDelete(
      itemId: currentItem.id,
      imageType: type,
      imageIndex: image.index,
    );
    if (!mounted || !response.isSuccessful) return response;
    switch (type) {
      case ImageType.primary:
        state = state.copyWith(
          primary: state.primary.copyWith(
            serverImages: state.primary.serverImages.where((element) => element != image).toList(),
          ),
        );
      case ImageType.logo:
        state = state.copyWith(
          logo: state.logo.copyWith(
            serverImages: state.logo.serverImages.where((element) => element != image).toList(),
          ),
        );
      case ImageType.backdrop:
        state = state.copyWith(
          backdrop: state.backdrop.copyWith(
            serverImages: state.backdrop.serverImages.where((element) => element != image).toList(),
          ),
        );
      default:
    }
    return response;
  }
}
