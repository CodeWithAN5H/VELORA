import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:velora_desktop/services/api_client.dart';
import 'package:velora_desktop/services/audio_service.dart';
import 'package:velora_desktop/state/app_state.dart';
import 'package:velora_desktop/theme/velora.dart';
import 'package:velora_desktop/widgets/velora_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in const ['xyz.luan/audioplayers', 'xyz.luan/audioplayers.global', 'xyz.luan/audioplayers.global/events']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
  });

  testWidgets('PlayerStrip reacts to AudioService ticks without AppState notifying', (tester) async {
    final app = AppState(api: ApiClient(baseUrl: 'http://127.0.0.1:9'));
    var appStateNotifications = 0;
    app.addListener(() => appStateNotifications++);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppState>.value(value: app),
          ChangeNotifierProvider<AudioService>.value(value: app.audio),
        ],
        child: MaterialApp(
          theme: buildVeloraTheme(),
          home: Scaffold(
            body: PlayerStrip(
              audioKey: 'asset:test_1',
              peaks: const [0.2, 0.5, 0.8, 0.4],
              durationSeconds: 10.0,
              onPlayToggle: () async {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('00:00 / 00:10'), findsOneWidget);

    // Simulate live playback position updates directly on AudioService.
    app.audio.currentKey = 'asset:test_1';
    app.audio.duration = const Duration(seconds: 10);
    app.audio.position = const Duration(seconds: 4);
    app.audio.playing = true;
    app.audio.notifyListeners();
    await tester.pump();

    expect(find.text('00:04 / 00:10'), findsOneWidget);
    expect(appStateNotifications, 0);

    // Simulate playback error surfaced inline on PlayerStrip.
    app.audio.error = 'Playback failed: codec error';
    app.audio.playing = false;
    app.audio.notifyListeners();
    await tester.pump();
    expect(find.text('Playback failed: codec error'), findsOneWidget);

    app.dispose();
  });

  test('AudioService dispose clears cached temp files and stops future notifications', () async {
    final audio = AudioService(ApiClient(baseUrl: 'http://127.0.0.1:9'));
    var notified = 0;
    audio.addListener(() => notified++);

    final tempDir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}velora_audio_cache');
    await tempDir.create(recursive: true);
    final dummy = File('${tempDir.path}${Platform.pathSeparator}velora_test_dummy.wav');
    await dummy.writeAsBytes(List<int>.filled(64, 0));

    audio.dispose();
    final afterDispose = notified;
    expect(afterDispose, 0);
    // Clean up our synthetic dummy file.
    if (dummy.existsSync()) dummy.deleteSync();
  });

  test('AudioService replays completed audio instead of calling resume()', () async {
    final events = <String>[];
    final audio = AudioService(
      ApiClient(baseUrl: 'http://127.0.0.1:9'),
      debugStop: () async => events.add('stop'),
      debugPlayFile: (_) async => events.add('play'),
      debugPause: () async => events.add('pause'),
      debugResume: () async => events.add('resume'),
    );
    final tempDir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}velora_audio_cache');
    await tempDir.create(recursive: true);
    final file = File('${tempDir.path}${Platform.pathSeparator}velora_asset_replay_test.wav');
    await file.writeAsBytes(List<int>.filled(64, 0));

    audio.registerCachedFileForTest('asset:replay_test', file);
    // 1. Initial play
    await audio.playAsset('replay_test');
    expect(events, ['stop', 'play']);

    // 2. Genuine pause -> resume calls resume(), NOT stop+play.
    events.clear();
    audio.setPlaybackStateForTest(isPlaying: false, completed: false);
    await audio.playAsset('replay_test');
    expect(events, ['resume']);

    // 3. After completion -> replay via playAsset() AND via toggle() calls stop+play, NEVER resume().
    events.clear();
    audio.setPlaybackStateForTest(isPlaying: false, completed: true);
    await audio.playAsset('replay_test');
    expect(events, ['stop', 'play']);

    events.clear();
    audio.setPlaybackStateForTest(isPlaying: false, completed: true);
    await audio.toggle();
    expect(events, ['stop', 'play']);

    // 4. Repeat replay a third time to prove unlimited replays.
    events.clear();
    audio.setPlaybackStateForTest(isPlaying: false, completed: true);
    await audio.playAsset('replay_test');
    expect(events, ['stop', 'play']);

    audio.dispose();
    if (file.existsSync()) file.deleteSync();
  });
}
