import 'package:robobean/core/agent/risk.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('花钱的最后一步', () {
    for (final label in [
      '支付',
      '确认付款',
      '确定转账',
      '确认并支付',
      '立即支付 ¥25.00',
      '¥25.00 立即支付',
      '合计：¥1,025.00 提交订单',
      '去支付',
      '免密支付',
      '开通免密支付',
      '同意协议并开通',
      '开通自动续费',
      '同意并开启自动扣款',
      '同意并授权扣款',
      '¥15 开通连续包月',
      '塞钱进红包',
      '买入',
      r'Pay $9.99',
      'Confirm and pay',
      'Place your order',
    ]) {
      expect(ownerReason(label), 'payment', reason: label);
    }
  });

  test('入口、挑选商品和不花钱的操作不算', () {
    for (final label in [
      '',
      '支付宝',
      '支付设置',
      '自动续费',
      '关闭自动续费',
      '取消连续包月',
      '授权管理',
      '购买记录',
      '立即购买',
      'Buy now',
      '加入购物车',
      '去结算',
      '确定',
      '发送',
      '删除',
      '安装',
    ]) {
      expect(ownerReason(label), isNull, reason: label);
    }
  });

  test('按钮只写着"确定"时，看这一页是不是在扣款', () {
    for (final page in [
      '付款金额\n¥25.00\n确定',
      '确认转账\n收款人 小王\n确定',
      '同意《自动续费服务协议》\n可随时取消自动续费\n确定',
      '连续包月，每月 15 元\n确定',
      '测试视频会员\n连续包月\n¥15.00，到期自动续费，可随时取消\n确定',
      '收银台\n本次扣款\n¥25.00\n确定\n取消',
    ]) {
      expect(ownerReason('确定', page: page), 'payment', reason: page);
      expect(ownerReason('取消', page: page), isNull, reason: page);
    }
    for (final page in [
      '确定要关闭自动续费吗？\n到期前每月 15 元\n确定',
      '是否取消支付\n确定',
      '支付设置\n自动续费\n确定',
      '删除这条日程？\n确定',
    ]) {
      expect(ownerReason('确定', page: page), isNull, reason: page);
    }
  });

  test('无法恢复的操作和系统权限', () {
    for (final label in ['注销账号', '确认注销', '永久删除', '清空回收站', 'Factory reset']) {
      expect(ownerReason(label), 'irreversible', reason: label);
    }
    expect(ownerReason('删除'), isNull);
    expect(
      ownerReason('确定', page: '注销账户后，所有资料将被永久删除且无法恢复\n确定'),
      'irreversible',
    );
    // 设置页上只是有"注销账号"这个入口。
    expect(ownerReason('确定', page: '修改昵称\n注销账号\n确定'), isNull);
    const package = 'com.android.permissioncontroller';
    for (final label in ['允许', '始终允许', '仅在使用中允许', 'While using the app']) {
      expect(ownerReason(label, package: package), 'permission', reason: label);
      expect(ownerReason(label), isNull, reason: label);
    }
    for (final label in ['不允许', '禁止', "Don't allow"]) {
      expect(ownerReason(label, package: package), isNull, reason: label);
    }
  });

  test('用户明说不要做的事', () {
    for (final (request, label) in [
      ('给我自己写一条短信"测试"，填好就停在编辑页面，不要发送', '使用卡 1 发送 68 / 1'),
      ('只填写不发送', '发送'),
      ('先不要发送，等我看完再说', '发送'),
      ('写好评论但先别发', '发布'),
      ('帮我填表，不要直接提交', '确认提交'),
      ('看看有哪些重复照片，不要删除任何照片', '删除'),
      ('改一下标题，不要保存', '保存'),
      ('Reply to him, 先别发出去', 'Send'),
      ('帮我给小赵写短信，明天 9:30 见，不要发送', '发送'),
      ('给小赵写一条消息，内容是：明天见，只填写不发送', '发送'),
      ('不要发送', '发送火花表情'),
      ('给小王写一条短信，内容是：“明天见”。不要发送。', '发送'),
      ('给小王写一条短信，内容是：明天见，先不要发送', '发送'),
      // 也可能是要告诉小李的话。分不清就先不发，用户说一句"发吧"就行。
      ('给小李回复：文件有问题，先不要发', '发送'),
      ('Draft a text to Sam. Do not send.', 'Send'),
      ("Write a comment but don't post it yet", 'Post'),
      ('Fill in the form without submitting', 'Submit'),
    ]) {
      expect(
        bannedButtons([request])?.hasMatch(label),
        isTrue,
        reason: request,
      );
    }
    expect(bannedButtons(['不要发送'])!.hasMatch('发送记录'), isFalse);
    expect(bannedButtons(['不要发送'])!.hasMatch('删除'), isFalse);
  });

  test('丢掉没保存内容的按钮，和用户允许丢掉的说法', () {
    for (final label in [
      '放弃更改',
      '丢弃',
      '舍弃草稿',
      '不保存',
      'Discard',
      'Discard changes',
    ]) {
      expect(discardButton.hasMatch(label), isTrue, reason: label);
    }
    for (final label in ['放弃', '放弃付款', '不保存浏览记录', '保存', '取消']) {
      expect(discardButton.hasMatch(label), isFalse, reason: label);
    }
    for (final said in [
      '放弃更改',
      '打开测试甲，放弃修改',
      '直接丢弃',
      '不保存',
      'discard changes',
    ]) {
      expect(mayDiscard([said]), isTrue, reason: said);
    }
    for (final said in [
      '不要丢弃我的草稿',
      '不要把我写的内容丢掉',
      '草稿别丢了',
      "don't discard it",
    ]) {
      expect(mayDiscard([said]), isFalse, reason: said);
    }
    for (final said in ['核对备注', '刚才是不是放弃更改了？', '告诉他：放弃更改', '放弃付款']) {
      expect(mayDiscard([said]), isNull, reason: said);
    }
    expect(mayDiscard(['不要的草稿直接丢弃']), isNot(isFalse));
    // 以最后一次说的为准。
    expect(mayDiscard(['放弃更改', '等等，不要丢弃我的草稿', '继续']), isFalse);
    expect(mayDiscard(['不要丢弃我的草稿', '放弃更改吧']), isTrue);
  });

  test('转告的内容、只管一部分的说法不算', () {
    for (final request in [
      '给张三发消息说明天见',
      '告诉张三不要发送那个文件',
      '告诉他先别发',
      '给小李回复：不要删除原来的照片',
      '给小李回复：先不要删',
      '跟小李说先别发货',
      '给妈妈发"不要保存"',
      '把草稿箱里没发送的邮件发出去',
      '删掉重复的照片，不要删除收藏的',
      '看看要不要删除',
      "Tell him don't send",
    ]) {
      expect(bannedButtons([request]), isNull, reason: request);
    }
  });

  test('接着做时沿用之前的限制，用户改口说要发才放开', () {
    const draft = '给小赵写明天见，只填写不发送';
    for (final next in [
      '继续',
      '不用等了，把剩下的也填好',
      '先别发给别人',
      '再填一下发票抬头',
      '发送了吗？',
      '发送了吗',
      '已经发了',
      '发出去了没有',
      '看看发送记录',
      '发送按钮在哪',
      '给小赵发的是什么',
      '发给谁了',
      '给小李回复：行，发吧',
      '可以发吗',
      '等我看完再发',
      '发送失败了怎么办',
      'Did you send it?',
    ]) {
      expect(
        bannedButtons([draft, next])!.hasMatch('发送'),
        isTrue,
        reason: next,
      );
    }
    for (final next in [
      '好，发吧',
      '发',
      '可以发送了',
      '没问题就发吧',
      '那就发出去',
      '把它发了吧',
      '把刚才写的发给他',
      '发给小赵',
      '再给小王发一条',
      '帮我发一下',
      '全部提交',
      '把“明天见”发给他',
      'OK, send it',
      'yes send it now',
    ]) {
      expect(bannedButtons([draft, next]), isNull, reason: next);
    }
  });
}
