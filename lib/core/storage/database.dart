import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'database.g.dart';

/// 模型服务商。API Key 不进数据库，存在加密存储里（见 ModelCatalog）。
class ModelProviders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();

  /// 协议类型。M2 只有 OpenAI 兼容（openai），以后加 Anthropic、Gemini 原生协议（设计文档 8.3）。
  TextColumn get type => text().withDefault(const Constant('openai'))();
  TextColumn get baseUrl => text()();
}

/// 服务商下用户选用的模型。
class ProviderModels extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get providerId =>
      integer().references(ModelProviders, #id, onDelete: KeyAction.cascade)();

  /// 服务商那边的模型 ID，例如 deepseek-flash。
  TextColumn get modelId => text()();

  /// 能看图（设计文档 8.2）。决定能不能发图片、Agent 能不能附截图。
  BoolColumn get vision => boolean().withDefault(const Constant(false))();

  @override
  List<Set<Column>> get uniqueKeys => [
    {providerId, modelId},
  ];
}

/// 应用级的键值设置，例如默认模型。
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// 一个能直接用的模型：模型本身加上它所属的服务商。
class ResolvedModel {
  const ResolvedModel(this.provider, this.model);

  final ModelProvider provider;
  final ProviderModel model;
}

const _defaultModelKey = 'defaultModelId';

@DriftDatabase(tables: [ModelProviders, ProviderModels, AppSettings])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'andrent'));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    // SQLite 默认不执行外键约束，不打开的话删服务商时不会连带删掉它的模型。
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );

  Stream<List<ModelProvider>> watchProviders() => (select(
    modelProviders,
  )..orderBy([(t) => OrderingTerm(expression: t.id)])).watch();

  Future<ModelProvider?> getProvider(int id) =>
      (select(modelProviders)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// 新建（[id] 为空）或修改服务商，返回它的 id。
  Future<int> saveProvider({
    int? id,
    required String name,
    required String baseUrl,
  }) async {
    final row = ModelProvidersCompanion(
      name: Value(name.trim()),
      baseUrl: Value(baseUrl.trim()),
    );
    if (id == null) return into(modelProviders).insert(row);
    await (update(modelProviders)..where((t) => t.id.equals(id))).write(row);
    return id;
  }

  Future<void> deleteProvider(int id) =>
      (delete(modelProviders)..where((t) => t.id.equals(id))).go();

  Stream<List<ProviderModel>> watchModels(int providerId) =>
      (select(providerModels)
            ..where((t) => t.providerId.equals(providerId))
            ..orderBy([(t) => OrderingTerm(expression: t.modelId)]))
          .watch();

  /// 所有服务商的所有模型，选默认模型时用。
  Stream<List<ResolvedModel>> watchAllModels() => _resolved().watch();

  /// 添加模型，已经有的跳过。还没有默认模型时，把第一个设为默认。
  Future<void> addModels(int providerId, List<String> modelIds) =>
      transaction(() async {
        await batch((b) {
          b.insertAll(providerModels, [
            for (final modelId in modelIds)
              ProviderModelsCompanion.insert(
                providerId: providerId,
                modelId: modelId,
              ),
          ], mode: InsertMode.insertOrIgnore);
        });
        if (await _defaultModelId() != null || modelIds.isEmpty) return;
        final first =
            await (select(providerModels)..where(
                  (t) =>
                      t.providerId.equals(providerId) &
                      t.modelId.equals(modelIds.first),
                ))
                .getSingle();
        await setDefaultModel(first.id);
      });

  Future<void> setVision(int modelId, bool vision) =>
      (update(providerModels)..where((t) => t.id.equals(modelId))).write(
        ProviderModelsCompanion(vision: Value(vision)),
      );

  Future<void> deleteModel(int id) =>
      (delete(providerModels)..where((t) => t.id.equals(id))).go();

  Future<void> setDefaultModel(int modelId) => into(appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: _defaultModelKey, value: '$modelId'),
      );

  /// 默认模型；没选过，或者选的模型已经被删掉时为 null。
  Stream<ResolvedModel?> watchDefaultModel() => watchSetting(_defaultModelKey)
      .asyncMap(
        (value) => value == null
            ? null
            : _resolved(int.tryParse(value)).getSingleOrNull(),
      );

  Future<ResolvedModel?> defaultModel() => watchDefaultModel().first;

  Stream<String?> watchSetting(String key) =>
      (select(appSettings)..where((t) => t.key.equals(key)))
          .map((row) => row.value)
          .watchSingleOrNull();

  Future<int?> _defaultModelId() async =>
      int.tryParse(await watchSetting(_defaultModelKey).first ?? '');

  /// 模型连同服务商；给了 [modelId] 就只查那一个。
  Selectable<ResolvedModel> _resolved([int? modelId]) {
    final query =
        select(providerModels).join([
          innerJoin(
            modelProviders,
            modelProviders.id.equalsExp(providerModels.providerId),
          ),
        ])..orderBy([
          OrderingTerm(expression: modelProviders.id),
          OrderingTerm(expression: providerModels.modelId),
        ]);
    if (modelId != null) query.where(providerModels.id.equals(modelId));
    return query.map(
      (row) => ResolvedModel(
        row.readTable(modelProviders),
        row.readTable(providerModels),
      ),
    );
  }
}

final databaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
});
