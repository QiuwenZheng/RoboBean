// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'RoboBean';

  @override
  String get settings => 'Settings';

  @override
  String get debug => 'Debug';

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get save => 'Save';

  @override
  String get add => 'Add';

  @override
  String get more => 'More';

  @override
  String get followSystem => 'System';

  @override
  String get newChat => 'New chat';

  @override
  String get messageHint => 'Message';

  @override
  String get send => 'Send';

  @override
  String get stop => 'Stop';

  @override
  String sendFailed(String error) {
    return 'Couldn\'t send: $error';
  }

  @override
  String get copy => 'Copy';

  @override
  String get regenerate => 'Regenerate';

  @override
  String get stopped => 'Stopped';

  @override
  String get thinking => 'Thinking…';

  @override
  String get thought => 'Thought';

  @override
  String get addImage => 'Add image';

  @override
  String get modelCannotSeeImages => 'The default model can\'t see images';

  @override
  String get takePhoto => 'Take photo';

  @override
  String get pickFromGallery => 'Choose from gallery';

  @override
  String get addProviderInSettings =>
      'Add a provider and model in Settings first';

  @override
  String get goToSettings => 'Open Settings';

  @override
  String get taskStarting => 'Starting…';

  @override
  String taskSteps(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count steps',
      one: '1 step',
    );
    return '$_temp0';
  }

  @override
  String taskSeconds(int count) {
    return '$count s';
  }

  @override
  String get taskReplay => 'Task replay';

  @override
  String get modelOutput => 'Model reasoning and reply';

  @override
  String get screenText => 'Screen description sent to the model';

  @override
  String taskOutcome(String outcome) {
    String _temp0 = intl.Intl.selectLogic(outcome, {
      'succeeded': 'Done',
      'failed': 'Couldn\'t do it',
      'needsUser': 'Needs you',
      'cancelled': 'Stopped',
      'stepLimit': 'Stopped after too many steps',
      'timeLimit': 'Timed out',
      'interrupted': 'Interrupted',
      'other': 'Error',
    });
    return '$_temp0';
  }

  @override
  String get searchConversations => 'Search titles and messages';

  @override
  String get noConversations => 'No conversations yet';

  @override
  String get noResults => 'No results';

  @override
  String get rename => 'Rename';

  @override
  String deleteConversationTitle(String title) {
    return 'Delete \"$title\"?';
  }

  @override
  String get deleteConversationBody =>
      'Its messages will be deleted too. This can\'t be undone.';

  @override
  String get defaultModel => 'Default model';

  @override
  String get notSelected => 'Not selected';

  @override
  String get addProviderAndModelFirst => 'Add a provider and model first';

  @override
  String get modelProviders => 'Model providers';

  @override
  String get addProvider => 'Add provider';

  @override
  String get noModelsAddProviderFirst => 'No models yet. Add a provider first.';

  @override
  String get phoneControl => 'Phone control';

  @override
  String get phoneControlSetup => 'Setup and permissions';

  @override
  String get phoneControlOff =>
      'Turn on phone control to let AI operate your phone from a chat message.';

  @override
  String get later => 'Later';

  @override
  String get turnOn => 'Turn on';

  @override
  String get phonePrivacy =>
      'While a phone task runs, on-screen text and screenshots are sent to the model provider you configured. The screen is not read outside tasks.\n\nIt carries out what you ask from start to finish, including sending messages and deleting things, without asking again. The last step of a payment, a transfer or turning on password-free payment is left for you to tap. It relies on button text and the AI\'s judgment, so it can miss some. It can read payment and banking apps, but not password managers or authenticators.';

  @override
  String get setupRequired => 'Required';

  @override
  String get setupRecommended => 'Recommended, for more reliable tasks';

  @override
  String get setupOptional => 'Optional';

  @override
  String get accessibilityService => 'Accessibility service';

  @override
  String get accessibilityServiceHint =>
      'Tap RoboBean in the list, then turn on the switch';

  @override
  String get restrictedSettings => 'Is the switch greyed out?';

  @override
  String get restrictedSettingsHint =>
      'Open app info, allow restricted settings from the top-right menu, then come back';

  @override
  String get backgroundActivity => 'Allow background activity';

  @override
  String get backgroundActivityHint =>
      'The system turns the accessibility service off when it cleans up background apps. On Honor phones, turn off automatic management for RoboBean, allow background activity, then lock it in recent apps. Apps can\'t check this setting, so no check mark appears here even when it\'s done';

  @override
  String get batteryOptimization => 'Ignore battery optimization';

  @override
  String get batteryOptimizationHint =>
      'Makes the system less likely to pause a running task';

  @override
  String get notifications => 'Notifications';

  @override
  String get notificationsHint =>
      'Shows a stop button in the notification shade while a task runs';

  @override
  String get contacts => 'Contacts';

  @override
  String get contactsHint =>
      'Looks up numbers by name, as in \"text Mom\". Matching names and numbers are sent to the model';

  @override
  String get autoRestore => 'Restore the accessibility service';

  @override
  String get autoRestoreHint =>
      'Run the command below once on a computer. If the system turns the service off, opening the app turns it back on. Tap to copy';

  @override
  String get appearance => 'Appearance';

  @override
  String get theme => 'Theme';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get language => 'Language';

  @override
  String get provider => 'Provider';

  @override
  String get providerName => 'Name';

  @override
  String get providerNameHint => 'e.g. DeepSeek';

  @override
  String get baseUrlHelper => 'Address of the OpenAI-compatible API';

  @override
  String get nameAndBaseUrlRequired => 'Name and Base URL are required';

  @override
  String get saved => 'Saved';

  @override
  String get models => 'Models';

  @override
  String get addModelsFromProvider => 'Add from provider';

  @override
  String get noModels => 'No models yet';

  @override
  String fetchModelsFailed(String error) {
    return 'Couldn\'t fetch models: $error';
  }

  @override
  String get allModelsAdded =>
      'All of this provider\'s models are already added';

  @override
  String deleteProviderTitle(String name) {
    return 'Delete $name?';
  }

  @override
  String get deleteProviderBody =>
      'Its models and API key will be deleted too.';

  @override
  String get canSeeImages => 'Can see images';

  @override
  String get textOnly => 'Text only';

  @override
  String get removeModel => 'Remove';

  @override
  String get chooseModels => 'Choose models';

  @override
  String get about => 'About';

  @override
  String get checkForUpdates => 'Check for updates';

  @override
  String currentVersion(String version) {
    return 'Current version $version';
  }

  @override
  String newVersion(String version) {
    return 'Version $version is available';
  }

  @override
  String get upToDate => 'You\'re on the latest version';

  @override
  String get updateFailed =>
      'Couldn\'t reach the update server. Check your connection and try again';

  @override
  String get download => 'Download';

  @override
  String get install => 'Install';

  @override
  String get view => 'View';
}
