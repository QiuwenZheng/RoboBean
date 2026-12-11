/// 按目标元素的文字判断风险（设计文档 9.2），和模型自己标的 needs_confirm 互相补充。
/// 只认整段文字就是这个操作的按钮："最近删除""支付设置"这类入口不算。
enum Risk {
  none,

  /// 发送、删除这类难以撤回的操作，用户确认后才执行。
  confirm,

  /// 付款，一律不执行，交给用户。
  payment,
}

final _payment = RegExp(
  r'^(确认|立即|马上|去|极速|免密|一键)?(付款|支付|购买|买单|转账|充值|下单|提交订单|确认订单)'
  r'[\s¥￥\d.,元()（）]*$'
  r'|^(pay|buy|purchase|transfer|place order|check ?out)( now)?[\s$¥€£\d.,]*$',
  caseSensitive: false,
);

/// 双卡手机的短信发送按钮写着"使用卡 1 发送"，后面可能跟着字数"68 / 1"。
final _confirm = RegExp(
  r'^(确认|确定|立即|全部|永久|彻底|直接|使用卡\s*\d\s*)?'
  r'(发送|发布|发表|删除|卸载|安装|清空|注销|抹掉|重置|恢复出厂设置)(全部|所有|短信|评论)?'
  r'[\s\d()（）/]*$'
  r'|^(send|post|publish|delete|uninstall|install|erase|reset)( all| now| sms)?[\s\d()]*$',
  caseSensitive: false,
);

/// 聊天软件里按回车往往就是发送，搜索框里不是，按模型写的目的区分。
final _sending = RegExp(
  r'发送|发给|发布|发消息|回复|评论|\b(send|reply|post|comment)\b',
  caseSensitive: false,
);

Risk riskOf({required String label, required bool submit, String? purpose}) {
  final text = label.trim();
  if (_payment.hasMatch(text)) return Risk.payment;
  if (_confirm.hasMatch(text)) return Risk.confirm;
  if (submit && _sending.hasMatch(purpose ?? '')) return Risk.confirm;
  return Risk.none;
}
