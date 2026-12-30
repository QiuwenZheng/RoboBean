import 'dart:math';
import 'dart:typed_data';

import 'package:robobean/core/platform/automation.dart';

/// 不连手机的假原生层：默认一切成功，个别方法可以替换行为，并记录调用了哪些方法。
class FakeHost extends AutomationHostApi {
  Future<bool> Function()? onWaitForIdle;
  void Function(ActionRequest request)? onPerform;
  Future<Screenshot> Function()? onScreenshot;

  /// 每次截图时编号加了多少，不画框的是 null。
  final markOffsets = <int?>[];

  /// 调用过哪些方法。
  final calls = <String>[];

  /// 每次记录调用时触发：测试可以在这里点停止，或者抛出异常。
  void Function(String method)? onCall;

  void _record(String method) {
    calls.add(method);
    onCall?.call(method);
  }

  /// 无障碍服务是否连着。
  var connected = true;

  /// observe() 依次返回的屏幕，用完后一直返回最后一个；为空时返回空屏幕。
  final screens = <Observation>[];
  var _observed = 0;

  final performed = <ActionRequest>[];

  /// 这种动作一律做不成。
  ActionType? rejects;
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
  );

  @override
  Future<void> startForegroundRun() async => _record('startForegroundRun');

  @override
  Future<void> stopForegroundRun() async => _record('stopForegroundRun');

  @override
  Future<void> showOverlay(String text) async {}

  /// 弹给用户看的文字，以及用户的回应：默认直接点按钮。
  final prompted = <String>[];
  Future<String?> Function()? onPrompt;

  @override
  Future<String?> prompt(String text, bool takeOver, int timeoutMs) {
    prompted.add(takeOver ? '接管：$text' : text);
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
  Future<void> hideOverlay() async => _record('hideOverlay');

  @override
  Future<bool> launchApp(String packageName) async {
    launched.add(packageName);
    _record('launchApp');
    return true;
  }

  @override
  Future<List<AppInfo>> listLaunchableApps() async {
    _record('listLaunchableApps');
    return apps;
  }

  @override
  Future<bool> waitForIdle(int quietMs, int timeoutMs) =>
      onWaitForIdle?.call() ?? Future.value(true);

  @override
  Future<Observation> observe() async {
    _record('observe');
    if (screens.isEmpty) return screen(1, []);
    return screens[min(_observed++, screens.length - 1)];
  }

  @override
  Future<Screenshot> screenshot(int? markOffset) {
    _record(markOffset != null ? 'screenshot' : 'clean screenshot');
    markOffsets.add(markOffset);
    return onScreenshot?.call() ??
        Future.value(Screenshot(png: Uint8List(1), width: 1080, height: 2400));
  }

  @override
  Future<ActionResult> perform(ActionRequest request) async {
    _record('perform');
    performed.add(request);
    onPerform?.call(request);
    return ActionResult(success: request.type != rejects, method: 'node');
  }

  @override
  Future<bool> setAlarm(int hour, int minute, String? label) async {
    systemCalls.add('setAlarm $hour:$minute');
    return true;
  }

  @override
  Future<bool> openSettings(String action) async {
    systemCalls.add('openSettings $action');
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
  List<WindowSummary>? windows,
  bool locked = false,
  String? sensitiveApp,
}) => Observation(
  observationId: observationId,
  packageName: packageName,
  windows: windows ?? [WindowSummary(packageName: packageName, active: true)],
  elements: elements,
  locked: locked,
  sensitiveApp: sensitiveApp,
);

UiElement element(
  int id,
  String role, {
  int parentId = -1,
  int windowIndex = 0,
  String? text,
  String? description,
  String? hint,
  String? viewId,
  bool clickable = false,
  bool editable = false,
  bool checkable = false,
  bool enabled = true,
  bool focused = false,
  bool password = false,
  bool canScrollForward = false,
  bool canScrollBackward = false,
  double? rangeCurrent,
  double? rangeMin,
  double? rangeMax,
}) => UiElement(
  id: id,
  parentId: parentId,
  windowIndex: windowIndex,
  role: role,
  text: text,
  description: description,
  hint: hint,
  viewId: viewId,
  clickable: clickable,
  longClickable: false,
  scrollable: false,
  canScrollForward: canScrollForward,
  canScrollBackward: canScrollBackward,
  editable: editable,
  checkable: checkable,
  checked: false,
  enabled: enabled,
  focused: focused,
  selected: false,
  password: password,
  rangeCurrent: rangeCurrent,
  rangeMin: rangeMin,
  rangeMax: rangeMax,
);

/// 一个可点击、带文字的元素。
UiElement button(int id, String text) =>
    element(id, 'button', text: text, clickable: true);
