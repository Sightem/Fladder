import 'dart:developer';

import 'package:async/async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

part 'control_active_tasks_provider.g.dart';

@riverpod
class ControlActiveTasks extends _$ControlActiveTasks {
  JellyService get api => ref.read(jellyApiProvider);

  RestartableTimer? _refreshTimer;

  @override
  List<TaskInfo> build() {
    ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
    _refreshTimer?.cancel();
    _refreshTimer = RestartableTimer(const Duration(seconds: 5), () async {
      try {
        await fetchActiveTasks();
      } catch (e, stackTrace) {
        log('Error polling active tasks', error: e, stackTrace: stackTrace);
      } finally {
        if (ref.mounted) {
          _refreshTimer?.reset();
        }
      }
    });
    fetchActiveTasks();

    ref.onDispose(() {
      _refreshTimer?.cancel();
      _refreshTimer = null;
    });
    return [];
  }

  Future<void> startTask({required String taskId}) async {
    await api.startTask(taskId);
    if (!ref.mounted) return;
    await fetchActiveTasks();
  }

  Future<void> stopTask({required String taskId}) async {
    await api.stopActiveTask(taskId);
    if (!ref.mounted) return;
    await fetchActiveTasks();
  }

  Future<void> fetchActiveTasks() async {
    try {
      final response = await api.getActiveTasks();
      if (!ref.mounted) return;
      if (response.isSuccessful && response.body != null) {
        state = response.body!;
      }
    } catch (e, stackTrace) {
      log('Failed to fetch active tasks', error: e, stackTrace: stackTrace);
    }
  }

  Future<bool> updateTaskTriggers({required String taskId, required List<TaskTriggerInfo> triggers}) async {
    var response = (await api.updateTaskTriggers(taskId, triggers: triggers));
    if (response.isSuccessful && ref.mounted) {
      await fetchActiveTasks();
    }
    return response.isSuccessful;
  }
}
