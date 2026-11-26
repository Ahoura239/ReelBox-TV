import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:reelbox/data/api_service.dart';
import 'package:reelbox/data/models.dart';
import 'package:reelbox/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalApi extends ApiService {
  @override
  Future<void> initialize({bool discover = true}) async {}
}

const _film = TitleRecord(id: 71, title: 'Film');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'confirmed movie completion durably marks the null episode identity',
    () async {
      final state = AppState(api: _LocalApi());
      addTearDown(state.dispose);
      await state.recordWatch(
        _film,
        positionSeconds: 600,
        durationSeconds: 600,
        completed: true,
      );
      expect(state.watchedEpisodes, hasLength(1));
      expect(state.watchedEpisodes.single.episodeId, isNull);
      expect(state.history.single.positionSeconds, 600);
      final restored = AppState(api: _LocalApi());
      addTearDown(restored.dispose);
      await restored.initialize(discover: false);
      expect(restored.watchedEpisodes.single.episodeId, isNull);
      final imported = AppState(api: _LocalApi());
      addTearDown(imported.dispose);
      await imported.importLibrary(state.exportLibrary());
      expect(imported.watchedEpisodes.single.episodeId, isNull);
    },
  );

  for (final timing in [(30.0, 600.0), (600.0, 0.0), (601.0, 600.0)]) {
    test(
      'completion flag without valid raw end timing $timing is not watched',
      () async {
        final state = AppState(api: _LocalApi());
        addTearDown(state.dispose);
        await state.recordWatch(
          _film,
          episodeId: 1,
          positionSeconds: timing.$1,
          durationSeconds: timing.$2,
          completed: true,
        );
        expect(state.watchedEpisodes, isEmpty);
        expect(state.history.single.positionSeconds, timing.$1);
        expect(state.history.single.durationSeconds, timing.$2);
      },
    );
  }

  test('channel completion cannot mark a same-ID movie watched', () async {
    final state = AppState(api: _LocalApi());
    addTearDown(state.dispose);
    await state.recordWatch(
      const TitleRecord(id: 71, title: 'Channel', type: 'channel'),
      positionSeconds: 600,
      durationSeconds: 600,
      completed: true,
    );
    expect(state.isEpisodeWatched(71, null), isFalse);
  });

  test('100 percent checkpoint alone is not a completion event', () async {
    final state = AppState(api: _LocalApi());
    addTearDown(state.dispose);
    await state.recordWatch(
      _film,
      episodeId: 1,
      positionSeconds: 600,
      durationSeconds: 600,
    );
    expect(state.watchedEpisodes, isEmpty);
  });

  test(
    'confirmed episode completion and history publish in one durable update',
    () async {
      final state = AppState(api: _LocalApi());
      addTearDown(state.dispose);
      await state.updateSettings(AppSettings());
      final snapshots = <Map<String, dynamic>>[];
      state.addListener(
        () => snapshots.add(
          jsonDecode(state.exportLibrary()) as Map<String, dynamic>,
        ),
      );
      await state.recordWatch(
        _film,
        episodeId: 1,
        episodeTitle: 'First',
        positionSeconds: 599,
        durationSeconds: 600,
        completed: true,
      );
      expect(snapshots, hasLength(1));
      expect(snapshots.single['history'].single['positionSeconds'], 599);
      expect(snapshots.single['watchedEpisodes'].single['episodeId'], 1);
      // Later periodic saves, repeated EOF and other episodes cannot clear or
      // reattribute the marker. The measured checkpoint is never forged to 600.
      await state.recordWatch(
        _film,
        episodeId: 1,
        positionSeconds: 599,
        durationSeconds: 600,
        completed: true,
      );
      await state.recordWatch(
        _film,
        episodeId: 1,
        positionSeconds: 10,
        durationSeconds: 600,
      );
      await state.recordWatch(
        _film,
        episodeId: 2,
        positionSeconds: 20,
        durationSeconds: 600,
      );
      expect(state.watchedEpisodes, hasLength(1));
      expect(state.isEpisodeWatched(_film.id, 1), isTrue);
      expect(state.isEpisodeWatched(_film.id, 2), isFalse);
    },
  );
}
