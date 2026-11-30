import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/storage/database.dart';

const _themeKey = 'themeMode';
const _localeKey = 'locale';

/// 主题：跟随系统、浅色或深色，存在设置表里，没设置过就跟随系统。
final themeModeProvider = StreamProvider<ThemeMode>(
  (ref) => ref
      .watch(databaseProvider)
      .watchSetting(_themeKey)
      .map((value) => ThemeMode.values.asNameMap()[value] ?? ThemeMode.system),
);

/// 界面语言的语言代码（zh、en）；null 表示跟随系统。
final localeProvider = StreamProvider<Locale?>(
  (ref) => ref
      .watch(databaseProvider)
      .watchSetting(_localeKey)
      .map((value) => value == null ? null : Locale(value)),
);

Future<void> setThemeMode(AppDatabase db, ThemeMode mode) =>
    db.setSetting(_themeKey, mode == ThemeMode.system ? null : mode.name);

Future<void> setLocale(AppDatabase db, Locale? locale) =>
    db.setSetting(_localeKey, locale?.languageCode);
