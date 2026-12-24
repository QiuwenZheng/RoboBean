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
      '塞钱进红包',
      '买入',
      r'Pay $9.99',
      'Confirm and pay',
      'Place your order',
    ]) {
      expect(isPayment(label), isTrue, reason: label);
    }
  });

  test('入口、挑选商品和不花钱的操作不算', () {
    for (final label in [
      '',
      '支付宝',
      '支付设置',
      '自动续费',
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
      expect(isPayment(label), isFalse, reason: label);
    }
  });
}
