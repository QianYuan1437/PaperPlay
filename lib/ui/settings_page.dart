import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../app_state.dart';
import '../app_info.dart';
import '../models/library_sort.dart';
import '../models/icon_palette.dart';
import '../services/update_service.dart';
import 'theme.dart';
import 'widgets.dart';
import 'performance_options.dart';
import 'library_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.app, this.showAbout = false});
  final AppState app;
  final bool showAbout;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  AppState get app => widget.app;
  final aboutKey = GlobalKey();
  @override
  void initState() {
    super.initState();
    if (widget.showAbout) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && aboutKey.currentContext != null) {
          Scrollable.ensureVisible(aboutKey.currentContext!);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final appearance = SectionCard(
      key: const ValueKey('settings-appearance'),
      title: '外观',
      icon: Icons.palette_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('显示模式')),
              RoundedSelect(
                value: app.themeMode,
                options: const {
                  ThemeMode.system: '跟随系统',
                  ThemeMode.light: '浅色',
                  ThemeMode.dark: '深色',
                },
                onSelected: (v) {
                  app.themeMode = v;
                  app.changed();
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text('主题色'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final preset in kAccentPresets)
                RepaintBoundary(
                  child: ChoiceChip(
                    showCheckmark: false,
                    label: Text(preset.$2),
                    avatar: CircleAvatar(
                      backgroundColor: Color(preset.$1),
                      radius: 8,
                      child: app.accent == preset.$1
                          ? const Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: Colors.white,
                            )
                          : null,
                    ),
                    selected: app.accent == preset.$1,
                    onSelected: (_) {
                      app.accent = preset.$1;
                      app.changed();
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ListTile(
            title: const Text('图标配色'),
            trailing: MenuAnchor(
              menuChildren: [
                for (final palette in IconPalette.values)
                  MenuItemButton(
                    leadingIcon: Image.asset(
                      palette.asset(),
                      width: 24,
                      height: 24,
                    ),
                    onPressed: () {
                      if (app.iconPalette == palette) return;
                      app.iconPalette = palette;
                      app.changed();
                    },
                    child: Text(palette.label),
                  ),
              ],
              builder: (context, controller, _) => OutlinedButton(
                key: const ValueKey('icon-palette'),
                onPressed: () =>
                    controller.isOpen ? controller.close() : controller.open(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      app.iconPalette.asset(),
                      width: 24,
                      height: 24,
                      gaplessPlayback: true,
                    ),
                    const SizedBox(width: 8),
                    Text(app.iconPalette.label),
                    const SizedBox(width: 8),
                    const Icon(Icons.expand_more_rounded, size: 18),
                  ],
                ),
              ),
            ),
          ),
          SwitchListTile(
            title: const Text('模糊预览'),
            value: app.blurPreviews,
            onChanged: (value) {
              app.blurPreviews = value;
              app.changed();
            },
          ),
          AppearanceOptions(app: app),
        ],
      ),
    );
    final sources = SectionCard(
      title: '媒体来源',
      icon: Icons.folder_open_rounded,
      trailing: OutlinedButton.icon(
        onPressed: () async {
          final value = await FilePicker.platform.getDirectoryPath(
            dialogTitle: '选择 Steam 根目录、库目录或 431960 文件夹',
          );
          if (value != null && !app.manualRoots.contains(value)) {
            app.manualRoots.add(value);
            app.changed();
            await app.scan();
          }
        },
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('订阅目录'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('订阅库默认排序')),
              RoundedSelect(
                key: const ValueKey('subscription-default-sort'),
                value: app.subscriptionSort,
                options: librarySortOptions,
                onSelected: (value) {
                  app.subscriptionSort = value;
                  app.changed();
                },
              ),
            ],
          ),
          Row(
            children: [
              const Expanded(child: Text('本地媒体默认排序')),
              RoundedSelect(
                key: const ValueKey('local-default-sort'),
                value: app.localSort,
                options: librarySortOptions,
                onSelected: (value) {
                  app.localSort = value;
                  app.changed();
                },
              ),
            ],
          ),
          if (app.detectedRoots.isEmpty && app.manualRoots.isEmpty)
            const Text('尚未检测到目录，可添加 Steam 根目录或 431960 文件夹。'),
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 4,
            ),
            title: Text(
              '订阅目录（${app.detectedRoots.length + app.manualRoots.length}）',
            ),
            children: [
              for (final root in app.detectedRoots)
                ListTile(
                  leading: const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 20,
                  ),
                  title: SelectableText(root),
                ),
              for (final root in app.manualRoots)
                ListTile(
                  leading: const Icon(Icons.folder_outlined, size: 20),
                  title: SelectableText(root),
                  trailing: IconButton(
                    tooltip: '移除扫描目录',
                    onPressed: () {
                      app.manualRoots.remove(root);
                      app.changed();
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
            ],
          ),
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            key: const ValueKey('local-source-folders'),
            title: Text('本地文件夹（${app.localRoots.length}）'),
            children: [
              for (final root in app.localRoots)
                ListTile(
                  title: Text(root),
                  trailing: IconButton(
                    tooltip: '移除本地文件夹',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('移除本地文件夹？'),
                          content: Text(
                            '$root\n\n移除来源及仅由此目录导入的媒体记录，磁盘文件和播放队列保持不变。',
                          ),
                          actions: [
                            OutlinedButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('移除'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true) app.removeLocalRoot(root);
                    },
                  ),
                ),
              OutlinedButton.icon(
                onPressed: app.busy
                    ? null
                    : () => importFiles(app, folder: true),
                icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                label: const Text('添加本地文件夹'),
              ),
              const SizedBox(height: 8),
            ],
          ),
          SwitchListTile(
            title: const Text('启动时自动扫描'),
            subtitle: app.lastScan == null
                ? null
                : Text(
                    '最近扫描：${app.lastScan!.toLocal().toString().split('.').first}',
                    style: const TextStyle(fontSize: 12),
                  ),
            value: app.autoScan,
            onChanged: (v) {
              app.autoScan = v;
              app.changed();
            },
          ),
          if (app.warnings.isNotEmpty)
            ExpansionTile(
              title: Text('${app.warnings.length} 条扫描提示'),
              children: [
                for (final warning in app.warnings.take(100))
                  ListTile(dense: true, title: SelectableText(warning)),
              ],
            ),
        ],
      ),
    );
    final window = SectionCard(
      key: const ValueKey('settings-window'),
      title: '窗口与后台播放',
      icon: Icons.desktop_windows_outlined,
      child: Column(
        children: [
          ListenableBuilder(
            listenable: app.playback,
            builder: (context, _) => SwitchListTile(
              key: const ValueKey('remember-progress'),
              title: const Text('记忆播放进度'),
              value: app.playback.progress.enabled,
              onChanged: app.playback.setRememberProgress,
            ),
          ),
          SwitchListTile(
            key: const ValueKey('settings-privacy-mode'),
            title: const Tooltip(
              message: '始终隐藏托盘提示中的媒体名称',
              child: Text('隐私模式'),
            ),
            value: app.privacyMode,
            onChanged: (value) {
              app.privacyMode = value;
              app.changed();
            },
          ),
          SwitchListTile(
            key: const ValueKey('settings-blur-titles'),
            title: const Tooltip(
              message: '遮住媒体库、队列和播放器中的媒体标题，并隐藏托盘中的名称',
              child: Text('模糊预览时同时模糊标题'),
            ),
            value: app.blurTitles,
            onChanged: (value) {
              app.blurTitles = value;
              app.changed();
            },
          ),
          SwitchListTile(
            title: const Text('关闭窗口时收起到托盘'),
            value: app.closeToTray,
            onChanged: (v) {
              app.closeToTray = v;
              app.changed();
            },
          ),
          ListenableBuilder(
            listenable: app.playback,
            builder: (context, _) => SwitchListTile(
              key: const ValueKey('settings-audio-only'),
              title: const Text('纯音频模式'),
              value: app.playback.audioOnly,
              onChanged: app.playback.setAudioOnly,
            ),
          ),
        ],
      ),
    );
    final about = _AboutCard(key: aboutKey, app: app);
    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final child in children) ...[child, const SizedBox(height: 12)],
      ],
    );
    return ListTileTheme(
      data: ListTileTheme.of(context).copyWith(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        minVerticalPadding: 8,
        minTileHeight: 52,
        visualDensity: VisualDensity.standard,
      ),
      child: PageFrame(
        fadeEdges: true,
        title: '偏好设置',
        subtitle: '外观、媒体来源与软件更新。',
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final performance = SectionCard(
                title: '性能配置',
                icon: Icons.speed_rounded,
                child: PerformanceOptions(app: app),
              );
              if (constraints.maxWidth < 700) {
                return column([
                  appearance,
                  window,
                  sources,
                  performance,
                  about,
                ]);
              }
              return column([
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: appearance),
                      const SizedBox(width: 12),
                      Expanded(child: window),
                    ],
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: performance),
                    const SizedBox(width: 12),
                    Expanded(child: column([sources, about])),
                  ],
                ),
              ]);
            },
          ),
        ],
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard({super.key, required this.app});
  final AppState app;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.updates,
    builder: (context, _) => SectionCard(
      title: '关于 PaperPlay',
      icon: Icons.info_outline_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => launchUrl(
                  Uri.parse('https://github.com/QianYuan1437/PaperPlay'),
                ),
                child: const Text('项目主页'),
              ),
              OutlinedButton(
                onPressed: () => Process.run(
                  Platform.isLinux ? 'xdg-open' : 'explorer.exe',
                  [app.store.file.parent.path],
                ),
                child: const Text('打开数据目录'),
              ),
              OutlinedButton(
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: 'PaperPlay',
                  applicationIcon: Image.asset(
                    app.iconPalette.asset(),
                    width: 52,
                    height: 52,
                  ),
                  applicationVersion: appVersion,
                ),
                child: const Text('开源许可'),
              ),
              OutlinedButton(
                key: const ValueKey('settings-updates'),
                onPressed: app.updates.status == UpdateStatus.checking
                    ? null
                    : app.updates.check,
                child: Tooltip(
                  message: '检查更新',
                  child: Text(switch (app.updates.status) {
                    UpdateStatus.checking => '检查中…',
                    UpdateStatus.current => 'v${app.updates.currentVersion}',
                    UpdateStatus.available =>
                      '需要更新 · v${app.updates.latestVersion}',
                    UpdateStatus.idle || UpdateStatus.failed => '检查更新',
                  }),
                ),
              ),
              if (app.updates.status == UpdateStatus.available)
                OutlinedButton(
                  onPressed: () => launchUrl(
                    app.updates.releaseUrl!,
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('查看并下载更新'),
                ),
            ],
          ),
          if (app.updates.status == UpdateStatus.failed) ...[
            const SizedBox(height: 10),
            Text(app.updates.message, key: const ValueKey('update-status')),
          ],
        ],
      ),
    ),
  );
}
