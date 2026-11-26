import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/api_service.dart';
import 'state/app_state.dart';
import 'ui/catalog.dart';
import 'ui/app_update.dart';
import 'ui/library.dart';
import 'ui/tv_controls.dart';

class MyApp extends StatefulWidget {
  const MyApp({super.key, this.state, this.tv = reelboxTv});
  final AppState? state;
  final bool tv;
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AppState state = widget.state ?? AppState(api: ApiService());
  // Fixed palettes are independent of library mutations and preferences.
  late final ThemeData _lightTheme = theme(Brightness.light);
  late final ThemeData _darkTheme = theme(Brightness.dark);
  @override
  void dispose() {
    if (widget.state == null) state.dispose();
    super.dispose();
  }

  ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors = ColorScheme.fromSeed(
      seedColor: const Color(0xFFFF675C),
      brightness: brightness,
      primary: dark ? const Color(0xFFFF8276) : const Color(0xFFBC3D34),
      surface: dark ? const Color(0xFF0B0D12) : const Color(0xFFFAF8F5),
    );
    final remoteButtonStyle = ButtonStyle(
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(color: colors.onSurface, width: 2)
            : null,
      ),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: colors.surface,
      focusColor: widget.tv ? colors.primary.withValues(alpha: .28) : null,

      listTileTheme: widget.tv
          ? const ListTileThemeData(minTileHeight: 56)
          : null,
      filledButtonTheme: widget.tv
          ? FilledButtonThemeData(style: remoteButtonStyle)
          : null,
      outlinedButtonTheme: widget.tv
          ? OutlinedButtonThemeData(style: remoteButtonStyle)
          : null,
      textButtonTheme: widget.tv
          ? TextButtonThemeData(style: remoteButtonStyle)
          : null,
      iconButtonTheme: widget.tv
          ? IconButtonThemeData(style: remoteButtonStyle)
          : null,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colors.surface,
        titleTextStyle: TextStyle(
          fontFamily: 'Roboto',
          color: colors.onSurface,
          fontSize: 23,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceContainer,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant.withValues(alpha: .45),
        space: 1,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 74,
        backgroundColor: colors.surfaceContainerLow,
        indicatorColor: colors.primary.withValues(alpha: .17),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AppScope(
    notifier: state,
    child: AnimatedBuilder(
      animation: state,
      builder: (_, _) => MaterialApp(
        title: widget.tv ? 'Reelbox TV' : 'Reelbox',
        debugShowCheckedModeBanner: false,
        theme: _lightTheme,
        darkTheme: _darkTheme,
        themeMode: switch (state.prefs.theme) {
          'light' => ThemeMode.light,
          'system' => ThemeMode.system,
          _ => ThemeMode.dark,
        },
        locale: Locale(state.locale),
        supportedLocales: const [Locale('en'), Locale('fa')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: widget.tv
            ? (context, child) => TvMode(
                child: ColoredBox(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    child: MediaQuery.withClampedTextScaling(
                      minScaleFactor: 1.12,
                      child: child!,
                    ),
                  ),
                ),
              )
            : null,
        home: widget.tv
            // The phone's update feed must never be offered to the TV package.
            ? (state.prefs.introCompleted
                  ? const _AppShell()
                  : const FirstRunIntroPage())
            : LaunchUpdatePrompt(
                child: state.prefs.introCompleted
                    ? const _AppShell()
                    : const FirstRunIntroPage(),
              ),
      ),
    ),
  );
}

class _AppShell extends StatefulWidget {
  const _AppShell();
  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  int selected = 0;
  final List<Widget?> pages = [const DiscoverPage(), null, null, null, null];
  Widget page(int index) => switch (index) {
    0 => const DiscoverPage(),
    1 => const BrowsePage(),
    2 => const SearchPage(),
    3 => const LibraryPage(),
    _ => const MorePage(),
  };
  @override
  Widget build(BuildContext context) {
    final revision = AppScope.of(context).apiRevision;
    final tv = TvMode.of(context);
    void select(int index) => setState(() {
      selected = index;
      pages[index] ??= page(index);
    });
    final body = IndexedStack(
      index: selected,
      children: [
        for (var i = 0; i < pages.length; i++)
          KeyedSubtree(
            key: ValueKey(i < 3 ? 'catalog-$i-$revision' : 'local-$i'),
            child: tv
                ? ExcludeFocus(
                    excluding: i != selected,
                    child: pages[i] ?? const SizedBox.shrink(),
                  )
                : pages[i] ?? const SizedBox.shrink(),
          ),
      ],
    );
    if (tv) {
      final colors = Theme.of(context).colorScheme;
      final labels = [
        tr(context, 'Discover', 'کشف'),
        tr(context, 'Browse', 'مرور'),
        tr(context, 'Search', 'جستجو'),
        tr(context, 'Library', 'کتابخانه'),
        tr(context, 'More', 'بیشتر'),
      ];
      return Scaffold(
        body: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    for (var i = 0; i < labels.length; i++)
                      Expanded(
                        child: Semantics(
                          selected: selected == i,
                          button: true,
                          child: TvInkWell(
                            label:
                                'TV ${const ['Discover', 'Browse', 'Search', 'Library', 'More'][i]}',
                            autofocus: i == 0,
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => select(i),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 12,
                                horizontal: 4,
                              ),
                              child: Text(
                                labels[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      color: i == selected
                                          ? colors.primary
                                          : colors.onSurface,
                                    ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const Divider(),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: select,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.explore_outlined),
            selectedIcon: const Icon(Icons.explore),
            label: tr(context, 'Discover', 'کشف'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.grid_view_outlined),
            selectedIcon: const Icon(Icons.grid_view_rounded),
            label: tr(context, 'Browse', 'مرور'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.search_rounded),
            label: tr(context, 'Search', 'جستجو'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.video_library_outlined),
            selectedIcon: const Icon(Icons.video_library_rounded),
            label: tr(context, 'Library', 'کتابخانه'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.tune_rounded),
            label: tr(context, 'More', 'بیشتر'),
          ),
        ],
      ),
    );
  }
}
