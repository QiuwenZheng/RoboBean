import 'package:pigeon/pigeon.dart';

// 修改后用这条命令重新生成：dart run pigeon --input pigeons/automation_api.dart
@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/core/platform/automation_api.g.dart',
    kotlinOut: 'android/app/src/main/kotlin/io/github/qiuwenzheng/robobean/bridge/AutomationApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'io.github.qiuwenzheng.robobean.bridge',
    ),
    dartPackageName: 'robobean',
  ),
)
class ServiceStatus {
  ServiceStatus({
    required this.enabled,
    required this.connected,
    required this.ignoringBatteryOptimizations,
    required this.notificationsAllowed,
    required this.contactsAllowed,
    required this.autoRestoreGranted,
  });

  /// 服务在系统设置里已开启。
  bool enabled;

  /// 服务实例已绑定，可以使用。
  bool connected;
  bool ignoringBatteryOptimizations;
  bool notificationsAllowed;
  bool contactsAllowed;

  /// 用户已用 adb 授予 WRITE_SECURE_SETTINGS，被系统清理后 App 能自己重新开启无障碍。
  bool autoRestoreGranted;
}

class WindowSummary {
  WindowSummary({required this.packageName, this.title, required this.active});

  String packageName;
  String? title;
  bool active;
}

/// 一个精简后的无障碍节点。编号从 1 开始，只在它所属的那次观察内有效。
class UiElement {
  UiElement({
    required this.id,
    required this.parentId,
    required this.windowIndex,
    required this.role,
    this.text,
    this.description,
    this.hint,
    this.viewId,
    required this.clickable,
    required this.longClickable,
    required this.scrollable,
    required this.canScrollForward,
    required this.canScrollBackward,
    required this.editable,
    required this.checkable,
    required this.checked,
    required this.enabled,
    required this.focused,
    required this.selected,
    required this.password,
    this.rangeCurrent,
    this.rangeMin,
    this.rangeMax,
  });

  int id;

  /// 最近一个被输出的祖先节点的编号；没有时为 -1。
  int parentId;

  /// 在 [Observation.windows] 里的位置。
  int windowIndex;

  /// 取值之一：button、switch、checkbox、radio、edit、slider、image、item、scroll、text。
  String role;
  String? text;
  String? description;
  String? hint;
  String? viewId;
  bool clickable;
  bool longClickable;
  bool scrollable;

  /// 还能往后（下）滚、往前（上）滚。false 不等于到头了：有的控件不报告。
  bool canScrollForward;
  bool canScrollBackward;
  bool editable;
  bool checkable;
  bool checked;
  bool enabled;
  bool focused;
  bool selected;
  bool password;
  double? rangeCurrent;
  double? rangeMin;
  double? rangeMax;
}

class Observation {
  Observation({
    required this.observationId,
    required this.packageName,
    required this.windows,
    required this.elements,
    required this.locked,
    this.sensitiveApp,
  });

  int observationId;

  /// 当前活动窗口的包名。
  String packageName;

  /// 最上层的窗口排在最前面。
  List<WindowSummary> windows;
  List<UiElement> elements;

  /// 手机处于锁屏状态（KeyguardManager.isKeyguardLocked）。这时 Agent 必须停下，不能尝试解锁。
  bool locked;

  /// 屏幕上有密码管理类应用时是它的名字，这时不读任何元素，也不能截图和操作（设计文档 9.4）。
  String? sensitiveApp;
}

enum ActionType { tap, longPress, setText, imeEnter, scroll, back, home }

enum ScrollDirection { up, down, left, right }

class ActionRequest {
  ActionRequest({
    required this.type,
    this.observationId,
    this.elementId,
    this.text,
    this.direction,
    this.gesture = false,
  });

  ActionType type;
  int? observationId;
  int? elementId;
  String? text;
  ScrollDirection? direction;

  /// 点击、长按直接用手势，不先试控件动作：有的控件返回成功却没有效果（设计文档 16.21）。
  bool gesture;
}

class ActionResult {
  ActionResult({required this.success, required this.method, this.error});

  bool success;

  /// 实际执行方式：node、gesture、global 或 none。
  String method;
  String? error;
}

