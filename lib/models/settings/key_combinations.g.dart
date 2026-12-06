// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'key_combinations.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_KeyCombination _$KeyCombinationFromJson(Map<String, dynamic> json) =>
    _KeyCombination(
      key: const LogicalKeyboardSerializer().fromJson(json['key']),
      modifier: const LogicalKeyboardSerializer().fromJson(json['modifier']),
      altKey: const LogicalKeyboardSerializer().fromJson(json['altKey']),
      altModifier: const LogicalKeyboardSerializer().fromJson(
        json['altModifier'],
      ),
    );

Map<String, dynamic> _$KeyCombinationToJson(_KeyCombination instance) =>
    <String, dynamic>{
      'key': const LogicalKeyboardSerializer().toJson(instance.key),
      'modifier': const LogicalKeyboardSerializer().toJson(instance.modifier),
      'altKey': const LogicalKeyboardSerializer().toJson(instance.altKey),
      'altModifier': const LogicalKeyboardSerializer().toJson(
        instance.altModifier,
      ),
    };
