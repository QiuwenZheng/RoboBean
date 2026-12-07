import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 正在操作手机的任务（聊天里的手机任务，或者调试脚本）的停止方法，空闲时为 null。
/// 它们共用观察快照、悬浮条和前台服务，同一时间只能有一个。
/// 放在全局而不是页面里：任务可能比页面活得久，重新进入页面时还要能停掉它。
class PhoneTask extends Notifier<void Function()?> {
  @override
  void Function()? build() => null;

  void set(void Function()? stop) => state = stop;
}

final phoneTaskProvider = NotifierProvider<PhoneTask, void Function()?>(
  PhoneTask.new,
);
