import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:reelbox/data/models.dart';
import 'package:reelbox/media/player_page.dart';
import 'package:reelbox/media/media_platform.dart';
import 'package:reelbox/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Streams implements PlayerStream {
  final positions = StreamController<Duration>.broadcast();
  final durations = StreamController<Duration>.broadcast();
  final playingEvents = StreamController<bool>.broadcast();
  final completedEvents = StreamController<bool>.broadcast();
  @override
  Stream<Duration> get position => positions.stream;
  @override
  Stream<Duration> get duration => durations.stream;
  @override
  Stream<bool> get playing => playingEvents.stream;
  @override
  Stream<bool> get completed => completedEvents.stream;
  @override
  Stream<bool> get buffering => const Stream.empty();
  @override
  Stream<Tracks> get tracks => const Stream.empty();
  @override
  Stream<String> get error => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  Future<void> close() async {
    await positions.close();
    await durations.close();
    await playingEvents.close();
    await completedEvents.close();
  }
}

class _HeldCompletionState extends AppState {
  final completedSave = Completer<void>();
  @override
  Future<void> recordWatch(
    TitleRecord title, {
    int? episodeId,
    String episodeTitle = '',
    String sourceUrl = '',
    double positionSeconds = 0,
    double durationSeconds = 0,
    bool completed = false,
  }) async {
    if (completed) await completedSave.future;
    await super.recordWatch(
      title,
      episodeId: episodeId,
      episodeTitle: episodeTitle,
      sourceUrl: sourceUrl,
      positionSeconds: positionSeconds,
      durationSeconds: durationSeconds,
      completed: completed,
    );
  }
}

