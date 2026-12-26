import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../llm/chat_types.dart';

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

enum MessageRole {
  user,
  assistant,

  /// 一个工具的执行结果，排在要求调用它的回复后面。
  tool,
}

enum MessageStatus {
  /// 正在生成，或者工具正在执行。生成中的内容只在内存里（ChatController），结束时才写进数据库。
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

  /// 思考内容，默认折叠显示；下一轮随历史回传给模型（设计文档 8.2）。
  TextColumn get reasoning => text().withDefault(const Constant(''))();
  TextColumn get status => textEnum<MessageStatus>()();
  TextColumn get error => text().nullable()();

  /// 生成这条回复的模型 ID，用户消息为空。
  TextColumn get model => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// 用户发的图片，存的是 ImageStore 里的文件名（第 3 版加的）。
  TextColumn get images =>
      text().map(_stringList).withDefault(const Constant('[]'))();

  /// 这条回复要求调用的工具（第 4 版加的，下一列也是）。
  TextColumn get toolCalls =>
      text().map(_toolCalls).withDefault(const Constant('[]'))();

  /// role 是 tool 时，对应哪个工具调用。
  TextColumn get toolCallId => text().nullable()();
}

/// 手机任务的结果。
enum AgentOutcome {
  succeeded('成功'),
  failed('失败'),
  needsUser('需要用户处理'),
  cancelled('已停止'),
  stepLimit('超出步数'),
  timeLimit('超时'),
  error('出错'),

  /// 进程在任务中途被杀，下次打开数据库时标记。
  interrupted('已中断');

  const AgentOutcome(this.label);

  /// 给模型和日志看的；界面上的文字在 ARB 里。
  final String label;
}

/// 手机子 Agent 的一次任务（设计文档第 10 节）。
class AgentRuns extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 聊天里这次工具调用的消息（role 是 tool），任务卡片就显示在它的位置上。
  IntColumn get messageId => integer().unique().references(
    Messages,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get goal => text()();

  /// 还在执行时为空。
  TextColumn get outcome => textEnum<AgentOutcome>().nullable()();
  TextColumn get summary => text().withDefault(const Constant(''))();

  /// 用户的要求和已经按下去的操作（RunRecord 的 JSON），接着做时用。第 4 版的任务没有。
  TextColumn get record => text().nullable()();
  DateTimeColumn get startedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get endedAt => dateTime().nullable()();
}

