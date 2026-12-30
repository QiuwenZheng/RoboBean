import 'user_request.dart';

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
  if (!_generic.hasMatch(text)) return null;
  if (_destroying.hasMatch(page)) return 'irreversible';
  if (_charging.hasMatch(page) && !_closing.hasMatch(page)) return 'payment';
  return null;
}

/// 丢掉没保存内容的按钮。只写"放弃"的不算，可能是"放弃付款"。
final discardButton = RegExp(
  r'^(确认|确定)?(放弃(更改|修改|编辑|草稿|保存|内容)|(舍弃|丢弃)(更改|修改|草稿|内容)?|不保存|discard( \w+)?)$',
  caseSensitive: false,
);

/// 用户让不让丢掉没保存的内容，以最后一次说的为准，没说过是 null。和 [bannedButtons] 一样，
/// 只有整句就是命令才算让，问"刚才是不是放弃更改了"不算。
bool? mayDiscard(Iterable<String> requests) {
  bool? may;
  for (final request in requests) {
    final (:sure, :maybe) = splitRequest(request);
    if (sure.followedBy(maybe).any(_keep.hasMatch)) {
      may = false;
    } else if (sure.any((c) => _isOrder(c, _discardZh, _discardEn))) {
      may = true;
    }
  }
  return may;
}

const _discardZh = '(放弃|舍弃|丢弃|丢掉)(这些|更改|修改|编辑|草稿|内容)*|不保存';
const _discardEn = 'discard( the)?( changes| draft)?';
final _keep = RegExp(
  r"(别|不要(?!的)|不能|不许).{0,8}(放弃|舍弃|丢)|\b(don['’]?t|do not|never) discard",
  caseSensitive: false,
);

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

/// 正在确认扣款，或者正在开通扣款授权。标题和金额常常是两个元素，所以可以隔着换行。
final _charging = RegExp(
  r'(付款|支付|扣款|转账|续费)金额|确认(付款|支付|转账|扣款)'
  r'|(付款|支付|扣款|转账|应付|实付).{0,4}[¥￥]\s*\d'
  r'|(开通|开启|同意|授权|签约).{0,8}(自动续费|自动扣款|免密支付|免密扣款|代扣|连续包[月季年])'
  r'|(自动续费|自动扣款|连续包[月季年]).{0,20}(元|[¥￥])',
  dotAll: true,
);

final _destroying = RegExp(
  r'(注销|永久删除|彻底删除|恢复出厂|抹掉).{0,30}(无法|不能|不可|将被)',
  dotAll: true,
);

/// 问的是"确定要关闭自动续费吗"。"可随时取消自动续费"常写在开通页上，不能算。
final _closing = RegExp(r'(确定|确认|是否)要?.{0,4}(关闭|取消|解除|终止|停止)');

/// 用户明说不要做的事：zh、en 是跟在"不要"后面的说法，buttons 是对应的按钮。
const _bans = [
  (
    zh: '发送|发出|发布|发表|提交|发',
    en: 'send|post|submit|publish',
    buttons: r'(发送|发布|发表|提交)(?!记录|历史|设置|时间|方式|列表|箱|成功|失败|中)|(send|post|publish|submit)\b',
  ),
  (zh: '保存', en: r'sav(e|ing)', buttons: r'保存|save\b'),
  (zh: '删除|删掉|删', en: r'delet(e|ing)', buttons: r'删除|清空|delete\b'),
];

/// 整句就是叫人去做的命令："发吧""可以发送了""把它发出去"。只认这些说法：问"发送了吗"、
/// 说"看看发送记录""等我看完再发"也提到了发送，放开了就可能真的发出去；没认出来，用户再说一遍就行。
bool _isOrder(String clause, String zh, String en) {
  const some = '[^不别没吗谁哪么?？]{1,12}?';
  const lead =
      '(好[的呀啊]?|行|嗯|ok|那|你|就|请|麻烦|帮我|现在|马上|赶紧|开始|直接|确认|全部|都|再|继续|可以|没问题|[把给]$some)\\s*';
  const done = '(可以|就|把$some)\\s*';
  return RegExp(
    '^\\s*($lead)*('
    '(($zh)(吧|出去|过去|上去|掉|它|一下|给[^不别没吗谁哪么了过?？]{1,12}|[\\d一两二三几]+[条次遍])*)+'
    '|$done($zh)(出去|过去|掉)?了吧?'
    r")\s*$|^\s*((ok(ay)?|yes|sure|please|now|just|then|go ahead( and)?|you can)[\s,]+)*"
    '($en)(\\s+(it|them|that|now|to [^?]{1,20}))*\\s*\$',
    caseSensitive: false,
  ).hasMatch(clause);
}

/// 从用户说过的话里找出不能点的按钮，没有就是 null。只认明确、常见的说法：一句话说到"不要发送"
/// "先别保存"就结束。"不要删除收藏的"只管一部分，由模型自己判断。
/// 分不清是指令还是要发送的内容时（见 [splitRequest]），算不要发：停错了，用户说一句"发吧"就行，
/// 发错了收不回来。反过来，只有确定是指令的"发吧"才能放开。
RegExp? bannedButtons(Iterable<String> requests) {
  final banned = <String>{};
  for (final request in requests) {
    final (:sure, :maybe) = splitRequest(request);
    for (final (:zh, :en, :buttons) in _bans) {
      final no = RegExp(
        '^\\s*(.*(填|写|编辑|草稿|好|完))?(请|先|都|千万|暂时|记得|就)*'
        '(不要|不用|不许|别|不)(再|直接|真的|急着|自动|帮我|给我)*'
        '($zh)(出去|任何.*|它|吧|了)*\\s*\$'
        "|\\b(do not|don['’]?t|never|without)\\s+(\\w+\\s+)?($en)(ing|ting)?"
        '(\\s+(it|them|yet|anything))*\\s*\$',
        caseSensitive: false,
      );
      if (sure.followedBy(maybe).any(no.hasMatch)) {
        banned.add(buttons);
      } else if (sure.any((c) => _isOrder(c, zh, en))) {
        banned.remove(buttons);
      }
    }
  }
  if (banned.isEmpty) return null;
  return RegExp('$_buttonPrefix(${banned.join('|')})', caseSensitive: false);
}

/// 双卡手机的短信发送按钮写着"使用卡 1 发送"。
const _buttonPrefix = r'^(确认|确定|立即|直接|使用卡\s*\d\s*)*';

/// 按下去就会发出去的按钮，后面可能跟着字数"68 / 1"。
final sendButton = RegExp(
  '$_buttonPrefix(发送|发布|发表|提交|send|post|publish|submit)'
  r'[\s\d()（）/]*$',
  caseSensitive: false,
);
