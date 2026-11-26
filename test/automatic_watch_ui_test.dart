import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelbox/data/models.dart';

import 'package:reelbox/ui/catalog.dart';
import 'package:reelbox/ui/library.dart';

import 'catalog_widget_test.dart' show CatalogApi, mountCatalog;

void main() {
  for (final locale in ['en', 'fa']) {
    final watched = locale == 'fa' ? 'تماشاشده' : 'Watched';
    testWidgets('completed movie detail displays watched in $locale', (
      tester,
    ) async {
      final api = CatalogApi();
      final state = await mountCatalog(
        tester,
        api,
        const TitlePage(title: TitleRecord(id: 7, title: 'Fixture')),
      );
      addTearDown(state.dispose);
      await state.updateSettings(state.prefs.copyWith(locale: locale));
      expect(find.text(watched), findsNothing);
      await state.recordWatch(
        await api.poster(7),
        positionSeconds: 600,
        durationSeconds: 600,
        completed: true,
      );
      await tester.pumpAndSettle();
      expect(find.text(watched), findsOneWidget);
    });

    testWidgets('library history displays confirmed watched in $locale', (
      tester,
    ) async {
      final state = await mountCatalog(
        tester,
        CatalogApi(),
        const LibraryPage(),
      );
      addTearDown(state.dispose);
      await state.updateSettings(state.prefs.copyWith(locale: locale));
      await state.recordWatch(
        const TitleRecord(id: 7, title: 'Completed film'),
        positionSeconds: 600,
        durationSeconds: 600,
        completed: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining(locale == 'fa' ? 'ادامه تماشا (' : 'Continue ('),
      );
      await tester.pumpAndSettle();
      expect(find.text(watched), findsOneWidget);
    });

    testWidgets('home history displays confirmed watched in $locale', (
      tester,
    ) async {
      final state = await mountCatalog(
        tester,
        CatalogApi(),
        const DiscoverPage(),
      );
      addTearDown(state.dispose);
      await state.updateSettings(state.prefs.copyWith(locale: locale));
      await state.recordWatch(
        const TitleRecord(id: 7, title: 'Completed film'),
        positionSeconds: 600,
        durationSeconds: 600,
        completed: true,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Completed film'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(watched), findsOneWidget);
    });
  }
}