class _Engine implements Player {
  @override
  final _Streams stream = _Streams();
  @override
  PlayerState get state =>
      PlayerState(tracks: Tracks(subtitle: subtitleTracks));
  List<SubtitleTrack> subtitleTracks = const [
    SubtitleTrack('auto', null, null),
    SubtitleTrack('no', null, null),
  ];
  final calls = <String>[];
  final opens = <Media>[];
  @override
  PlatformPlayer? platform;
  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final m = playable as Media;
    opens.add(m);
    calls.add('open:$play');
  }

  @override
  Future<void> play() async {
    calls.add('play');
    stream.playingEvents.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    stream.playingEvents.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inSeconds}');
    stream.positions.add(position);
  }

  @override
  Future<void> setRate(double value) async {
    calls.add('rate:$value');
  }

  @override
  Future<void> setVolume(double value) async {
    calls.add('volume:$value');
  }

  @override
  Future<void> setVideoTrack(VideoTrack value) async {
    calls.add('video:${value.id}');
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack value) async {
    calls.add('subtitle:${value.id}');
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final platform in [TargetPlatform.linux, TargetPlatform.windows]) {
    testWidgets('$platform keyboard fullscreen restores the window on exit', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      const channel = MethodChannel('com.alexmercerind/media_kit_video');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      final app = AppState();
      final engine = _Engine();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        messenger.setMockMethodCallHandler(channel, null);
        await engine.stream.close();
        app.dispose();
      });
      try {
        await tester.pumpWidget(
          AppScope(
            state: app,
            child: MaterialApp(
              home: PlayerPage(
                title: const TitleRecord(id: 90, title: 'Film'),
                source: const MediaSource(url: 'https://media.test/film.mp4'),
                playerFactory: () => engine,
                videoControllerFactory: (_) => null,
                videoSurfaceBuilder: (_) => const SizedBox.expand(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.pumpAndSettle();
        expect(calls, ['Utils.EnterNativeFullscreen']);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(calls.last, 'Utils.ExitNativeFullscreen');
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(calls, [
          'Utils.EnterNativeFullscreen',
          'Utils.ExitNativeFullscreen',
          'Utils.EnterNativeFullscreen',
          'Utils.ExitNativeFullscreen',
        ]);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets(
    'fallback movie requires EOF and preserves measured near-end checkpoint',
    (tester) async {
      final app = AppState();
      final engine = _Engine();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await engine.stream.close();
        app.dispose();
      });
      await app.updateSettings(AppSettings());
      await tester.pumpWidget(
        AppScope(
          state: app,
          child: MaterialApp(
            home: PlayerPage(
              title: const TitleRecord(id: 90, title: 'Film'),
              source: const MediaSource(url: 'https://media.test/film.mp4'),
              playerFactory: () => engine,
              videoControllerFactory: (_) => null,
              videoSurfaceBuilder: (_) => const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      engine.stream.durations.add(const Duration(seconds: 600));
      engine.stream.positions.add(const Duration(seconds: 600));
      engine.stream.playingEvents.add(true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      expect(app.history.single.progress, 1);
      expect(app.watchedEpisodes, isEmpty);
      // A later raw checkpoint stays raw even when decoder EOF is accepted.
      engine.stream.positions.add(const Duration(seconds: 599));
      await tester.pump();
      engine.stream.completedEvents.add(true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(app.isEpisodeWatched(90, null), isTrue);
      expect(app.watchedEpisodes, hasLength(1));
      expect(app.history.single.positionSeconds, 599);
      expect(app.history.single.durationSeconds, 600);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'pending completed save cannot advance a newly selected episode',
    (tester) async {
      final app = _HeldCompletionState();
      final engine = _Engine();
      const episodes = [
        EpisodeRecord(
          id: 1,
          title: 'First',
          sources: [MediaSource(url: 'https://media.test/1.mp4')],
        ),
        EpisodeRecord(
          id: 2,
          title: 'Second',
          sources: [MediaSource(url: 'https://media.test/2.mp4')],
        ),
        EpisodeRecord(
          id: 3,
          title: 'Third',
          sources: [MediaSource(url: 'https://media.test/3.mp4')],
        ),
      ];
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await engine.stream.close();
        app.dispose();
      });
      await app.updateSettings(AppSettings());
      await tester.pumpWidget(
        AppScope(
          state: app,
          child: MaterialApp(
            home: PlayerPage(
              title: const TitleRecord(id: 91, title: 'Series'),
              source: episodes.first.sources.single,
              episode: episodes.first,
              playlist: episodes,
              playerFactory: () => engine,
              videoControllerFactory: (_) => null,
              videoSurfaceBuilder: (_) => const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      engine.stream.durations.add(const Duration(seconds: 600));
      engine.stream.positions.add(const Duration(seconds: 600));
      await tester.pump();
      engine.stream.completedEvents.add(true);
      await tester.pump();
      await tester.tap(find.byTooltip('Next episode'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(engine.opens.last.uri, episodes[1].sources.single.url);
      app.completedSave.complete();
      await tester.pump(const Duration(milliseconds: 100));
      expect(engine.opens, hasLength(2));
      expect(find.text('Second'), findsOneWidget);
      expect(app.isEpisodeWatched(91, 1), isTrue);
      expect(app.isEpisodeWatched(91, 2), isFalse);
    },
  );
  for (final sample in [
    (name: 'early EOF', position: 30, durations: [600]),
    (name: 'unknown duration', position: 600, durations: [0]),
    (name: 'raw overrun', position: 601, durations: [600]),
    (name: 'transient shorter duration', position: 30, durations: [600, 30]),
    (
      name: 'zero duration after known length',
      position: 30,
      durations: [600, 0],
    ),
  ]) {
    testWidgets('fallback ${sample.name} cannot mark watched or auto-next', (
      tester,
    ) async {
      final app = AppState();
      final engine = _Engine();
      const one = EpisodeRecord(
        id: 1,
        title: 'First',
        sources: [MediaSource(url: 'https://media.test/1.mp4')],
      );
      const two = EpisodeRecord(
        id: 2,
        title: 'Second',
        sources: [MediaSource(url: 'https://media.test/2.mp4')],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await engine.stream.close();
        app.dispose();
      });
      await app.updateSettings(AppSettings());
      await tester.pumpWidget(
        AppScope(
          state: app,
          child: MaterialApp(
            home: PlayerPage(
              title: const TitleRecord(id: 91, title: 'Series'),
              source: one.sources.single,
              episode: one,
              playlist: const [one, two],
              playerFactory: () => engine,
              videoControllerFactory: (_) => null,
              videoSurfaceBuilder: (_) => const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      for (final length in sample.durations) {
        engine.stream.durations.add(Duration(seconds: length));
      }
      engine.stream.positions.add(Duration(seconds: sample.position));
      await tester.pump();
      engine.stream.completedEvents.add(true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(app.watchedEpisodes, isEmpty);
      expect(engine.opens, hasLength(1));
      expect(app.history.single.episodeId, one.id);
      expect(app.history.single.positionSeconds, sample.position);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'persisted Stretch dispatches actual fill geometry instead of contain',
    (tester) async {
      final app = AppState();
      final engine = _Engine();
      final fits = <BoxFit>[];
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await engine.stream.close();
        app.dispose();
      });
      await app.updateSettings(AppSettings(videoFit: 'fill'));
      await tester.pumpWidget(
        AppScope(
          state: app,
          child: MaterialApp(
            home: PlayerPage(
              title: const TitleRecord(id: 82, title: 'Film'),
              source: const MediaSource(url: 'https://media.test/film.mp4'),
              playerFactory: () => engine,
              videoControllerFactory: (_) => null,
              videoSurfaceBuilder: (fit) {
                fits.add(fit);
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(fits.last, BoxFit.fill);
      await tester.tap(find.byTooltip('Fit or fill'));
      await tester.pump();
      expect(fits.last, BoxFit.cover);
      await tester.tap(find.byTooltip('Fit or fill'));
      await tester.pump();
      expect(fits.last, BoxFit.contain);
    },
  );
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaPlatform.channel, (call) async {
          return switch (call.method) {
            'getBrightness' => -1.0,
            'getEffectiveBrightness' => 0.6,
            'getVolume' => 0.5,
            'castGetState' => <String, dynamic>{'connected': false},
            _ => null,
          };
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaPlatform.channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });
  testWidgets(
    'real player controls dispatch to engine and persist fit/subtitle options',
    (tester) async {
      final app = AppState();
      final engine = _Engine();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await engine.stream.close();
        app.dispose();
      });
      await app.updateSettings(AppSettings(playbackSpeed: 1.75));
      await tester.pumpWidget(
        AppScope(
          state: app,
          child: MaterialApp(
            home: PlayerPage(
              title: const TitleRecord(id: 1, title: 'Film'),
              source: const MediaSource(url: 'https://media.test/film.mp4'),
              playerFactory: () => engine,
              videoControllerFactory: (_) => null,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      // The native decoder is replaced, not the actual player control dispatch.
      expect(
        find.byType(CircularProgressIndicator),
        findsNothing,
        reason:
            'engine calls: ${engine.calls}; text: ${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
      );
      expect(engine.calls, containsAllInOrder(['open:false', 'rate:1.75']));
      engine.stream.positions.add(const Duration(seconds: 30));
      engine.stream.durations.add(const Duration(seconds: 600));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(engine.calls, contains('seek:40'));
      expect(engine.calls, contains('volume:0.0'));
      await tester.tap(find.byTooltip('Fit or fill'));
      await tester.pump(const Duration(milliseconds: 100));
      // The native decoder is replaced, not the actual player control dispatch.
      expect(
        find.byType(CircularProgressIndicator),
        findsNothing,
        reason:
            'engine calls: ${engine.calls}; text: ${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
      );
      expect(app.prefs.videoFit, 'cover');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pump(const Duration(milliseconds: 100));
      // The native decoder is replaced, not the actual player control dispatch.
      expect(
        find.byType(CircularProgressIndicator),
        findsNothing,
        reason:
            'engine calls: ${engine.calls}; text: ${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
      );
      expect(app.prefs.subtitleEnabled, false);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(find.byTooltip('Player settings'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(engine.calls, containsAllInOrder(['play', 'pause']));
      expect(find.byTooltip('Player settings'), findsOneWidget);
    },
  );
  testWidgets(
    'resume retains history, rewinds dispatch, and next updates episode context',
    (tester) async {
      final app = AppState();
      final engine = _Engine();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await engine.stream.close();
        app.dispose();
      });
      const title = TitleRecord(id: 2, title: 'Series');
      const one = EpisodeRecord(
        id: 11,
        title: 'Episode one',
        sources: [MediaSource(url: 'https://media.test/1.mp4')],
      );
      const two = EpisodeRecord(
        id: 12,
        title: 'Episode two',
        sources: [MediaSource(url: 'https://media.test/2.mp4')],
      );
      await app.updateSettings(AppSettings(resumeRewindSeconds: 5));
      await app.recordWatch(
        title,
        episodeId: 11,
        episodeTitle: one.title,
        positionSeconds: 60,
        durationSeconds: 600,
        sourceUrl: one.sources.single.url,
      );
      await tester.pumpWidget(
        AppScope(
          state: app,
          child: MaterialApp(
            home: PlayerPage(
              title: title,
              source: one.sources.single,
              episode: one,
              playlist: const [one, two],
              playerFactory: () => engine,
              videoControllerFactory: (_) => null,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      // The native decoder is replaced, not the actual player control dispatch.
      expect(
        find.byType(CircularProgressIndicator),
        findsNothing,
        reason:
            'engine calls: ${engine.calls}; text: ${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
      );
      expect(engine.opens.single.start, const Duration(seconds: 55));
      expect(app.history.single.positionSeconds, 60);
      engine.stream.durations.add(const Duration(seconds: 600));
      engine.stream.positions.add(const Duration(seconds: 600));
      await tester.pump();
      engine.stream.completedEvents.add(true);
      await tester.pump(const Duration(milliseconds: 100));
      // The native decoder is replaced, not the actual player control dispatch.
      expect(
        find.byType(CircularProgressIndicator),
        findsNothing,
        reason:
            'engine calls: ${engine.calls}; text: ${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
      );
      expect(engine.opens.last.uri, two.sources.single.url);
      expect(find.text('Episode two'), findsOneWidget);
      expect(app.history.single.positionSeconds, 600);
      expect(app.isEpisodeWatched(title.id, one.id), isTrue);
      expect(app.isEpisodeWatched(title.id, two.id), isFalse);
    },
  );
}
