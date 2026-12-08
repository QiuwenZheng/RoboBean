// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get settings => '设置';

  @override
  String get debug => '调试';

  @override
  String get cancel => '取消';

  @override
  String get delete => '删除';

  @override
  String get save => '保存';

  @override
  String get add => '添加';

  @override
  String get more => '更多';

  @override
  String get followSystem => '跟随系统';

  @override
  String get newChat => '新对话';

  @override
  String get messageHint => '发消息';

  @override
  String get send => '发送';

  @override
  String get stop => '停止';

  @override
  String sendFailed(String error) {
    return '没发出去：$error';
  }

  @override
  String get copy => '复制';

  @override
  String get regenerate => '重新生成';

  @override
  String get stopped => '已停止';

  @override
  String get thinking => '思考中…';

  @override
  String get thought => '已思考';

  @override
  String get addImage => '添加图片';

  @override
  String get modelCannotSeeImages => '默认模型不能看图';

  @override
  String get takePhoto => '拍照';

  @override
  String get pickFromGallery => '从相册选';

  @override
  String get addProviderInSettings => '先到设置里添加服务商和模型';

  @override
  String get goToSettings => '去设置';

  @override
  String get taskStarting => '准备中…';

  @override
  String taskSteps(int count) {
    return '$count 步';
  }

  @override
  String taskSeconds(int count) {
    return '$count 秒';
  }

  @override
  String get taskReplay => '任务过程';

  @override
  String get modelOutput => '模型的思考和回复';

  @override
  String get screenText => '发给模型的屏幕描述';

  @override
  String taskOutcome(String outcome) {
    String _temp0 = intl.Intl.selectLogic(outcome, {
      'succeeded': '已完成',
      'failed': '没做成',
      'needsUser': '需要你处理',
      'cancelled': '已停止',
      'stepLimit': '步数太多，已停下',
      'timeLimit': '超时，已停下',
      'interrupted': '已中断',
      'other': '出错了',
    });
    return '$_temp0';
  }

  @override
  String get searchConversations => '搜索标题和消息';

  @override
  String get noConversations => '还没有会话';

  @override
  String get noResults => '没有找到';

  @override
  String get rename => '重命名';

  @override
  String deleteConversationTitle(String title) {
    return '删除「$title」？';
  }

  @override
  String get deleteConversationBody => '会话里的消息会一起删除，不能恢复。';

  @override
  String get defaultModel => '默认模型';

  @override
  String get notSelected => '未选择';

  @override
  String get addProviderAndModelFirst => '先添加服务商和模型';

  @override
  String get modelProviders => '模型服务商';

  @override
  String get addProvider => '添加服务商';

  @override
  String get noModelsAddProviderFirst => '还没有模型，先添加服务商';

  @override
  String get appearance => '外观';

  @override
  String get theme => '主题';

  @override
  String get themeLight => '浅色';

  @override
  String get themeDark => '深色';

  @override
  String get language => '语言';

  @override
  String get provider => '服务商';

  @override
  String get providerName => '名称';

  @override
  String get providerNameHint => '例如 DeepSeek';

  @override
  String get baseUrlHelper => 'OpenAI 兼容接口的地址';

  @override
  String get nameAndBaseUrlRequired => '名称和 Base URL 都要填';

  @override
  String get saved => '已保存';

  @override
  String get models => '模型';

  @override
  String get addModelsFromProvider => '从服务商添加';

  @override
  String get noModels => '还没有模型';

  @override
  String fetchModelsFailed(String error) {
    return '获取模型列表失败：$error';
  }

  @override
  String get allModelsAdded => '服务商的模型都已经加进来了';

  @override
  String deleteProviderTitle(String name) {
    return '删除 $name？';
  }

  @override
  String get deleteProviderBody => '它的模型和 API Key 会一起删除。';

  @override
  String get canSeeImages => '能看图';

  @override
  String get textOnly => '只支持文字';

  @override
  String get removeModel => '移除';

  @override
  String get chooseModels => '选择模型';
}
