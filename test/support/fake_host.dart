import 'dart:math';
import 'dart:typed_data';

import 'package:robobean/core/platform/automation.dart';

/// 不连手机的假原生层：默认一切成功，个别方法可以替换行为，并记录调用了哪些方法。
class FakeHost extends AutomationHostApi {
  Future<bool> Function()? onWaitForIdle;
  Future<void> Function()? onStopForegroundRun;
  void Function(ActionRequest request)? onPerform;
  Future<Screenshot> Function()? onScreenshot;
  final calls = <String>[];

  /// 无障碍服务是否连着。
  var connected = true;

  /// observe() 依次返回的屏幕，用完后一直返回最后一个；为空时返回空屏幕。
  final screens = <Observation>[];
  var _observed = 0;

  final performed = <ActionRequest>[];
  final launched = <String>[];
  final apps = <AppInfo>[];

  /// 系统能力调用的简述，例如 `setAlarm 7:0`。
  final systemCalls = <String>[];

  @override
  Future<ServiceStatus> getStatus() async => ServiceStatus(
    enabled: connected,
    connected: connected,
    ignoringBatteryOptimizations: true,
    notificationsAllowed: true,
    contactsAllowed: false,
    autoRestoreGranted: false,
    restoredThisLaunch: false,
  );

  @override
  Future<void> startForegroundRun(String title) async =>
      calls.add('startForegroundRun');

  @override
  Future<void> stopForegroundRun() async {
    calls.add('stopForegroundRun');
    await onStopForegroundRun?.call();
  }

  @override
  Future<void> showOverlay(String text) async {}

  /// 弹给用户看的文字，以及用户的回应：默认一律同意（或者点继续）。
  final prompted = <String>[];
  Future<String?> Function()? onPrompt;

  @override
  Future<String?> prompt(String text, bool question) {
    prompted.add(text);
    return onPrompt?.call() ?? Future.value('');
  }

  @override
  Future<bool> composeSms(String number, String text) async {
    systemCalls.add('composeSms $number $text');
    return true;
  }

  @override
  Future<List<String>?> searchContacts(String name) async => null;

  @override
  Future<String> appVersion() async => '0.1.0';

  @override
  Future<void> installApk(String path) async =>
      systemCalls.add('installApk $path');

  @override
  Future<void> hideOverlay() async => calls.add('hideOverlay');

  @override
  Future<bool> launchApp(String packageName) async {
    launched.add(packageName);
    return true;
  }

  @override
  Future<List<AppInfo>> listLaunchableApps() async => apps;

  @override
  Future<bool> waitForIdle(int quietMs, int timeoutMs) =>
      onWaitForIdle?.call() ?? Future.value(true);

  @override
  Future<Observation> observe() async {
    calls.add('observe');
    if (screens.isEmpty) return screen(1, []);
    return screens[min(_observed++, screens.length - 1)];
  }

  @override
  Future<Screenshot> screenshot(bool marks) {
    calls.add(marks ? 'screenshot' : 'clean screenshot');
    return onScreenshot?.call() ??
        Future.value(
          Screenshot(
            png: Uint8List(1),
            width: 1080,
            height: 2400,
            observationId: 1,
          ),
        );
  }

  @override
  Future<ActionResult> perform(ActionRequest request) async {
    calls.add('perform');
    performed.add(request);
    onPerform?.call(request);
    return ActionResult(success: true, method: 'node');
  }

  @override
  Future<bool> setAlarm(int hour, int minute, String? label) async {
    systemCalls.add('setAlarm $hour:$minute');
    return true;
  }

  @override
  Future<bool> openSettings(String page) async {
    systemCalls.add('openSettings $page');
    return true;
  }

  @override
  Future<bool> insertCalendarEvent(
    String title,
    int beginMillis,
    int endMillis,
    String? location,
    String? description,
  ) async {
    systemCalls.add('insertCalendarEvent $title $beginMillis $endMillis');
    return true;
  }
}

Observation screen(
  int observationId,
  List<UiElement> elements, {
  String packageName = 'com.example',
  bool locked = false,
  String? sensitiveApp,
}) => Observation(
  observationId: observationId,
  packageName: packageName,
  screenWidth: 1080,
  screenHeight: 2400,
  windows: [WindowSummary(index: 0, packageName: packageName, active: true)],
  elements: elements,
  timestampMs: 0,
  locked: locked,
  sensitiveApp: sensitiveApp,
);

/// 一个可点击、带文字的元素。
UiElement button(int id, String text) => UiElement(
  id: id,
  parentId: -1,
  windowIndex: 0,
  role: 'button',
  text: text,
  className: 'android.widget.Button',
  clickable: true,
  longClickable: false,
  scrollable: false,
  editable: false,
  checkable: false,
  checked: false,
  enabled: true,
  focused: false,
  selected: false,
  password: false,
  left: 0,
  top: 0,
  right: 100,
  bottom: 50,
);
