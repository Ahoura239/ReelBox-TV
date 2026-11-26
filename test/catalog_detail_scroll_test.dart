import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelbox/data/models.dart';
import 'package:reelbox/ui/catalog.dart';

import 'catalog_widget_test.dart' show CatalogApi, mountCatalog;

class LongInformationApi extends CatalogApi {
  LongInformationApi({required this.kind, required this.persian});

  final String kind;
  final bool persian;
  late final description = List.generate(
    40,
    (index) => persian
        ? 'خط داستان $index: سفری طولانی به دور از شهر و خانه.'
        : 'Story line $index: a long journey beyond the city.',
  ).join('\n');

  @override
  Future<TitleRecord> poster(int id) async => TitleRecord(
    id: id,
    title: 'Long information fixture',
    type: kind,
    description: description,
    sources: kind == 'movie'
        ? const [
            MediaSource(
              id: 1,
              quality: '1080p',
              url: 'https://media.example/movie.mp4',
            ),
          ]
        : const [],
  );
}

Future<void> swipePastInformation(WidgetTester tester, Offset start) async {
  final outer = tester.state<ScrollableState>(find.byType(Scrollable).first);
  final before = outer.position.pixels;
  // Guard against a false RED caused by setting up at the page's own end.
  expect(outer.position.maxScrollExtent - before, greaterThan(40));
  final gesture = await tester.startGesture(start);
  await gesture.moveBy(const Offset(0, -70));
  await tester.pump();
  await gesture.moveBy(const Offset(0, -220));
  await tester.pump();
  expect(
    outer.position.pixels,
    greaterThan(before + 40),
    reason: 'The same ongoing drag on the info must scroll the detail page.',
  );
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  for (final kind in ['serie', 'movie']) {
    for (final persian in [false, true]) {
      for (final expanded in [false, true]) {
        testWidgets(
          '$kind ${persian ? 'Persian RTL' : 'English'} scrolls past '
          '${expanded ? 'expanded long information' : 'the information preview bottom'}',
          (tester) async {
            tester.view.physicalSize = const Size(390, 700);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final api = LongInformationApi(kind: kind, persian: persian);
            final state = await mountCatalog(
              tester,
              api,
              Directionality(
                textDirection: persian ? TextDirection.rtl : TextDirection.ltr,
                child: TitlePage(
                  title: TitleRecord(id: 7, title: 'Fixture', type: kind),
                ),
              ),
            );
            if (persian) {
              await state.updateSettings(state.prefs.copyWith(locale: 'fa'));
              await tester.pumpAndSettle();
            }
            final synopsis = find.byType(SelectableText);
            final readMore = persian ? 'بیشتر بخوانید' : 'Read more';
            final showLess = persian ? 'نمایش کمتر' : 'Show less';
            expect(
              Directionality.of(tester.element(synopsis)),
              persian ? TextDirection.rtl : TextDirection.ltr,
            );
            expect(
              tester.widget<SelectableText>(synopsis).data,
              api.description,
            );
            expect(tester.widget<SelectableText>(synopsis).maxLines, 6);
            expect(
              tester
                  .widget<SelectableText>(synopsis)
                  .enableInteractiveSelection,
              isTrue,
            );
            final previewHeight = tester.getSize(synopsis).height;
            if (expanded) {
              await tester.ensureVisible(find.text(readMore));
              await tester.tap(find.text(readMore));
              await tester.pumpAndSettle();
              expect(tester.widget<SelectableText>(synopsis).maxLines, isNull);
              expect(
                tester.getSize(synopsis).height,
                greaterThan(previewHeight),
              );
              // Set up near the end of the full story. The tested interaction
              // itself must reach the controls below; never ensureVisible them.
              final outer = tester.state<ScrollableState>(
                find.byType(Scrollable).first,
              );
              outer.position.jumpTo(
                outer.position.pixels + tester.getBottomLeft(synopsis).dy - 640,
              );
              await tester.pump();
              await swipePastInformation(
                tester,
                Offset(tester.getCenter(synopsis).dx, 590),
              );
              expect(find.text(showLess), findsOneWidget);
            } else {
              await Scrollable.ensureVisible(
                tester.element(synopsis),
                alignment: 1,
              );
              await tester.pumpAndSettle();
              final inner = tester.state<ScrollableState>(
                find.descendant(
                  of: synopsis,
                  matching: find.byType(Scrollable),
                ),
              );
              // Reproduce having read to the end of the formerly independent
              // scrolling box, without relying on a particular text length.
              expect(inner.position.maxScrollExtent, greaterThan(0));
              inner.position.jumpTo(inner.position.maxScrollExtent);
              await tester.pump();
              await swipePastInformation(tester, tester.getCenter(synopsis));
              expect(find.text(readMore), findsOneWidget);
              expect(tester.getSize(synopsis).height, previewHeight);
            }
            if (kind == 'serie') {
              expect(find.text('Season 1').hitTestable(), findsOneWidget);
              await tester.tap(find.text('Season 1'));
              await tester.pumpAndSettle();
              expect(find.text('Episode 1').hitTestable(), findsOneWidget);
            } else {
              expect(find.text('1080p').hitTestable(), findsOneWidget);
            }
            expect(
              tester.widget<SelectableText>(synopsis).data,
              api.description,
            );
            expect(tester.takeException(), isNull);
          },
          variant: TargetPlatformVariant.only(TargetPlatform.android),
        );
      }
    }
  }
}
