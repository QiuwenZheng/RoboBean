import 'dart:convert';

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

/// 聊天会话。
class Conversations extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 默认取第一条消息的开头。
  TextColumn get title => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

enum MessageRole { user, assistant }

enum MessageStatus {
  /// 正在生成。生成中的内容只在内存里（ChatController），结束时才写进数据库。
  streaming,
  done,

  /// 用户点了停止，保留已经生成的部分。
  stopped,
  error,
}

class Messages extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get conversationId =>
      integer().references(Conversations, #id, onDelete: KeyAction.cascade)();
  TextColumn get role => textEnum<MessageRole>()();
  TextColumn get content => text().withDefault(const Constant(''))();

  /// 思考内容，只显示，不回传给模型。
  TextColumn get reasoning => text().withDefault(const Constant(''))();
  TextColumn get status => textEnum<MessageStatus>()();
  TextColumn get error => text().nullable()();

  /// 生成这条回复的模型 ID，用户消息为空。
  TextColumn get model => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// 用户发的图片，存的是 ImageStore 里的文件名（第 3 版加的）。
  TextColumn get images => text()
      .map(const _StringListConverter())
      .withDefault(const Constant('[]'))();
}

/// 字符串列表存成 JSON 文本。
class _StringListConverter extends TypeConverter<List<String>, String> {
  const _StringListConverter();

  @override
  List<String> fromSql(String fromDb) =>
      (jsonDecode(fromDb) as List).cast<String>();

  @override
  String toSql(List<String> value) => jsonEncode(value);
}

/// 一个能直接用的模型：模型本身加上它所属的服务商。
class ResolvedModel {
  const ResolvedModel(this.provider, this.model);

  final ModelProvider provider;
  final ProviderModel model;
}

const _defaultModelKey = 'defaultModelId';

