import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import '../app_state.dart';
import '../models/library_sort.dart';
import '../models/media_entry.dart';
import 'widgets.dart';

Future<void> importFiles(AppState app, {bool folder = false}) async {
  try {
    if (folder) {
      final path = await FilePicker.platform.getDirectoryPath(
        dialogTitle: '导入媒体文件夹',
      );
      if (path != null) await app.import([path]);
    } else {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: [...videoExtensions, ...audioExtensions],
        dialogTitle: '导入视频或音频',
      );
      if (result != null) {
        await app.import(result.paths.whereType<String>().toList());
      }
    }
  } catch (e) {
    app.message = '无法打开文件选择器：$e';
    app.changed();
  }
}

class ImportMenu extends StatelessWidget {
  const ImportMenu({super.key, required this.app});
  final AppState app;
  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      MenuItemButton(
        onPressed: () => importFiles(app),
        leadingIcon: const Icon(Icons.insert_drive_file_outlined),
        child: const Text('导入文件'),
      ),
      MenuItemButton(
        onPressed: () => importFiles(app, folder: true),
        leadingIcon: const Icon(Icons.folder_open_rounded),
        child: const Text('导入文件夹'),
      ),
    ],
    builder: (context, controller, _) => IconButton.filled(
      style: _iconStyle,
      key: const ValueKey('import-menu'),
      tooltip: '导入文件或文件夹',
      onPressed: app.busy
          ? null
          : () => controller.isOpen ? controller.close() : controller.open(),
      icon: const Icon(Icons.add_rounded),
    ),
  );
}

const _sortIcons = {
  'recent': Icons.schedule_rounded,
  'title': Icons.sort_by_alpha_rounded,
  'size': Icons.insert_drive_file_outlined,
};
const _toolbarHeight = 40.0;
const _toolbarIcon = 20.0;
const _toolbarRadius = BorderRadius.all(Radius.circular(10));
const _toolbarShape = RoundedRectangleBorder(borderRadius: _toolbarRadius);
final _iconStyle = IconButton.styleFrom(
  iconSize: _toolbarIcon,
  fixedSize: const Size.square(_toolbarHeight),
  shape: _toolbarShape,
  visualDensity: VisualDensity.standard,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);
