import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:paperplay/ui/queue_page.dart';
import 'package:paperplay/services/steam_scanner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:paperplay/app_state.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/models/icon_palette.dart';
import 'package:paperplay/models/queue_order.dart';
import 'package:paperplay/models/video_loading.dart';
import 'package:paperplay/services/library_store.dart';
import 'package:paperplay/services/playback_controller.dart';
import 'package:paperplay/services/playback_progress.dart';
import 'package:paperplay/ui/library_page.dart';
import 'package:paperplay/ui/widgets.dart';
import 'package:paperplay/ui/static_preview.dart';
import 'package:paperplay/ui/theme.dart';
import 'package:paperplay/ui/settings_page.dart';
import 'package:paperplay/services/update_service.dart';

class _Player implements Player {
  @override
  PlayerState get state => PlayerState();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Playback extends ChangeNotifier implements PlaybackController {
  @override
  bool audioIdleOptimization = true;
  @override
  Future<void> setAudioIdleOptimization(bool value) async {
    audioIdleOptimization = value;
    notifyListeners();
  }

  @override
  bool fastAudioSwitch = true;
  List<MediaEntry>? played;
  @override
  Future<void> play(
    List<MediaEntry> items, {
    int start = 0,
    bool? asAudio,
  }) async {
    played = items;
    if (asAudio != null) audioOnly = asAudio;
  }

  @override
  final PlaybackProgress progress = PlaybackProgress();
  @override
  void setRememberProgress(bool value) {
    progress.setEnabled(value);
    notifyListeners();
    onPersist?.call();
  }

  @override
  VideoLoading loadingMode = VideoLoading.memory;
  @override
  int videoCacheMiB = 256;
  @override
  final Player player = _Player();
  @override
  VoidCallback? onPersist;
  @override
  final List<MediaEntry> queue = [];
  @override
  int index = 0;
  @override
  PlayMode mode = PlayMode.repeatAll;
  @override
  bool audioOnly = false;
  @override
  Future<void> setAudioOnly(bool value) async {
    audioOnly = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Store extends LibraryStore {
  _Store(this.data) : super(File('unused.json'));
  Map<String, dynamic> data;
  @override
  Future<Map<String, dynamic>> load() async => data;
  @override
  Future<void> save(Map<String, dynamic> value) async {
    data = value;
  }
}

class _IsolatedScanner extends SteamScanner {
  _IsolatedScanner(this.root);
  final String root;
  @override
  Future<List<String>> discoverRoots(List<String> manual) async => [root];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'rescanning removes an unsubscribed missing file without scanning host Steam',
    () async {
      final dir = await Directory.systemTemp.createTemp('paperplay-scan-');
      final itemDir = Directory('${dir.path}/123');
      await itemDir.create();
      final file = File('${itemDir.path}/sample.mp4');
      await file.writeAsBytes([0]);
      await File('${itemDir.path}/project.json').writeAsString(
        '{"type":"video","file":"sample.mp4","title":"Synthetic"}',
      );
      final playback = _Playback();
      final app = AppState(
        _Store({'performanceEnabled': false}),
        playback,
        scanner: _IsolatedScanner(dir.path),
      );
      await app.initialize();
      await app.scan();
      expect(app.subscriptions, hasLength(1));
      await file.delete();
      await app.scan();
      expect(app.subscriptions, isEmpty);
      app.dispose();
      await dir.delete(recursive: true);
    },
  );
  testWidgets(
    'library sort, import menu, global audio, cover blur and scroll gutter',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1040, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final playback = _Playback()..audioOnly = true;
      final store = _Store({'performanceEnabled': false});
      final app = AppState(store, playback);
      await app.initialize();
      playback.audioOnly = true;
      app.local = List.generate(
        40,
        (i) => MediaEntry(
          path: 'file$i.m4a',
          title: '音频 ${i.toString().padLeft(2, '0')}',
          source: MediaSource.local,
          preview: File('assets/logo.png').absolute.path,
          modified: i,
          bytes: i == 18 ? 1024 : i,
        ),
      );
      app.subscriptions = app.local;
      var source = MediaSource.wallpaper;
      Future<void> mount() => tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: app,
              builder: (context, _) => PreviewPrivacy(
                enabled: app.blurPreviews,
                blurTitles: app.blurTitles,
                child: Column(
                  children: [
                    Expanded(
                      child: LibraryPage(
                        key: ValueKey(source),
                        app: app,
                        source: source,
                        openPlayer: () {},
                      ),
                    ),
                    const SizedBox(key: ValueKey('bottom-bar'), height: 90),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await mount();
      await tester.pumpAndSettle();
      final sortButton = find.byKey(const ValueKey('subscription-sort'));
      expect(sortButton, findsOneWidget);
      expect(find.byType(ToggleButtons), findsNothing);
      final toolbar = tester.getRect(find.byType(TextField));
      expect(toolbar.height, 40);
      for (final control in [
        sortButton,
        find.byTooltip('扫描订阅'),
        find.byTooltip('我的收藏'),
        find.byTooltip('全选'),
        find.byTooltip('保存为列表'),
        for (final label in ['播放全部', '加入队列'])
          find
              .ancestor(
                of: find.text(label),
                matching: find.bySubtype<ButtonStyleButton>(),
              )
              .first,
      ]) {
        final rect = tester.getRect(control);
        expect(rect.height, toolbar.height, reason: '$control');
        expect(rect.center.dy, toolbar.center.dy, reason: '$control');
      }
      final favorites = tester.getRect(find.byTooltip('我的收藏'));
      final selectAll = tester.getRect(find.byTooltip('全选'));
      final sortRect = tester.getRect(sortButton);
      expect(sortRect.size, favorites.size);
      expect(sortRect.size, selectAll.size);
      expect(sortRect.left - favorites.right, selectAll.left - sortRect.right);
      for (final (mode, icon, first) in [
        ('recent', Icons.schedule_rounded, 39),
        ('title', Icons.sort_by_alpha_rounded, 0),
        ('size', Icons.insert_drive_file_outlined, 18),
      ]) {
        expect(app.subscriptionSort, mode);
        expect(tester.getRect(sortButton), sortRect);
        expect(
          find.descendant(of: sortButton, matching: find.byIcon(icon)),
          findsOneWidget,
        );
        expect(
          tester
              .widgetList<MediaArt>(find.byType(MediaArt))
              .first
              .entry!
              .modified,
          first,
        );
        await tester.tap(sortButton);
        await tester.pumpAndSettle();
        expect(store.data['subscriptionSort'], app.subscriptionSort);
      }
      expect(app.subscriptionSort, 'recent');
      app.blurTitles = true;
      app.changed();
      await tester.pumpAndSettle();
      expect(find.text('音频 39'), findsOneWidget);
      app.blurPreviews = true;
      app.changed();
      await tester.pumpAndSettle();
      expect(find.text('音频 39'), findsNothing);
      expect(find.bySemanticsLabel('媒体标题已隐藏'), findsWidgets);
      app.blurTitles = false;
      app.changed();
      await tester.pumpAndSettle();
      expect(find.text('音频 39'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '音频 38');
      await tester.pumpAndSettle();
      expect(find.byType(MediaArt), findsOneWidget);
      await tester.tap(find.byTooltip('全选'));
      await tester.pumpAndSettle();
      expect(find.text('播放所选'), findsOneWidget);
      await tester.tap(find.byTooltip('全选'));
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      app.blurPreviews = false;
      app.changed();
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<MediaArt>(find.byType(MediaArt))
            .first
            .entry!
            .modified,
        39,
      );
      app.subscriptionSort = 'title';
      app.changed();
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<MediaArt>(find.byType(MediaArt))
            .first
            .entry!
            .modified,
        0,
      );
      expect(store.data['subscriptionSort'], 'title');
      source = MediaSource.local;
      await mount();
      await tester.pumpAndSettle();
      expect(sortButton, findsNothing);
      expect(find.byType(ToggleButtons), findsNothing);
      final localSort = find.byKey(const ValueKey('local-sort'));
      for (final control in [
        localSort,
        find.byTooltip('刷新本地媒体'),
        find.byTooltip('我的收藏'),
        find.byTooltip('全选'),
        find.byKey(const ValueKey('import-menu')),
      ]) {
        expect(tester.getRect(control).height, toolbar.height);
        expect(tester.getRect(control).center.dy, toolbar.center.dy);
      }
      for (final (mode, first) in [
        ('recent', 39),
        ('title', 0),
        ('size', 18),
      ]) {
        expect(app.localSort, mode);
        expect(
          tester
              .widgetList<MediaArt>(find.byType(MediaArt))
              .first
              .entry!
              .modified,
          first,
        );
        await tester.tap(localSort);
        await tester.pumpAndSettle();
        expect(store.data['localSort'], app.localSort);
        expect(app.subscriptionSort, 'title');
      }
      await tester.enterText(find.byType(TextField), '音频 38');
      await tester.pumpAndSettle();
      await tester.tap(find.text('播放全部'));
      await tester.pump();
      expect(playback.played!.single.modified, 38);
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      expect(find.text('只听声音'), findsNothing);
      expect(find.text('导入文件夹'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('import-menu')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, '导入文件'), findsOneWidget);
      expect(find.widgetWithText(MenuItemButton, '导入文件夹'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('import-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('播放全部'));
      await tester.pump();
      expect(playback.audioOnly, isTrue);
      expect(playback.played, hasLength(40));
      app.blurPreviews = true;
      app.changed();
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<ImageFiltered>(find.byType(ImageFiltered))
            .every(
              (filter) =>
                  filter.enabled ||
                  tester
                      .widgetList<Image>(
                        find.descendant(
                          of: find.byWidget(filter),
                          matching: find.byType(Image),
                        ),
                      )
                      .every((image) => image.image is StaticPreview),
            ),
        isTrue,
      );
      final grid = tester.widget<GridView>(find.byType(GridView));
      grid.controller!.jumpTo(grid.controller!.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final viewport = tester.getRect(
        find.byKey(const ValueKey('library-scroll-viewport')),
      );
      final bar = tester.getRect(find.byKey(const ValueKey('bottom-bar')));
      expect(viewport.bottom, lessThan(bar.top));
      final cards = find
          .byType(Card)
          .evaluate()
          .map((e) => tester.getRect(find.byWidget(e.widget)));
      expect(
        cards.map((r) => r.right).reduce((a, b) => a > b ? a : b),
        lessThanOrEqualTo(viewport.right - 20),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      app.dispose();
      playback.dispose();
    },
  );
  testWidgets(
    'queue scrollbar stays inside its rounded card and scrolling leaves audio toggle unchanged',
    (tester) async {
      final playback = _Playback();
      playback.queue.addAll([
        for (var i = 0; i < 40; i++)
          MediaEntry(
            path: 'sample$i.mp4',
            title: 'Video $i',
            source: MediaSource.local,
          ),
      ]);
      final app = AppState(_Store({}), playback);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(
            Brightness.dark,
            opacity: 0.7,
          ).copyWith(platform: TargetPlatform.windows),
          home: Scaffold(body: QueuePage(app: app)),
        ),
      );
      final list = find.byType(ReorderableListView);
      final card = find.ancestor(of: list, matching: find.byType(Card));
      final scrollbar = find.descendant(
        of: list,
        matching: find.byType(Scrollbar),
      );
      final frame = tester.getRect(card);
      final track = tester.getRect(scrollbar);
      expect(track.top, greaterThan(frame.top));
      expect(track.bottom, lessThan(frame.bottom));
      expect(track.right, lessThan(frame.right));
      expect(tester.widget<Card>(card).clipBehavior, Clip.antiAlias);
      final toggle = find.byKey(const ValueKey('queue-audio-toggle'));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final chip = tester.widget<FilterChip>(
        find.descendant(of: toggle, matching: find.byType(FilterChip)),
      );
      expect(chip.selected, isTrue);
      expect(chip.showCheckmark, isFalse);
      final boundary = tester.renderObject<RenderRepaintBoundary>(toggle);
      Future<List<int>?> capture() => tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes!.buffer.asUint8List();
      });
      final before = await capture();
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)),
      );
      for (final offset in [100.0, scroll.position.maxScrollExtent, 0.0]) {
        scroll.position.jumpTo(offset);
        await tester.pump(const Duration(milliseconds: 16));
        expect(await capture(), orderedEquals(before!));
      }
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(playback.audioOnly, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      app.dispose();
      playback.dispose();
    },
  );
  testWidgets(
    'settings controls save sort/bookmarks; sources and update action share compact cards',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1040, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = _Store({'performanceEnabled': false});
      final playback = _Playback();
      var remoteVersion = 'v1.0.0';
      final app = AppState(
        store,
        playback,
        updates: UpdateService(
          currentVersion: '1.0.0',
          fetch: () async => {'tag_name': remoteVersion},
        ),
      );
      await app.initialize();
      app.localRoots.add('C:/Music');
      app.detectedRoots.add('D:/Steam');
      app.lastScan = DateTime(2026, 12, 20, 20, 23, 52);
      app.windowEffect = 'transparent';
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: app,
              builder: (context, _) => SettingsPage(app: app),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ScrollEdgeFade), findsOneWidget);
      final appearance = find.byKey(const ValueKey('settings-appearance'));
      for (final label in ['窗口材质', '背景不透明度', '减少界面动效']) {
        expect(
          find.descendant(of: appearance, matching: find.text(label)),
          findsOneWidget,
        );
      }
      expect(find.text('窗口材质与动效'), findsNothing);
      expect(app.iconPalette, IconPalette.wave);
      final accent = app.accent;
      final palette = find.byKey(const ValueKey('icon-palette'));
      final choices = find.descendant(
        of: palette,
        matching: find.byType(ChoiceChip),
      );
      expect(choices, findsNWidgets(IconPalette.values.length));
      expect(
        find.descendant(of: palette, matching: find.byType(MenuAnchor)),
        findsNothing,
      );
      for (final color in IconPalette.values) {
        final chip = tester.widget<ChoiceChip>(find.byKey(ValueKey(color)));
        expect((chip.label as Text).data, color.label);
        expect(
          ((chip.avatar as Image).image as AssetImage).assetName,
          color.asset(),
        );
        expect(chip.selected, color == app.iconPalette);
      }
      await tester.tap(find.byKey(const ValueKey(IconPalette.mint)));
      await tester.pumpAndSettle();
      expect(app.iconPalette, IconPalette.mint);
      expect(app.accent, accent);
      expect(store.data['iconPalette'], 'mint');
      expect(
        tester
            .widgetList<ChoiceChip>(choices)
            .singleWhere((chip) => chip.selected)
            .key,
        const ValueKey(IconPalette.mint),
      );
      expect(
        find.descendant(of: palette, matching: find.text('青碧')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(SwitchListTile, '启动时自动扫描'),
          matching: find.text('最近扫描：2026-12-20 20:23:52'),
        ),
        findsOneWidget,
      );
      for (final tile in tester.widgetList<ExpansionTile>(
        find.byType(ExpansionTile),
      )) {
        expect(tile.shape, const Border());
        expect(tile.collapsedShape, const Border());
      }
      final subscriptions = find.text('订阅目录（1）');
      await tester.ensureVisible(subscriptions);
      await tester.pumpAndSettle();
      await tester.tap(subscriptions);
      await tester.pumpAndSettle();
      expect(find.text('D:/Steam'), findsOneWidget);
      expect(app.blurTitles, isFalse);
      final titles = find.byKey(const ValueKey('settings-blur-titles'));
      await tester.ensureVisible(titles);
      await tester.pumpAndSettle();
      await tester.tap(titles);
      await tester.pumpAndSettle();
      expect(store.data['blurTitles'], isTrue);
      expect(app.titlesHidden, isFalse);
      final memory = find.byKey(const ValueKey('remember-progress'));
      await tester.ensureVisible(memory);
      await tester.pumpAndSettle();
      await tester.tap(memory);
      await tester.pumpAndSettle();
      expect(store.data['rememberProgress'], isFalse);
      final sort = find.byKey(const ValueKey('subscription-default-sort'));
      await tester.ensureVisible(sort);
      await tester.pumpAndSettle();
      await tester.tap(sort);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, '文件大小'));
      await tester.pumpAndSettle();
      expect(store.data['subscriptionSort'], 'size');
      final roots = find.byKey(const ValueKey('local-source-folders'));
      await tester.ensureVisible(roots);
      await tester.pumpAndSettle();
      await tester.tap(roots);
      await tester.pumpAndSettle();
      expect(find.text('添加本地文件夹'), findsOneWidget);
      final remove = find.byTooltip('移除本地文件夹');
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '移除'));
      await tester.pumpAndSettle();
      expect(app.localRoots, isEmpty);
      final check = find.byKey(const ValueKey('settings-updates'));
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      final card = find.ancestor(of: check, matching: find.byType(SectionCard));
      expect(
        find.descendant(of: card, matching: find.text('关于 PaperPlay')),
        findsOneWidget,
      );
      expect(find.text('软件更新'), findsNothing);
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: check, matching: find.text('v1.0.0')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('update-status')), findsNothing);
      remoteVersion = 'v99.0.0';
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: check, matching: find.text('需要更新 · v99.0.0')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('update-status')), findsNothing);
      expect(find.text('查看并下载更新'), findsOneWidget);
      final restored = AppState(store, _Playback());
      await restored.initialize();
      expect(restored.subscriptionSort, 'size');
      expect(restored.iconPalette, IconPalette.mint);
      expect(restored.blurTitles, isTrue);
      expect(restored.playback.progress.enabled, isFalse);
      restored.playback.dispose();
      restored.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      app.dispose();
      playback.dispose();
    },
  );
  test(
    'folder provenance persists and removal preserves overlapping/explicit files',
    () async {
      final temp = await Directory.systemTemp.createTemp('paperplay-folders-');
      addTearDown(() => temp.delete(recursive: true));
      final root = await Directory('${temp.path}/music').create();
      final nested = await Directory('${root.path}/nested').create();
      final first = await File(
        'test/fixtures/cover.m4a',
      ).copy('${root.path}/first.m4a');
      final second = await File(
        'test/fixtures/cover.m4a',
      ).copy('${nested.path}/second.m4a');
      final explicit = await File(
        'test/fixtures/cover.m4a',
      ).copy('${root.path}/explicit.m4a');
      final store = LibraryStore(File('${temp.path}/data/library.json'));
      var playback = _Playback();
      var app = AppState(store, playback)..performanceEnabled = false;
      await app.import([root.path, nested.path, explicit.path]);
      await app.save();
      await store.flush();
      expect(app.local, hasLength(3));
      app.dispose();
      playback.dispose();
      playback = _Playback();
      app = AppState(store, playback);
      await app.initialize();
      expect(app.localRoots, hasLength(2));
      app.removeLocalRoot(root.path);
      expect(
        app.local.map((e) => e.id),
        unorderedEquals([pathKey(second.path), pathKey(explicit.path)]),
      );
      app.removeLocalRoot(nested.path);
      expect(app.local.single.id, pathKey(explicit.path));
      expect(await first.exists(), isTrue);
      expect(await second.exists(), isTrue);
      await app.save();
      await store.flush();
      app.dispose();
      playback.dispose();
    },
  );
}