@DriftDatabase(
  tables: [
    ModelProviders,
    ProviderModels,
    AppSettings,
    Conversations,
    Messages,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'andrent'));

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // createTable 按最新的表结构建，已经带了第 3 版的 images 列。
        await m.createTable(conversations);
        await m.createTable(messages);
      } else if (from < 3) {
        await m.addColumn(messages, messages.images);
      }
    },
    beforeOpen: (_) async {
      // SQLite 默认不执行外键约束，不打开的话删服务商时不会连带删掉它的模型。
      await customStatement('PRAGMA foreign_keys = ON');
      // 上次生成到一半时进程被杀，那条回复就停在 streaming 了。
      await (update(messages)
            ..where((t) => t.status.equalsValue(MessageStatus.streaming)))
          .write(const MessagesCompanion(status: Value(MessageStatus.stopped)));
    },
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

  /// 添加模型，已经有的跳过。还没有默认模型（或原来的默认模型已被删掉）时，把第一个设为默认。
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
        if (await defaultModel() != null || modelIds.isEmpty) return;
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

  Future<void> setDefaultModel(int modelId) =>
      setSetting(_defaultModelKey, '$modelId');

  Stream<String?> watchSetting(String key) =>
      (select(appSettings)..where((t) => t.key.equals(key)))
          .map((row) => row.value)
          .watchSingleOrNull();

  /// 写一项设置；[value] 为 null 时删掉这一项，回到默认。
  Future<void> setSetting(String key, String? value) async {
    if (value == null) {
      await (delete(appSettings)..where((t) => t.key.equals(key))).go();
    } else {
      await into(appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value),
      );
    }
  }

  /// 默认模型；没选过，或者选的模型已经被删掉时为 null。
  Stream<ResolvedModel?> watchDefaultModel() =>
      _resolved(defaultOnly: true).watchSingleOrNull();

  Future<ResolvedModel?> defaultModel() =>
      _resolved(defaultOnly: true).getSingleOrNull();

  Future<int> createConversation(String title) =>
      into(conversations).insert(ConversationsCompanion.insert(title: title));

  /// 会话列表，最近有消息的排在前面（按最后一条消息的 id，理由同 [latestConversationId]）。
  /// [keyword] 不为空时，只要标题或某条消息里包含它的会话。
  Stream<List<Conversation>> watchConversations([String keyword = '']) {
    final last = messages.id.max();
    final query =
        select(conversations).join([
            innerJoin(
              messages,
              messages.conversationId.equalsExp(conversations.id),
              useColumns: false,
            ),
          ])
          ..addColumns([last])
          ..groupBy([conversations.id])
          ..orderBy([OrderingTerm.desc(last)]);
    final text = keyword.trim();
    if (text.isNotEmpty) {
      // % 和 _ 在 LIKE 里是通配符，用户搜的就是这两个字符时要按原样匹配。
      final pattern =
          '%${text.replaceAllMapped(RegExp(r'[%_\\]'), (m) => '\\${m[0]}')}%';
      final matched = alias(messages, 'matched');
      query.where(
        conversations.title.like(pattern, escapeChar: r'\') |
            existsQuery(
              select(matched)..where(
                (t) =>
                    t.conversationId.equalsExp(conversations.id) &
                    t.content.like(pattern, escapeChar: r'\'),
              ),
            ),
      );
    }
    return query.map((row) => row.readTable(conversations)).watch();
  }

  Stream<Conversation?> watchConversation(int id) => (select(
    conversations,
  )..where((t) => t.id.equals(id))).watchSingleOrNull();

  Future<void> renameConversation(int id, String title) =>
      (update(conversations)..where((t) => t.id.equals(id))).write(
        ConversationsCompanion(title: Value(title.trim())),
      );

  /// 删除会话，它的消息随外键连带删除。返回这些消息带的图片文件名，图片文件由调用方删。
  Future<List<String>> deleteConversation(int id) => transaction(() async {
    final images = [for (final m in await messagesOf(id)) ...m.images];
    await (delete(conversations)..where((t) => t.id.equals(id))).go();
    return images;
  });

  /// 最后一条消息所在的会话。按消息 id 而不是时间排：时间只精确到秒。
  Future<int?> latestConversationId() =>
      (selectOnly(messages)
            ..addColumns([messages.conversationId])
            ..orderBy([OrderingTerm.desc(messages.id)])
            ..limit(1))
          .map((row) => row.read(messages.conversationId))
          .getSingleOrNull();

  Stream<List<Message>> watchMessages(int conversationId) =>
      _messages(conversationId).watch();

  Future<List<Message>> messagesOf(int conversationId) =>
      _messages(conversationId).get();

  Future<Message> addMessage(MessagesCompanion message) =>
      into(messages).insertReturning(message);

  Future<void> saveMessage(Message message) =>
      update(messages).replace(message);

  Future<void> deleteMessage(int id) =>
      (delete(messages)..where((t) => t.id.equals(id))).go();

  SimpleSelectStatement<$MessagesTable, Message> _messages(
    int conversationId,
  ) => select(messages)
    ..where((t) => t.conversationId.equals(conversationId))
    ..orderBy([(t) => OrderingTerm(expression: t.id)]);

  /// 模型连同服务商；[defaultOnly] 时只查默认模型。
  Selectable<ResolvedModel> _resolved({bool defaultOnly = false}) {
    final query =
        select(providerModels).join([
          innerJoin(
            modelProviders,
            modelProviders.id.equalsExp(providerModels.providerId),
          ),
          // 默认模型的 id 在设置表里。要用连接而不是先读设置再查模型：drift 只在
          // 查询涉及的表变化时重新查询，这样改默认模型、删模型、删服务商都会触发。
          if (defaultOnly)
            innerJoin(
              appSettings,
              appSettings.key.equals(_defaultModelKey) &
                  appSettings.value.equalsExp(providerModels.id.cast<String>()),
            ),
        ])..orderBy([
          OrderingTerm(expression: modelProviders.id),
          OrderingTerm(expression: providerModels.modelId),
        ]);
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
