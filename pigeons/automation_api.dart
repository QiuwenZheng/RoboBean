import 'package:pigeon/pigeon.dart';

// Regenerate with: dart run pigeon --input pigeons/automation_api.dart
@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/core/platform/automation_api.g.dart',
    kotlinOut:
        'android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'io.github.qiuwenzheng.andrent.bridge',
    ),
    dartPackageName: 'andrent',
  ),
)
class ServiceStatus {
  ServiceStatus({
    required this.enabled,
    required this.connected,
    required this.ignoringBatteryOptimizations,
    required this.notificationsAllowed,
  });

  /// The service is switched on in system settings.
  bool enabled;

  /// The service instance is bound and usable.
  bool connected;
  bool ignoringBatteryOptimizations;
  bool notificationsAllowed;
}

class WindowSummary {
  WindowSummary({
    required this.index,
    required this.packageName,
    this.title,
    required this.active,
  });

  int index;
  String packageName;
  String? title;
  bool active;
}

/// One pruned accessibility node. Ids are 1-based and only valid for the
/// observation they came from.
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
    required this.className,
    required this.clickable,
    required this.longClickable,
    required this.scrollable,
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
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  int id;

  /// Id of the nearest emitted ancestor, or -1.
  int parentId;
  int windowIndex;

  /// One of: button, switch, checkbox, radio, edit, slider, image, item,
  /// scroll, text.
  String role;
  String? text;
  String? description;
  String? hint;
  String? viewId;
  String className;
  bool clickable;
  bool longClickable;
  bool scrollable;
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
  int left;
  int top;
  int right;
  int bottom;
}

class Observation {
  Observation({
    required this.observationId,
    required this.packageName,
    required this.screenWidth,
    required this.screenHeight,
    required this.windows,
    required this.elements,
    required this.timestampMs,
  });

  int observationId;

  /// Package of the active window.
  String packageName;
  int screenWidth;
  int screenHeight;

  /// Topmost window first.
  List<WindowSummary> windows;
  List<UiElement> elements;
  int timestampMs;
}

enum ActionType {
  tap,
  longPress,
  setText,
  imeEnter,
  scroll,
  swipe,
  back,
  home,
  recents,
}

enum ScrollDirection { up, down, left, right }

class ActionRequest {
  ActionRequest({
    required this.type,
    this.observationId,
    this.elementId,
    this.x,
    this.y,
    this.x2,
    this.y2,
    this.text,
    this.direction,
    this.durationMs,
  });

  ActionType type;
  int? observationId;
  int? elementId;

  /// Screen pixels.
  double? x;
  double? y;
  double? x2;
  double? y2;
  String? text;
  ScrollDirection? direction;
  int? durationMs;
}

class ActionResult {
  ActionResult({required this.success, required this.method, this.error});

  bool success;

  /// How it was carried out: node, gesture, paste, global or none.
  String method;
  String? error;
}

class AppInfo {
  AppInfo({required this.packageName, required this.label});

  String packageName;
  String label;
}

@HostApi()
abstract class AutomationHostApi {
  ServiceStatus getStatus();

  void openAccessibilitySettings();

  /// Opens this app's system info page, where restricted settings are allowed.
  void openAppDetailsSettings();

  void requestIgnoreBatteryOptimizations();

  @async
  Observation observe();

  @async
  ActionResult perform(ActionRequest request);

  /// Completes once no relevant accessibility event arrived for [quietMs].
  /// Returns false if [timeoutMs] passed first.
  @async
  bool waitForIdle(int quietMs, int timeoutMs);

  List<AppInfo> listLaunchableApps();

  bool launchApp(String packageName);

  void startForegroundRun(String title);

  void stopForegroundRun();

  /// Shows the floating status bar, or updates its text if already shown.
  void showOverlay(String text);

  void hideOverlay();

  /// A script passed with `adb shell am start ... --es script "..."`
  /// (debuggable builds only). Returns null when there is none.
  String? takePendingDebugScript();
}

@FlutterApi()
abstract class AutomationEventsApi {
  void onServiceStateChanged(bool connected);

  void onStopRequested();

  /// A debug script arrived while the app was running; fetch it with
  /// [AutomationHostApi.takePendingDebugScript].
  void onDebugScriptReady();
}
