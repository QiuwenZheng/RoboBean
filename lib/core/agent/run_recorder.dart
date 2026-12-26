import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;

import '../storage/database.dart';
import '../storage/image_store.dart';
import 'run_record.dart';

/// 把一次手机任务的每一步存进数据库，截图存成文件。聊天里的任务卡片读的就是这些。
class RunRecorder {
  RunRecorder(this._db, this._images, this._runId);

  final AppDatabase _db;
  final ImageStore _images;
  final int _runId;

  /// 执行前先存下来：界面上能看到正在做什么，进程中途被杀也留有记录。
  Future<void> start(
    int number, {
    required String action,
    required String? purpose,
    required String screen,
    required String modelOutput,
    required Uint8List? screenshot,
  }) async => _db.addStep(
    AgentStepsCompanion.insert(
      runId: _runId,
      number: number,
      action: action,
      purpose: Value(purpose),
      screen: screen,
      modelOutput: modelOutput,
      screenshot: Value(
        screenshot == null ? null : await _images.saveScreenshot(screenshot),
      ),
    ),
  );

  Future<void> save(RunRecord record) =>
      _db.saveRecord(_runId, jsonEncode(record));

  Future<void> finish(
    int number, {
    required String result,
    required bool changed,
  }) => _db.updateStep(
    _runId,
    number,
    AgentStepsCompanion(result: Value(result), changed: Value(changed)),
  );
}
