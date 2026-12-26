import 'package:flutter_test/flutter_test.dart';
import 'package:robobean/core/agent/screen_formatter.dart';
import 'package:robobean/core/platform/automation_api.g.dart';

import 'support/fake_host.dart';

void main() {
  test('formats a single window with roles, states and nesting', () {
    const settings = 'com.android.settings';
    final text = formatObservation(
      screen(
        1,
        packageName: settings,
        windows: [
          WindowSummary(packageName: settings, title: '显示和亮度', active: true),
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
    const permission = 'com.android.permissioncontroller';
    final text = formatObservation(
      screen(
        1,
        packageName: permission,
        windows: [
          WindowSummary(packageName: permission, title: '权限请求', active: true),
          WindowSummary(packageName: 'tv.danmaku.bili', active: false),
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
    final text = formatObservation(screen(1, [], locked: true));
    expect(text, startsWith('app: com.example\n（手机处于锁屏状态）\n'));
  });

  test('says so when nothing was read', () {
    final text = formatObservation(screen(1, []));
    expect(text, startsWith('app: com.example\n（没有读到任何元素。'));
  });

  test('滚动区域没显示完时标出来', () {
    final text = formatObservation(
      screen(1, [
        element(1, 'scroll', canScrollForward: true, canScrollBackward: true),
        element(2, 'scroll'),
      ]),
    );

    expect(text, contains('[1] 滚动区域 前面还有 后面还有\n[2] 滚动区域\n'));
  });
}
