/// 要用户亲自做的事（设计文档 9.1），值是给用户看的说法。
const ownerReasons = {
  'payment': '付款或开通扣款',
  'login': '登录',
  'secret': '输入密码或验证码',
  'permission': '系统权限',
  'irreversible': '无法恢复的操作',
};

/// 点 [label] 是不是要用户亲自来，是的话返回 [ownerReasons] 里的键。[page] 是整屏的文字。
/// 只认整段文字就是这个操作的按钮；"支付设置""自动续费"这类入口不算。
String? ownerReason(String label, {String page = '', String package = ''}) {
  final text = label.toLowerCase().replaceAll(_amount, '');
  if (_payment.hasMatch(text)) return 'payment';
  if (_irreversible.hasMatch(text)) return 'irreversible';
  if (package.contains('permissioncontroller') && _allow.hasMatch(text)) {
    return 'permission';
  }
  // 按钮只写着"确定"时看整页在说什么。关闭续费的确认页也有这些词，那个不用拦。
  if (_generic.hasMatch(text) &&
      _charging.hasMatch(page) &&
      !_closing.hasMatch(page)) {
    return 'payment';
  }
  return null;
}

/// 金额写在按钮文字前面还是后面都行。
final _amount = RegExp(r'合计|总计|实付|共|元|[\s¥￥$€£\d.,，:：()（）]');

const _verbs = '确认|确定|同意|协议|并|立即|马上|继续|去|极速|一键|安全|免密|开通|开启|授权';

final _payment = RegExp(
  '^($_verbs)*'
  r'(付款|支付|支付订单|提交订单|确认订单|下单|买单|转账|充值|还款|提现|塞钱进红包|开通|签约|买入|卖出|申购|赎回)$'
  '|^($_verbs)+'
  r'(自动续费|自动扣款|自动付款|扣款|代扣|连续包[月季年]|包[月季年])$'
  r'|^(confirm|agree|and)*(pay|payment|transfer|placeorder|placeyourorder|checkout)(now)?$',
);

final _irreversible = RegExp(
  r'^(确认|确定|立即)*(注销|注销账号|注销账户|永久删除|彻底删除|清空回收站|恢复出厂设置|清除所有数据|抹掉所有数据)$'
  r'|^(deleteaccount|deletepermanently|deleteforever|eraseall|erasealldata|factoryreset)$',
);

final _allow = RegExp(r'(?<!不)允许$|^(allow|whileusing|onlythistime)');

final _generic = RegExp(r'^(确定|确认|同意|继续|下一步|好|好的|ok|confirm|agree|continue)$');

/// 正在确认扣款，或者正在开通扣款授权。
final _charging = RegExp(
  r'(付款|支付|扣款|转账|续费)金额|确认(付款|支付|转账|扣款)'
  r'|(开通|开启|同意|授权|签约).{0,8}(自动续费|自动扣款|免密支付|免密扣款|代扣|连续包[月季年])'
  r'|(自动续费|自动扣款|连续包[月季年]).{0,20}(元|[¥￥])',
);

/// 问的是"确定要关闭自动续费吗"。"可随时取消自动续费"常写在开通页上，不能算。
final _closing = RegExp(r'(确定|确认|是否)要?.{0,4}(关闭|取消|解除|终止|停止)');

/// 用户明说不要做的事：键是原话里的说法，值是对应的按钮。
const _bans = {
  '发送|发出|发布|发表|提交|发': '发送|发布|发表|提交|send|post|publish|submit',
  '保存': '保存|save',
  '删除|删掉|删': '删除|清空|delete',
};

/// 从用户的原话里找出不能点的按钮，没有就是 null。只认明确、常见的说法：一句话说到"不要发送"
/// "先别保存"就结束。"不要删除收藏的"只管一部分，"告诉张三不要发送"是要转告的内容，都不算，
/// 由模型自己判断。
RegExp? bannedButtons(String request) {
  // 引号里、冒号和"告诉"后面的是要发送的内容。
  final own = request
      .replaceAll(RegExp(r'["“「].*?["”」]'), '')
      .split(RegExp(r'告诉|转告|通知|[跟和给].{1,10}说|[:：]'))
      .first;
  final labels = [
    for (final clause in own.split(RegExp(r'[，。；！、,.;!\n]|但是?')))
      for (final MapEntry(key: verb, value: label) in _bans.entries)
        if (RegExp(
          '^\\s*(.*(填|写|编辑|草稿|好|完))?(请|先|都|千万|暂时|记得|就)*'
          '(不要|不用|不许|别|不)(再|直接|真的|急着|自动|帮我|给我)*'
          '($verb)(出去|任何.*|它|吧|了)*\\s*\$',
        ).hasMatch(clause))
          label,
  ];
  if (labels.isEmpty) return null;
  // 双卡手机的短信发送按钮写着"使用卡 1 发送"，后面可能跟着字数"68 / 1"。
  return RegExp(
    '^(确认|确定|立即|直接|使用卡\\s*\\d\\s*)*(${labels.join('|')})[\\s\\d()（）/]*\$',
    caseSensitive: false,
  );
}
