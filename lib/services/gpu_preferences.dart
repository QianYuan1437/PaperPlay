import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class GpuPreferences extends ChangeNotifier {
  static const channel = MethodChannel('paperplay/metrics');
  String requested = 'auto';
  String active = 'auto';
  String? error;
  bool saving = false;
  Map<String, String> get options => {
    'auto': '自动选择',
    if (Platform.isLinux) ...{
      'intel': 'Intel 核显',
      'amd': 'AMD 核显',
    } else
      'integrated': '集显优先',
    'discrete': '独显优先',
  };
  bool get needsRestart => requested != active;
  Future<void> initialize() => _apply(null);
  Future<void> select(String value) => _apply(value);
  Future<void> _apply(String? value) async {
    if (saving) return;
    saving = true;
    error = null;
    notifyListeners();
    try {
      final result = await channel.invokeMapMethod<String, dynamic>(
        'gpuPolicy',
        value,
      );
      requested = result?['requested'] as String? ?? 'auto';
      active = result?['active'] as String? ?? 'auto';
      error = result?['error'] as String?;
    } on MissingPluginException {
      error = '当前环境未提供显卡策略接口';
    } on PlatformException catch (e) {
      error = e.message ?? '显卡策略保存失败';
    } finally {
      saving = false;
      notifyListeners();
    }
  }
}
