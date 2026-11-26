import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelbox/app.dart';
import 'package:reelbox/data/models.dart';
import 'package:reelbox/media/native_player.dart';
import 'package:reelbox/state/app_state.dart';
import 'package:reelbox/ui/catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog_widget_test.dart' show CatalogApi;

class TvCatalogApi extends CatalogApi {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => [];

  @override
  Future<List<TitleRecord>> bestRandom({
    bool byYear = false,
    int page = 1,
  }) async => [];
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<AppState> start(
  WidgetTester tester,
  CatalogApi api, {
  bool tv = true,
}) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final state = AppState(
    api: api,
    storage: await SharedPreferences.getInstance(),
  );
  await state.initialize(discover: false);
  await state.updateSettings(
    state.prefs.copyWith(introCompleted: true, locale: 'en'),
  );
  await tester.pumpWidget(MyApp(state: state, tv: tv));
  await tester.pumpAndSettle();
  return state;
}

String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  testWidgets(
    'TV remote switches sections and opens search without activating the IME on focus',
    (tester) async {
      final api = TvCatalogApi();
      await start(tester, api);
      expect(focused(), 'TV Discover');
      expect(find.byType(NavigationBar), findsNothing);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), 'TV Browse');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), 'TV Search');
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(SearchPage), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(), 'TV text entry');
      expect(tester.testTextInput.isVisible, isFalse);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('Test movie');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(api.searchCalls.single['q'], 'Test movie');
      expect(find.text('Result Test movie'), findsOneWidget);
      expect(focused(), 'TV text entry');
    },
  );

  testWidgets('phone retains its navigation bar and inline search', (
    tester,
  ) async {
    await start(tester, TvCatalogApi(), tv: false);
    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets(
    'remote reaches a scrolled poster, source picker and native dispatch',
    (tester) async {
      final api = TvCatalogApi();
      final calls = <MethodCall>[];
      const channel = MethodChannel('org.reelbox/media');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        return {
          'positionMs': 0,
          'durationMs': 0,
          'opened': false,
          'completed': false,
        };
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      expect(NativePlayerBridge.supported, isTrue);
      await start(tester, api);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      for (
        var i = 0;
        i < 12 && focused()?.startsWith('TV title: Page') != true;
        i++
      ) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      final poster = focused();
      expect(poster, startsWith('TV title: Page'));
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(TitlePage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(focused(), poster);
      await press(tester, LogicalKeyboardKey.select);
      final preferred = find.byKey(const ValueKey('play-preferred'));
      bool hasFocus(Finder finder) {
        final primary = FocusManager.instance.primaryFocus?.context;
        if (primary == null || finder.evaluate().isEmpty) return false;
        final control = tester.element(finder);
        var found = primary == control;
        primary.visitAncestorElements((element) {
          if (element != control) return true;
          found = true;
          return false;
        });
        return found;
      }

      final visited = <String?>[focused()];
      for (var i = 0; i < 10 && !hasFocus(preferred); i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
        visited.add(focused());
      }
      expect(hasFocus(preferred), isTrue, reason: 'Focus path: $visited');
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text('Choose a source'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.select);
      final open = calls.singleWhere(
        (call) => call.method == 'openNativePlayer',
      );
      expect(open.arguments['url'], 'https://media.example/movie.mp4');
    },
  );
}
