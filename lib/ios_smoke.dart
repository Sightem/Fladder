import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/models/settings/video_player_settings.dart';
import 'package:fladder/providers/pip_provider.dart';
import 'package:fladder/wrappers/players/lib_mpv.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = Directory.systemTemp.path;
  try {
    final player = LibMPV();
    await player.init(VideoPlayerSettingsModel());
    final scope = ProviderContainer();
    final pip = scope.read(pipManagerProvider);
    runApp(UncontrolledProviderScope(container: scope, child: Directionality(
      textDirection: TextDirection.ltr,
      child: player.videoWidget(const Key('sample'), BoxFit.contain)!,
    )));
    await WidgetsBinding.instance.endOfFrame;
    await player.setLoopFile(true);
    await player.loadVideo('$dir/clip.mp4', true);
    final supported = await pip.enable(aspectWidth: 16, aspectHeight: 9, autoEnter: true);
    await pip.updatePlaybackState(playing: true, position: Duration.zero, duration: const Duration(seconds: 4), rate: 1);
    pip.isInPip.listen((active) => File('$dir/events').writeAsStringSync('state $active\n', mode: FileMode.append));
    File('$dir/ready').writeAsStringSync('pid=$pid supported=$supported');
    while (true) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final command = File('$dir/command');
      if (!command.existsSync()) continue;
      final op = command.readAsStringSync().trim();
      command.deleteSync();
      if (op == 'start') {
        final ok = await pip.enter();
        File('$dir/manual').writeAsStringSync('$ok');
      } else if (op == 'arm') {
        final armed = await pip.enable(aspectWidth: 16, aspectHeight: 9, autoEnter: true);
        File('$dir/armed').writeAsStringSync('$armed');
      } else if (op == 'stop') {
        await pip.disable();
      }
    }
  } catch (error, trace) {
    File('$dir/failure').writeAsStringSync('$error\n$trace');
    rethrow;
  }
}
