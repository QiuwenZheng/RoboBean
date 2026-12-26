import '../platform/automation_api.g.dart';

const _roleLabels = {
  'button': '按钮',
  'switch': '开关',
  'checkbox': '复选框',
  'radio': '单选',
  'edit': '输入框',
  'slider': '滑块',
  'image': '图片',
  'item': '可点击项',
  'scroll': '滚动区域',
  'text': '文本',
};

const _maxIndent = 6;

/// 微信这样的应用读不到元素，看得见截图也点不了。告诉模型怎么办，免得它反复截图、返回、滑动。
const _emptyScreen =
    '（没有读到任何元素。可能还在加载，先 wait 一次；还是这样就说明读不到这个应用的界面，'
    '在里面点不了也输入不了。看截图就能回答的任务，看图回答；'
    '要在里面点击或输入的，不要再试，直接 finish 如实告诉用户做不到）';

/// 把一次观察渲染成给模型阅读的精简文本（设计文档 5.2）。元素编号都加上 [offset]。
String formatObservation(Observation observation, {int offset = 0}) {
  final out = StringBuffer('app: ${observation.packageName}\n');
  if (observation.locked) out.writeln('（手机处于锁屏状态）');
  final sensitiveApp = observation.sensitiveApp;
  if (sensitiveApp != null) {
    out.writeln(
      '（屏幕上是「$sensitiveApp」。密码管理类应用机手包豆不读屏，也不能操作。'
      '任务只是打开它就 finish；它是中途弹出来的，或者要在里面操作，就用 hand_over 等用户处理完，不要切走）',
    );
    return out.toString();
  }
  final multiWindow = observation.windows.length > 1;
  final depths = <int, int>{};
  int? currentWindow;

  for (final element in observation.elements) {
    if (element.windowIndex != currentWindow) {
      currentWindow = element.windowIndex;
      final window = observation.windows[element.windowIndex];
      final title = window.title;
      if (multiWindow) {
        final name = title ?? window.packageName;
        out.writeln('== 窗口: $name${window.active ? '（当前）' : ''} ==');
      } else if (title != null) {
        out.writeln('页面: $title');
      }
    }
    final depth = element.parentId < 0
        ? 0
        : (depths[element.parentId] ?? -1) + 1;
    depths[element.id] = depth;
    out.writeln(
      '${'  ' * depth.clamp(0, _maxIndent)}${describeElement(element, offset: offset)}',
    );
  }

  if (observation.elements.isEmpty) out.writeln(_emptyScreen);
  return out.toString();
}

/// 生成一行元素描述，例如 `[3] 开关 "深色模式" 关`。
String describeElement(UiElement element, {int offset = 0}) {
  final role = element.password
      ? '密码框'
      : _roleLabels[element.role] ?? element.role;
  final parts = ['[${element.id + offset}]', role];
  final label = _label(element);
  if (label != null) parts.add(label);
  if (element.editable &&
      element.hint != null &&
      element.hint != element.text) {
    parts.add('提示"${element.hint}"');
  }
  parts.addAll(_states(element));
  if (label == null && element.viewId != null) {
    parts.add('(id: ${element.viewId})');
  }
  return parts.join(' ');
}

String? _label(UiElement element) {
  final text = element.text;
  final description = element.description;
  if (text != null && description != null && description != text) {
    return '"$text"（$description）';
  }
  final value = text ?? description;
  return value == null ? null : '"$value"';
}

List<String> _states(UiElement element) {
  final states = <String>[];
  switch (element.role) {
    case 'switch':
      states.add(element.checked ? '开' : '关');
    case 'checkbox':
      states.add(element.checked ? '已勾选' : '未勾选');
    case 'radio':
      states.add(element.checked ? '已选' : '未选');
  }
  final range = _range(element);
  if (range != null) states.add(range);
  if (element.selected && !element.checkable) states.add('已选中');
  if (element.editable && element.focused) states.add('焦点');
  if (element.scrollable && element.role != 'scroll') states.add('可滚动');
  if (element.canScrollBackward) states.add('前面还有');
  if (element.canScrollForward) states.add('后面还有');
  if (!element.enabled) states.add('不可用');
  return states;
}

String? _range(UiElement element) {
  final current = element.rangeCurrent;
  if (current == null) return null;
  final min = element.rangeMin;
  final max = element.rangeMax;
  if (min != null && max != null && max > min) {
    return '${((current - min) / (max - min) * 100).round()}%';
  }
  return current % 1 == 0
      ? current.toInt().toString()
      : current.toStringAsFixed(1);
}
