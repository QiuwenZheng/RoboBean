import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @appName.
  ///
  /// In zh, this message translates to:
  /// **'机手包豆'**
  String get appName;

  /// No description provided for @settings.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get settings;

  /// No description provided for @debug.
  ///
  /// In zh, this message translates to:
  /// **'调试'**
  String get debug;

  /// No description provided for @cancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get delete;

  /// No description provided for @save.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get save;

  /// No description provided for @add.
  ///
  /// In zh, this message translates to:
  /// **'添加'**
  String get add;

  /// No description provided for @more.
  ///
  /// In zh, this message translates to:
  /// **'更多'**
  String get more;

  /// No description provided for @followSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get followSystem;

  /// No description provided for @newChat.
  ///
  /// In zh, this message translates to:
  /// **'新对话'**
  String get newChat;

  /// No description provided for @messageHint.
  ///
  /// In zh, this message translates to:
  /// **'发消息'**
  String get messageHint;

  /// No description provided for @send.
  ///
  /// In zh, this message translates to:
  /// **'发送'**
  String get send;

  /// No description provided for @stop.
  ///
  /// In zh, this message translates to:
  /// **'停止'**
  String get stop;

  /// No description provided for @sendFailed.
  ///
  /// In zh, this message translates to:
  /// **'没发出去：{error}'**
  String sendFailed(String error);

  /// No description provided for @copy.
  ///
  /// In zh, this message translates to:
  /// **'复制'**
  String get copy;

  /// No description provided for @regenerate.
  ///
  /// In zh, this message translates to:
  /// **'重新生成'**
  String get regenerate;

  /// No description provided for @stopped.
  ///
  /// In zh, this message translates to:
  /// **'已停止'**
  String get stopped;

  /// No description provided for @thinking.
  ///
  /// In zh, this message translates to:
  /// **'思考中…'**
  String get thinking;

  /// No description provided for @thought.
  ///
  /// In zh, this message translates to:
  /// **'已思考'**
  String get thought;

  /// No description provided for @addImage.
  ///
  /// In zh, this message translates to:
  /// **'添加图片'**
  String get addImage;

  /// No description provided for @modelCannotSeeImages.
  ///
  /// In zh, this message translates to:
  /// **'默认模型不能看图'**
  String get modelCannotSeeImages;

  /// No description provided for @takePhoto.
  ///
  /// In zh, this message translates to:
  /// **'拍照'**
  String get takePhoto;

  /// No description provided for @pickFromGallery.
  ///
  /// In zh, this message translates to:
  /// **'从相册选'**
  String get pickFromGallery;

  /// No description provided for @addProviderInSettings.
  ///
  /// In zh, this message translates to:
  /// **'先到设置里添加服务商和模型'**
  String get addProviderInSettings;

  /// No description provided for @goToSettings.
  ///
  /// In zh, this message translates to:
  /// **'去设置'**
  String get goToSettings;

  /// No description provided for @taskStarting.
  ///
  /// In zh, this message translates to:
  /// **'准备中…'**
  String get taskStarting;

  /// No description provided for @taskSteps.
  ///
  /// In zh, this message translates to:
  /// **'{count} 步'**
  String taskSteps(int count);

  /// No description provided for @taskSeconds.
  ///
  /// In zh, this message translates to:
  /// **'{count} 秒'**
  String taskSeconds(int count);

  /// No description provided for @taskReplay.
  ///
  /// In zh, this message translates to:
  /// **'任务过程'**
  String get taskReplay;

  /// No description provided for @modelOutput.
  ///
  /// In zh, this message translates to:
  /// **'模型的思考和回复'**
  String get modelOutput;

  /// No description provided for @screenText.
  ///
  /// In zh, this message translates to:
  /// **'发给模型的屏幕描述'**
  String get screenText;

  /// No description provided for @taskOutcome.
  ///
  /// In zh, this message translates to:
  /// **'{outcome, select, succeeded{已完成} failed{没做成} needsUser{需要你处理} cancelled{已停止} stepLimit{步数太多，已停下} timeLimit{超时，已停下} interrupted{已中断} other{出错了}}'**
  String taskOutcome(String outcome);

  /// No description provided for @searchConversations.
  ///
  /// In zh, this message translates to:
  /// **'搜索标题和消息'**
  String get searchConversations;

  /// No description provided for @noConversations.
  ///
  /// In zh, this message translates to:
  /// **'还没有会话'**
  String get noConversations;

  /// No description provided for @noResults.
  ///
  /// In zh, this message translates to:
  /// **'没有找到'**
  String get noResults;

  /// No description provided for @rename.
  ///
  /// In zh, this message translates to:
  /// **'重命名'**
  String get rename;

  /// No description provided for @deleteConversationTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除「{title}」？'**
  String deleteConversationTitle(String title);

  /// No description provided for @deleteConversationBody.
  ///
  /// In zh, this message translates to:
  /// **'会话里的消息会一起删除，不能恢复。'**
  String get deleteConversationBody;

  /// No description provided for @defaultModel.
  ///
  /// In zh, this message translates to:
  /// **'默认模型'**
  String get defaultModel;

  /// No description provided for @notSelected.
  ///
  /// In zh, this message translates to:
  /// **'未选择'**
  String get notSelected;

  /// No description provided for @addProviderAndModelFirst.
  ///
  /// In zh, this message translates to:
  /// **'先添加服务商和模型'**
  String get addProviderAndModelFirst;

  /// No description provided for @modelProviders.
  ///
  /// In zh, this message translates to:
  /// **'模型服务商'**
  String get modelProviders;

  /// No description provided for @addProvider.
  ///
  /// In zh, this message translates to:
  /// **'添加服务商'**
  String get addProvider;

  /// No description provided for @noModelsAddProviderFirst.
  ///
  /// In zh, this message translates to:
  /// **'还没有模型，先添加服务商'**
  String get noModelsAddProviderFirst;

  /// No description provided for @phoneControl.
  ///
  /// In zh, this message translates to:
  /// **'手机操作'**
  String get phoneControl;

  /// No description provided for @phoneControlSetup.
  ///
  /// In zh, this message translates to:
  /// **'开启和权限'**
  String get phoneControlSetup;

  /// No description provided for @phoneControlOff.
  ///
  /// In zh, this message translates to:
  /// **'开启后，在聊天里说一句话就能让 AI 操作手机。'**
  String get phoneControlOff;

  /// No description provided for @later.
  ///
  /// In zh, this message translates to:
  /// **'稍后'**
  String get later;

  /// No description provided for @turnOn.
  ///
  /// In zh, this message translates to:
  /// **'去开启'**
  String get turnOn;

  /// No description provided for @phonePrivacy.
  ///
  /// In zh, this message translates to:
  /// **'执行手机任务时，屏幕上的文字和截图会发送给你配置的模型服务商，任务以外不会读屏。\n\n你交代的事它会直接做完，包括发消息和删除，不再逐次问你。付款、转账、开通免密支付的最后一步留给你亲自点；识别靠按钮上的文字和 AI 的判断，可能漏掉。它能读支付和银行应用里的内容，不读密码管理器和验证器。'**
  String get phonePrivacy;

  /// No description provided for @setupRequired.
  ///
  /// In zh, this message translates to:
  /// **'必须开启'**
  String get setupRequired;

  /// No description provided for @setupRecommended.
  ///
  /// In zh, this message translates to:
  /// **'建议设置，让任务更稳定'**
  String get setupRecommended;

  /// No description provided for @setupOptional.
  ///
  /// In zh, this message translates to:
  /// **'可选'**
  String get setupOptional;

  /// No description provided for @accessibilityService.
  ///
  /// In zh, this message translates to:
  /// **'无障碍服务'**
  String get accessibilityService;

  /// No description provided for @accessibilityServiceHint.
  ///
  /// In zh, this message translates to:
  /// **'在列表里点「机手包豆」，再打开开关'**
  String get accessibilityServiceHint;

  /// No description provided for @restrictedSettings.
  ///
  /// In zh, this message translates to:
  /// **'开关是灰色的？'**
  String get restrictedSettings;

  /// No description provided for @restrictedSettingsHint.
  ///
  /// In zh, this message translates to:
  /// **'到应用详情，在右上角的菜单里允许受限设置，再回来开启'**
  String get restrictedSettingsHint;

  /// No description provided for @backgroundActivity.
  ///
  /// In zh, this message translates to:
  /// **'允许后台运行'**
  String get backgroundActivity;

  /// No description provided for @backgroundActivityHint.
  ///
  /// In zh, this message translates to:
  /// **'系统清理后台时会关掉无障碍服务。荣耀手机：关掉「机手包豆」的自动管理，允许后台活动，再到最近任务里锁定它。系统不让应用查询这一项，设好后这里也不会打勾'**
  String get backgroundActivityHint;

  /// No description provided for @batteryOptimization.
  ///
  /// In zh, this message translates to:
  /// **'忽略电池优化'**
  String get batteryOptimization;

  /// No description provided for @batteryOptimizationHint.
  ///
  /// In zh, this message translates to:
  /// **'减少任务执行到一半被系统暂停的情况'**
  String get batteryOptimizationHint;

  /// No description provided for @notifications.
  ///
  /// In zh, this message translates to:
  /// **'通知'**
  String get notifications;

  /// No description provided for @notificationsHint.
  ///
  /// In zh, this message translates to:
  /// **'任务执行时在通知栏显示停止按钮'**
  String get notificationsHint;

  /// No description provided for @contacts.
  ///
  /// In zh, this message translates to:
  /// **'通讯录'**
  String get contacts;

  /// No description provided for @contactsHint.
  ///
  /// In zh, this message translates to:
  /// **'说「给妈妈发短信」时按名字查号码。查到的姓名和号码会发给模型'**
  String get contactsHint;

  /// No description provided for @autoRestore.
  ///
  /// In zh, this message translates to:
  /// **'自动恢复无障碍服务'**
  String get autoRestore;

  /// No description provided for @autoRestoreHint.
  ///
  /// In zh, this message translates to:
  /// **'在电脑上运行一次下面的命令，服务被系统清理掉后，打开 App 就会自动重新开启。点一下复制'**
  String get autoRestoreHint;

  /// No description provided for @appearance.
  ///
  /// In zh, this message translates to:
  /// **'外观'**
  String get appearance;

  /// No description provided for @theme.
  ///
  /// In zh, this message translates to:
  /// **'主题'**
  String get theme;

  /// No description provided for @themeLight.
  ///
  /// In zh, this message translates to:
  /// **'浅色'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get themeDark;

  /// No description provided for @language.
  ///
  /// In zh, this message translates to:
  /// **'语言'**
  String get language;

  /// No description provided for @provider.
  ///
  /// In zh, this message translates to:
  /// **'服务商'**
  String get provider;

  /// No description provided for @providerName.
  ///
  /// In zh, this message translates to:
  /// **'名称'**
  String get providerName;

  /// No description provided for @providerNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如 DeepSeek'**
  String get providerNameHint;

  /// No description provided for @baseUrlHelper.
  ///
  /// In zh, this message translates to:
  /// **'OpenAI 兼容接口的地址'**
  String get baseUrlHelper;

  /// No description provided for @nameAndBaseUrlRequired.
  ///
  /// In zh, this message translates to:
  /// **'名称和 Base URL 都要填'**
  String get nameAndBaseUrlRequired;

  /// No description provided for @saved.
  ///
  /// In zh, this message translates to:
  /// **'已保存'**
  String get saved;

  /// No description provided for @models.
  ///
  /// In zh, this message translates to:
  /// **'模型'**
  String get models;

  /// No description provided for @addModelsFromProvider.
  ///
  /// In zh, this message translates to:
  /// **'从服务商添加'**
  String get addModelsFromProvider;

  /// No description provided for @noModels.
  ///
  /// In zh, this message translates to:
  /// **'还没有模型'**
  String get noModels;

  /// No description provided for @fetchModelsFailed.
  ///
  /// In zh, this message translates to:
  /// **'获取模型列表失败：{error}'**
  String fetchModelsFailed(String error);

  /// No description provided for @allModelsAdded.
  ///
  /// In zh, this message translates to:
  /// **'服务商的模型都已经加进来了'**
  String get allModelsAdded;

  /// No description provided for @deleteProviderTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除 {name}？'**
  String deleteProviderTitle(String name);

  /// No description provided for @deleteProviderBody.
  ///
  /// In zh, this message translates to:
  /// **'它的模型和 API Key 会一起删除。'**
  String get deleteProviderBody;

  /// No description provided for @canSeeImages.
  ///
  /// In zh, this message translates to:
  /// **'能看图'**
  String get canSeeImages;

  /// No description provided for @textOnly.
  ///
  /// In zh, this message translates to:
  /// **'只支持文字'**
  String get textOnly;

  /// No description provided for @removeModel.
  ///
  /// In zh, this message translates to:
  /// **'移除'**
  String get removeModel;

  /// No description provided for @chooseModels.
  ///
  /// In zh, this message translates to:
  /// **'选择模型'**
  String get chooseModels;

  /// No description provided for @about.
  ///
  /// In zh, this message translates to:
  /// **'关于'**
  String get about;

  /// No description provided for @checkForUpdates.
  ///
  /// In zh, this message translates to:
  /// **'检查更新'**
  String get checkForUpdates;

  /// No description provided for @currentVersion.
  ///
  /// In zh, this message translates to:
  /// **'当前版本 {version}'**
  String currentVersion(String version);

  /// No description provided for @newVersion.
  ///
  /// In zh, this message translates to:
  /// **'有新版本 {version}'**
  String newVersion(String version);

  /// No description provided for @upToDate.
  ///
  /// In zh, this message translates to:
  /// **'已经是最新版本'**
  String get upToDate;

  /// No description provided for @updateFailed.
  ///
  /// In zh, this message translates to:
  /// **'连不上更新服务器，检查网络后再试一次'**
  String get updateFailed;

  /// No description provided for @download.
  ///
  /// In zh, this message translates to:
  /// **'下载'**
  String get download;

  /// No description provided for @install.
  ///
  /// In zh, this message translates to:
  /// **'安装'**
  String get install;

  /// No description provided for @view.
  ///
  /// In zh, this message translates to:
  /// **'查看'**
  String get view;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