/// 任务里的一步。执行前先存一次，执行完再补上结果。
class AgentSteps extends Table {
  IntColumn get runId =>
      integer().references(AgentRuns, #id, onDelete: KeyAction.cascade)();

  /// 第几步，从 1 开始。
  IntColumn get number => integer()();

  /// 执行的动作，例如 `tap [12]「显示和亮度」`。
  TextColumn get action => text()();

  /// 模型说这一步要做什么；finish 和 ask_user 是它给用户的话。
  TextColumn get purpose => text().nullable()();

  /// 执行前的屏幕，就是发给模型的文字描述。
  TextColumn get screen => text()();

  /// 模型的思考和说的话。
  TextColumn get modelOutput => text()();

  /// 执行前的截图，ImageStore 里的文件名。发给了模型的才有，任务结束那一步总是有。
  TextColumn get screenshot => text().nullable()();

  TextColumn get result => text().nullable()();

  /// 执行后界面有没有变化。
  BoolColumn get changed => boolean().nullable()();

  @override
  Set<Column> get primaryKey => {runId, number};
}

// 列表存成 JSON 文本。
final _stringList = TypeConverter.json2<List<String>>(
  fromJson: (json) => (json as List).cast(),
);
final _toolCalls = TypeConverter.json2<List<ToolCall>>(
  fromJson: (json) => [
    for (final call in json as List)
      ToolCall.fromJson(call as Map<String, dynamic>),
  ],
);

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
    AgentRuns,
    AgentSteps,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'robobean'));

  /// v0.1.0 发布时是第 4 版。改表结构时加一，并在 onUpgrade 里写升级步骤，
  /// 写了就一直保留：用户手机上可能是任何一个旧版本（设计文档第 10 节）。
  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 5) await m.addColumn(agentRuns, agentRuns.record);
    },
    beforeOpen: (_) async {
      // SQLite 默认不执行外键约束，不打开的话删服务商时不会连带删掉它的模型。
      await customStatement('PRAGMA foreign_keys = ON');
      // 上次生成或执行任务到一半时进程被杀，状态就停在那里了。
      await (update(messages)
            ..where((t) => t.status.equalsValue(MessageStatus.streaming)))
          .write(const MessagesCompanion(status: Value(MessageStatus.stopped)));
      await (update(agentRuns)..where((t) => t.outcome.isNull())).write(
        const AgentRunsCompanion(outcome: Value(AgentOutcome.interrupted)),
      );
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

  Stream<String?> watchSetting(String key) => _setting(key).watchSingleOrNull();

  Future<String?> readSetting(String key) => _setting(key).getSingleOrNull();

  Selectable<String> _setting(String key) => (select(
    appSettings,
  )..where((t) => t.key.equals(key))).map((row) => row.value);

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
                    // 工具结果是写给模型看的，界面上不显示。
                    t.role.equalsValue(MessageRole.tool).not() &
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

  /// 删除会话，它的消息和手机任务随外键连带删除。返回消息里的图片和任务截图的文件名，
  /// 文件由调用方删。
  Future<List<String>> deleteConversation(int id) => transaction(() async {
    final screenshots = select(agentSteps).join([
      innerJoin(agentRuns, agentRuns.id.equalsExp(agentSteps.runId)),
      innerJoin(messages, messages.id.equalsExp(agentRuns.messageId)),
    ])..where(messages.conversationId.equals(id));
    final images = [
      for (final m in await messagesOf(id)) ...m.images,
      for (final row in await screenshots.get())
        ?row.readTable(agentSteps).screenshot,
    ];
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

  /// 存下要求调用工具的回复，并给每个调用插一条等待结果的消息，返回这些消息。
  /// 放在一个事务里：接口要求每个工具调用后面都有结果，不能只存下一半。
  Future<List<Message>> saveToolCalls(Message reply) => transaction(() async {
    await saveMessage(reply);
    return [
      for (final call in reply.toolCalls)
        await addMessage(
          MessagesCompanion.insert(
            conversationId: reply.conversationId,
            role: MessageRole.tool,
            status: MessageStatus.streaming,
            toolCallId: Value(call.id),
          ),
        ),
    ];
  });

  Future<int> startRun(int messageId, String goal, String record) =>
      into(agentRuns).insert(
        AgentRunsCompanion.insert(
          messageId: messageId,
          goal: goal,
          record: Value(record),
        ),
      );

  Future<void> saveRecord(int id, String record) =>
      (update(agentRuns)..where((t) => t.id.equals(id))).write(
        AgentRunsCompanion(record: Value(record)),
      );

  /// 消息 [messageId] 所在的会话里，上一次手机任务。
  Future<AgentRun?> previousRun(int messageId) async {
    final message = await (select(
      messages,
    )..where((t) => t.id.equals(messageId))).getSingle();
    final query =
        select(agentRuns).join([
            innerJoin(messages, messages.id.equalsExp(agentRuns.messageId)),
          ])
          ..where(
            messages.conversationId.equals(message.conversationId) &
                messages.id.isSmallerThanValue(messageId),
          )
          ..orderBy([OrderingTerm.desc(agentRuns.id)])
          ..limit(1);
    return query.map((row) => row.readTable(agentRuns)).getSingleOrNull();
  }

  Future<void> finishRun(int id, AgentOutcome outcome, String summary) =>
      (update(agentRuns)..where((t) => t.id.equals(id))).write(
        AgentRunsCompanion(
          outcome: Value(outcome),
          summary: Value(summary),
          endedAt: Value(DateTime.now()),
        ),
      );

  Future<void> addStep(AgentStepsCompanion step) =>
      into(agentSteps).insert(step);

  Future<void> updateStep(int runId, int number, AgentStepsCompanion changes) =>
      (update(agentSteps)
            ..where((t) => t.runId.equals(runId) & t.number.equals(number)))
          .write(changes);

  Stream<AgentRun?> watchRun(int messageId) => (select(
    agentRuns,
  )..where((t) => t.messageId.equals(messageId))).watchSingleOrNull();

  Stream<List<AgentStep>> watchSteps(int runId) =>
      (select(agentSteps)
            ..where((t) => t.runId.equals(runId))
            ..orderBy([(t) => OrderingTerm(expression: t.number)]))
          .watch();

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
