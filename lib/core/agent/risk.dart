/// 花钱的最后一步：付款、转账、下单，或者开通免密支付、自动扣款，由用户亲自点（设计文档 9.1）。
/// 只认整段文字就是这个操作的按钮，金额不管写在前面还是后面；"支付设置""购买记录"这类入口不算。
bool isPayment(String label) =>
    _payment.hasMatch(label.toLowerCase().replaceAll(_amount, ''));

final _amount = RegExp(r'合计|总计|实付|共|元|[\s¥￥$€£\d.,，:：()（）]');

final _payment = RegExp(
  r'^(确认|确定|同意|协议|并|立即|马上|继续|去|极速|一键|安全|免密|开通)*'
  r'(付款|支付|支付订单|提交订单|确认订单|下单|买单|转账|充值|还款|提现|塞钱进红包|开通|签约|买入|卖出|申购|赎回)$'
  r'|^(confirm|agree|and)*(pay|payment|transfer|placeorder|placeyourorder|checkout)(now)?$',
);
