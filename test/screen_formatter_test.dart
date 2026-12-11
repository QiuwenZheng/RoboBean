import 'package:robobean/core/agent/screen_formatter.dart';
import 'package:robobean/core/platform/automation_api.g.dart';
import 'package:flutter_test/flutter_test.dart';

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
  bool scrollable = false,
  bool editable = false,
  bool checkable = false,
  bool checked = false,
  bool enabled = true,
  bool focused = false,
  bool password = false,
  double? rangeCurrent,
  double? rangeMin,
  double? rangeMax,
}) {
  return UiElement(
    id: id,
    parentId: parentId,
    windowIndex: windowIndex,
    role: role,
    text: text,
    description: description,
    hint: hint,
    viewId: viewId,
    className: 'android.view.View',
    clickable: clickable,
    longClickable: false,
    scrollable: scrollable,
    editable: editable,
    checkable: checkable,
    checked: checked,
    enabled: enabled,
    focused: focused,
    selected: false,
    password: password,
    rangeCurrent: rangeCurrent,
    rangeMin: rangeMin,
    rangeMax: rangeMax,
    left: 0,
    top: 0,
    right: 100,
    bottom: 50,
  );
}

Observation observation(
  List<WindowSummary> windows,
  List<UiElement> elements, {
  bool locked = false,
}) {
  return Observation(
    observationId: 1,
    packageName: windows.first.packageName,
    screenWidth: 1080,
    screenHeight: 2400,
    windows: windows,
    elements: elements,
    timestampMs: 0,
    locked: locked,
  );
}

void main() {
  test('formats a single window with roles, states and nesting', () {
    final text = formatObservation(
      observation(
        [
          WindowSummary(
            index: 0,
            packageName: 'com.android.settings',
            title: '显示和亮度',
            active: true,
          ),
        ],
        [
          element(1, 'button', text: '返回', clickable: true),
          element(2, 'switch', text: '深色模式', clickable: true, checkable: true),
          element(3, 'item', text: '亮度', clickable: true),
          element(
            4,
            'slider',
            parentId: 3,
            rangeCurrent: 45,
            rangeMin: 0,
            rangeMax: 100,
          ),
          element(5, 'edit', hint: '搜索设置', editable: true, focused: true),
          element(6, 'button', viewId: 'more', clickable: true),
        ],
      ),
    );

    expect(text, '''
app: com.android.settings
页面: 显示和亮度
[1] 按钮 "返回"
[2] 开关 "深色模式" 关
[3] 可点击项 "亮度"
  [4] 滑块 45%
[5] 输入框 提示"搜索设置" 焦点
[6] 按钮 (id: more)
''');
  });

  test('marks windows when several are visible', () {
    final text = formatObservation(
      observation(
        [
          WindowSummary(
            index: 0,
            packageName: 'com.android.permissioncontroller',
            title: '权限请求',
            active: true,
          ),
          WindowSummary(
            index: 1,
            packageName: 'tv.danmaku.bili',
            active: false,
          ),
        ],
        [
          element(1, 'button', text: '允许', clickable: true),
          element(2, 'edit', windowIndex: 1, password: true, editable: true),
          element(
            3,
            'item',
            windowIndex: 1,
            text: '首页',
            description: '首页标签',
            clickable: true,
            enabled: false,
          ),
        ],
      ),
    );

    expect(text, '''
app: com.android.permissioncontroller
== 窗口: 权限请求（当前） ==
[1] 按钮 "允许"
== 窗口: tv.danmaku.bili ==
[2] 密码框
[3] 可点击项 "首页"（首页标签） 不可用
''');
  });

  test('锁屏时在开头标出来', () {
    final text = formatObservation(
      observation(
        [
          WindowSummary(
            index: 0,
            packageName: 'com.android.systemui',
            active: true,
          ),
        ],
        [],
        locked: true,
      ),
    );
    expect(text, startsWith('app: com.android.systemui\n（手机处于锁屏状态）\n'));
  });

  test('says so when nothing was read', () {
    final text = formatObservation(
      observation([
        WindowSummary(index: 0, packageName: 'com.example', active: true),
      ], []),
    );
    expect(text, startsWith('app: com.example\n（没有读到任何元素。'));
  });
}