const _actionStyle = ButtonStyle(
  shape: WidgetStatePropertyAll(_toolbarShape),
  minimumSize: WidgetStatePropertyAll(Size(0, _toolbarHeight)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
  visualDensity: VisualDensity.standard,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.app,
    required this.source,
    required this.openPlayer,
  });
  final AppState app;
  final MediaSource source;
  final VoidCallback openPlayer;
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final selected = <String>{};
  final search = TextEditingController();
  final scroll = ScrollController();
  bool favoritesOnly = false;
  String get sort => wallpaper ? app.subscriptionSort : app.localSort;
  String kind = 'all';
  AppState get app => widget.app;
  bool get wallpaper => widget.source == MediaSource.wallpaper;
  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  // Scans and imports replace the source list. Removals change its length.
  // Favourites are mutable, so don't reuse a list filtered by favourites.
  Object? _filterKey;
  List<MediaEntry> _filtered = const [];

  List<MediaEntry> _filter(List<MediaEntry> source) {
    final query = search.text.trim().toLowerCase();
    final key = (source, source.length, query, sort, kind);
    if (!favoritesOnly && key == _filterKey) return _filtered;
    final result = source
        .where(
          (e) =>
              (!favoritesOnly || app.favorites.contains(e.id)) &&
              (kind == 'all' || (kind == 'audio' ? e.isAudio : !e.isAudio)) &&
              (query.isEmpty ||
                  '${e.title} ${e.tags.join(' ')} ${e.workshopId ?? ''} ${e.path}'
                      .toLowerCase()
                      .contains(query)),
        )
        .toList();
    result.sort(
      (a, b) => switch (sort) {
        'recent' => b.modified.compareTo(a.modified),
        'size' => b.bytes.compareTo(a.bytes),
        _ => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      },
    );
    if (!favoritesOnly) {
      _filterKey = key;
      _filtered = result;
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final source = wallpaper ? app.subscriptions : app.local;
    final nextSort = switch (sort) {
      'recent' => 'title',
      'title' => 'size',
      _ => 'recent',
    };
    final filtered = _filter(source);
    final chosen = selected.isEmpty
        ? const <MediaEntry>[]
        : filtered.where((e) => selected.contains(e.id)).toList();
    final actionItems = chosen.isEmpty ? filtered : chosen;
    final extraTextWidth =
        (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(
          0.0,
          double.infinity,
        ) *
        12;
    void enqueue() {
      app.playback.enqueue(actionItems);
      _toast('已加入播放队列');
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                height: _toolbarHeight,
                width: constraints.maxWidth.clamp(
                  640.0 + extraTextWidth,
                  double.infinity,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: '搜索',
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                          ),
                          border: const OutlineInputBorder(
                            borderRadius: _toolbarRadius,
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: const OutlineInputBorder(
                            borderRadius: _toolbarRadius,
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: _toolbarRadius,
                            borderSide: BorderSide(
                              color: Theme.of(context).colorScheme.primary,
                              width: 1.6,
                            ),
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: _toolbarIcon,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      style: _iconStyle,
                      tooltip: wallpaper ? '扫描订阅' : '刷新本地媒体',
                      onPressed: app.busy
                          ? null
                          : wallpaper
                          ? app.scan
                          : app.refreshLocalMedia,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    const SizedBox(width: 6),
                    IconButton.outlined(
                      style: _iconStyle,
                      tooltip: '我的收藏',
                      isSelected: favoritesOnly,
                      onPressed: () =>
                          setState(() => favoritesOnly = !favoritesOnly),
                      icon: Icon(
                        favoritesOnly
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.outlined(
                      key: ValueKey(
                        wallpaper ? 'subscription-sort' : 'local-sort',
                      ),
                      style: _iconStyle,
                      tooltip:
                          '当前排序：${librarySortOptions[sort]}，点击切换为${librarySortOptions[nextSort]}',
                      onPressed: () {
                        if (wallpaper) {
                          app.subscriptionSort = nextSort;
                        } else {
                          app.localSort = nextSort;
                        }
                        app.changed();
                      },
                      icon: Icon(_sortIcons[sort]),
                    ),
                    const SizedBox(width: 6),
                    IconButton.outlined(
                      style: _iconStyle,
                      tooltip: '全选',
                      onPressed: filtered.isEmpty
                          ? null
                          : () => setState(() {
                              if (chosen.length == filtered.length) {
                                selected.clear();
                              } else {
                                selected.addAll(filtered.map((e) => e.id));
                              }
                            }),
                      icon: Icon(
                        chosen.length == filtered.length && filtered.isNotEmpty
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.tonalIcon(
                      style: _actionStyle,
                      onPressed: actionItems.isEmpty
                          ? null
                          : () {
                              app.playback.play(actionItems);
                              widget.openPlayer();
                            },
                      icon: const Icon(
                        Icons.play_arrow_rounded,
                        size: _toolbarIcon,
                      ),
                      label: Text(chosen.isEmpty ? '播放全部' : '播放所选'),
                    ),
                    const SizedBox(width: 6),
                    if (constraints.maxWidth <
                            (wallpaper ? 700 : 790) + extraTextWidth &&
                        (!wallpaper || chosen.isNotEmpty))
                      IconButton.outlined(
                        style: _iconStyle,
                        tooltip: '加入队列',
                        onPressed: actionItems.isEmpty ? null : enqueue,
                        icon: const Icon(Icons.playlist_add_rounded),
                      )
                    else
                      OutlinedButton.icon(
                        style: _actionStyle,
                        onPressed: actionItems.isEmpty ? null : enqueue,
                        icon: const Icon(
                          Icons.playlist_add_rounded,
                          size: _toolbarIcon,
                        ),
                        label: const Text('加入队列'),
                      ),
                    const SizedBox(width: 6),
                    IconButton.outlined(
                      style: _iconStyle,
                      tooltip: '保存为列表',
                      onPressed: actionItems.isEmpty
                          ? null
                          : () => _save(actionItems),
                      icon: const Icon(Icons.playlist_add_check_rounded),
                    ),
                    if (!wallpaper) ...[
                      const SizedBox(width: 6),
                      MenuAnchor(
                        menuChildren: [
                          for (final option in const {
                            'all': '全部类型',
                            'video': '视频',
                            'audio': '音频',
                          }.entries)
                            MenuItemButton(
                              leadingIcon: Icon(
                                kind == option.key ? Icons.check_rounded : null,
                              ),
                              onPressed: () =>
                                  setState(() => kind = option.key),
                              child: Text(option.value),
                            ),
                        ],
                        builder: (context, controller, _) =>
                            IconButton.outlined(
                              style: _iconStyle,
                              tooltip: switch (kind) {
                                'audio' => '仅音频',
                                'video' => '仅视频',
                                _ => '全部类型',
                              },
                              isSelected: kind != 'all',
                              icon: Icon(switch (kind) {
                                'audio' => Icons.audiotrack_rounded,
                                'video' => Icons.movie_rounded,
                                _ => Icons.filter_list_rounded,
                              }),
                              onPressed: () => controller.isOpen
                                  ? controller.close()
                                  : controller.open(),
                            ),
                      ),
                      const SizedBox(width: 6),
                      ImportMenu(app: app),
                    ],
                    if (chosen.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      IconButton.outlined(
                        style: _iconStyle,
                        tooltip: '移出媒体库',
                        onPressed: () => _forget(chosen),
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: EmptyState(
                      icon: wallpaper
                          ? Icons.wallpaper_rounded
                          : Icons.video_library_outlined,
                      title: source.isEmpty
                          ? (wallpaper ? '开始整理你的壁纸收藏' : '你的本地影音空间')
                          : '没有匹配的媒体',
                      description: source.isEmpty
                          ? (wallpaper
                                ? '自动查找 Steam 订阅目录，也可以在设置中添加路径。'
                                : '支持视频与音频文件，导入文件夹时会包含子文件夹。')
                          : '试试其他关键词，或清除收藏 / 类型筛选。',
                      action: source.isEmpty
                          ? OutlinedButton(
                              onPressed: app.busy
                                  ? null
                                  : wallpaper
                                  ? app.scan
                                  : () => importFiles(app),
                              child: Text(wallpaper ? '查找本地订阅' : '选择媒体文件'),
                            )
                          : null,
                    ),
                  )
                : ClipRect(
                    key: const ValueKey('library-scroll-viewport'),
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(
                        context,
                      ).copyWith(scrollbars: false),
                      child: Scrollbar(
                        controller: scroll,
                        thumbVisibility: true,
                        child: ScrollEdgeFade(
                          child: GridView.builder(
                            controller: scroll,
                            padding: const EdgeInsets.only(
                              top: 16,
                              bottom: 26,
                              right: 24,
                            ),
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 290,
                                  mainAxisExtent: 226,
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 12,
                                ),
                            itemCount: filtered.length,
                            itemBuilder: (context, i) {
                              final item = filtered[i];
                              return _MediaCard(
                                entry: item,
                                selected: selected.contains(item.id),
                                favorite: app.favorites.contains(item.id),
                                onSelect: () => setState(() {
                                  if (!selected.add(item.id)) {
                                    selected.remove(item.id);
                                  }
                                }),
                                onFavorite: () => app.favorite(item),
                                onPlay: () {
                                  app.playback.play(filtered, start: i);
                                  widget.openPlayer();
                                },
                                onAudio: wallpaper
                                    ? () => app.playback.play([
                                        item,
                                      ], asAudio: true)
                                    : null,
                                onEnqueue: () {
                                  app.playback.enqueue([item]);
                                  _toast('已加入播放队列');
                                },
                                onForget: () => _forget([item]),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  void _toast(String message) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
  );
  Future<void> _save(List<MediaEntry> items) async {
    final name = await askName(context);
    if (name != null) {
      app.savePlaylist(name, items);
      if (mounted) _toast('播放列表已保存');
    }
  }

  Future<void> _forget(List<MediaEntry> items) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('移出媒体库？'),
        content: Text(
          '移除 ${items.length} 项记录，磁盘文件不会删除，也不会取消 Steam 订阅。订阅项目再次扫描后会重新显示。',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('移出'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      app.forget(items);
      if (mounted) setState(() => selected.removeAll(items.map((e) => e.id)));
    }
  }
}

class _MediaCard extends StatelessWidget {
  const _MediaCard({
    required this.entry,
    required this.selected,
    required this.favorite,
    required this.onSelect,
    required this.onFavorite,
    required this.onPlay,
    required this.onAudio,
    required this.onEnqueue,
    required this.onForget,
  });
  final MediaEntry entry;
  final bool selected;
  final bool favorite;
  final VoidCallback onSelect, onFavorite, onPlay, onEnqueue, onForget;
  final VoidCallback? onAudio;
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    shape: selected
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: Theme.of(context).colorScheme.primary,
              width: 2,
            ),
          )
        : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              InkWell(
                onTap: onPlay,
                child: MediaArt(entry: entry, radius: 0),
              ),
              Positioned(
                left: 8,
                top: 8,
                child: Material(
                  color: Colors.black.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                  child: Checkbox(
                    value: selected,
                    onChanged: (_) => onSelect(),
                    side: const BorderSide(color: Colors.white),
                    checkColor: Colors.white,
                  ),
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    entry.format,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 0),
          child: MediaTitle(
            child: Text(
              entry.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 6, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  formatBytes(entry.bytes),
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                tooltip: favorite ? '取消收藏' : '收藏',
                onPressed: onFavorite,
                iconSize: 19,
                icon: Icon(
                  favorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: favorite
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
              ),
              MenuAnchor(
                menuChildren: [
                  MenuItemButton(
                    onPressed: onPlay,
                    leadingIcon: const Icon(Icons.play_arrow_rounded),
                    child: const Text('播放'),
                  ),
                  if (onAudio != null)
                    MenuItemButton(
                      onPressed: onAudio,
                      leadingIcon: const Icon(Icons.headphones_rounded),
                      child: const Text('只听声音'),
                    ),
                  MenuItemButton(
                    onPressed: onEnqueue,
                    leadingIcon: const Icon(Icons.playlist_add_rounded),
                    child: const Text('加入队列'),
                  ),
                  MenuItemButton(
                    onPressed: () async {
                      await Process.run(
                        Platform.isLinux ? 'xdg-open' : 'explorer.exe',
                        [p.dirname(entry.path)],
                      );
                    },
                    leadingIcon: const Icon(Icons.folder_open_rounded),
                    child: const Text('打开所在文件夹'),
                  ),
                  if (entry.workshopId != null &&
                      RegExp(r'^\d+$').hasMatch(entry.workshopId!))
                    MenuItemButton(
                      onPressed: () => launchUrl(
                        Uri.https(
                          'steamcommunity.com',
                          '/sharedfiles/filedetails/',
                          {'id': entry.workshopId!},
                        ),
                      ),
                      leadingIcon: const Icon(Icons.open_in_new_rounded),
                      child: const Text('查看创意工坊'),
                    ),
                  MenuItemButton(
                    onPressed: onForget,
                    leadingIcon: const Icon(
                      Icons.remove_circle_outline_rounded,
                    ),
                    child: const Text('移出媒体库'),
                  ),
                ],
                builder: (context, controller, _) => IconButton(
                  tooltip: '更多操作',
                  icon: const Icon(Icons.more_horiz_rounded),
                  onPressed: () => controller.isOpen
                      ? controller.close()
                      : controller.open(),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
