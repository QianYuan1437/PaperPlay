/// Order matches the embedded Windows icon groups in Runner.rc.
/// The saved preference uses the name so older libraries keep their selection.
enum IconPalette {
  wave('原色'),
  indigo('靛蓝'),
  mint('青碧'),
  violet('紫罗兰'),
  cherry('樱桃'),
  glacier('冰川');

  const IconPalette(this.label);
  final String label;

  static IconPalette restore(Object? value) =>
      values.firstWhere((item) => item.name == value, orElse: () => wave);

  String asset({bool playing = false, bool windows = false}) {
    final suffix = this == wave ? '' : '_$name';
    final state = playing ? '_playing' : '';
    return windows
        ? 'assets/tray$suffix$state.ico'
        : 'assets/logo$suffix$state.png';
  }
}