class AppInfo {
  AppInfo({required this.packageName, required this.label});

  String packageName;
  String label;
}

/// 一张截图，可交互元素和图片上画了框和编号（设计文档 5.3）。
class Screenshot {
  Screenshot({required this.png, required this.width, required this.height});

  /// 原尺寸 PNG（无损）。客户端不缩放也不有损压缩：服务商会按模型自己的规则处理图片，
  /// 客户端再缩一遍等于缩两次，JPEG 还会让小字和编号变糊。
  Uint8List png;

  /// 图片尺寸，就是屏幕分辨率，单位是像素。
  int width;
  int height;
}

@HostApi()
abstract class AutomationHostApi {
  ServiceStatus getStatus();

  void openAccessibilitySettings();

  /// 打开本 App 的系统应用信息页，可以在那里允许受限设置。
  void openAppDetailsSettings();

  /// 打开允许后台运行的页面：荣耀是"应用启动管理"，其他手机是应用信息页。
  void openBackgroundSettings();

  /// 打开系统里本 App 的通知设置。
  void openNotificationSettings();

  void requestIgnoreBatteryOptimizations();

  @async
  Observation observe();

  @async
  ActionResult perform(ActionRequest request);

  /// 在 [quietMs] 内没有相关无障碍事件时完成。
  /// 如果先超过了 [timeoutMs]，返回 false。
  @async
  bool waitForIdle(int quietMs, int timeoutMs);

  /// 截全屏原尺寸。[markOffset] 不为 null 时按最近一次观察给可交互元素和图片画框，
  /// 标上元素编号加 [markOffset]（给模型看）；为 null 时是干净的画面（给用户看）。
  @async
  Screenshot screenshot(int? markOffset);

  List<AppInfo> listLaunchableApps();

  bool launchApp(String packageName);

  void startForegroundRun();

  void stopForegroundRun();

  /// 显示悬浮状态条；已经显示时只更新文字。无障碍服务没连着时不显示。
  void showOverlay(String text);

  void hideOverlay();

  /// 在屏幕上弹出一块面板等用户回应，期间收起状态条；[hideOverlay] 会关掉它。
  /// 用户可以先去操作手机，点按钮后返回他填的回答，没填就是空字符串。[timeoutMs] 内没回应时关掉面板，返回 null。
  /// [takeOver] 为 true 时是请用户亲自操作，没有输入框：免得有人把密码填进来，发给模型。
  @async
  String? prompt(String text, bool takeOver, int timeoutMs);

  /// 通过 `adb shell am start ... --es script "..."` 传入的脚本（仅限 debug 包）。
  /// 没有时返回 null。
  String? takePendingDebugScript();

  /// 用系统闹钟 Intent 设一个闹钟，不经过界面操作。没有应用能处理时返回 false。
  bool setAlarm(int hour, int minute, String? label);

  /// 打开一个系统设置页，[action] 是它的 Intent action（设计文档 5.6）。打不开时返回 false。
  bool openSettings(String action);

  /// 打开日历的新建日程页面并预填内容；保存还要在界面上点。打不开时返回 false。
  bool insertCalendarEvent(
    String title,
    int beginMillis,
    int endMillis,
    String? location,
    String? description,
  );

  /// 打开短信的编辑页面并预填内容；发送还要在界面上点。打不开时返回 false。
  bool composeSms(String number, String text);

  /// 名字里包含 [name] 的联系人，每项是"姓名 号码"。没有通讯录权限时返回 null。
  List<String>? searchContacts(String name);

  void requestContactsPermission();

  /// 当前安装的版本号，例如 0.1.0。
  String appVersion();

  /// 用下载好的安装包更新本 App，装好后进程会被新版本替换。系统要求确认时会弹出安装界面。
  @async
  void installApk(String path);
}

@FlutterApi()
abstract class AutomationEventsApi {
  /// 无障碍服务连上或断开了。
  void onServiceStateChanged();

  void onStopRequested();

  /// App 运行期间收到了调试脚本，用 [AutomationHostApi.takePendingDebugScript] 取出。
  void onDebugScriptReady();
}
