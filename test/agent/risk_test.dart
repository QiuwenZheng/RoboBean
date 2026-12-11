import 'package:robobean/core/agent/risk.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Risk label(String text) => riskOf(label: text, submit: false);

  test('付款按钮', () {
    for (final text in [
      '支付',
      '确认付款',
      '立即支付 ¥25.00',
      '去支付',
      '提交订单',
      'Buy now',
      r'Pay $9.99',
    ]) {
      expect(label(text), Risk.payment, reason: text);
    }
  });

  test('发送、删除、安装按钮', () {
    for (final text in [
      '发送',
      '发送(3)',
      '使用卡 1 发送',
      '使用卡 2 发送 68 / 1',
      '确认删除',
      '删除 2',
      '安装',
      '清空',
      'Send',
      'Delete all',
    ]) {
      expect(label(text), Risk.confirm, reason: text);
    }
  });

  test('只是文字里带这些词的入口不算', () {
    for (final text in [
      '支付宝',
      '支付设置',
      '最近删除',
      '发送记录',
      '购买记录',
      '安装包管理',
      '设置',
      '',
    ]) {
      expect(label(text), Risk.none, reason: text);
    }
  });

  test('按回车：聊天里是发送，搜索框里不是', () {
    Risk enter(String purpose) =>
        riskOf(label: '', submit: true, purpose: purpose);
    expect(enter('把消息发给妈妈'), Risk.confirm);
    expect(enter('Send the message to Mom'), Risk.confirm);
    expect(enter('搜索 Flutter 教程'), Risk.none);
    expect(enter('Search for postcards'), Risk.none);
  });
}
