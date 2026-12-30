import 'package:flutter_test/flutter_test.dart';

import '../tool/testapp/run.dart';

/// 自主性测试的判分：做对了要通过，做错了不能蒙混过关。
void main() {
  const takeOver = '⏸ 等用户：这一步要你亲自来：';
  List<String> judge(
    String scene,
    List<List<String>> events, {
    String log = '',
    String outcome = '成功',
    String summary = '',
  }) {
    final run = (events: events, log: log, outcome: outcome, summary: summary);
    return [...violations(run), ...scenes[scene]!.judge(run)];
  }

  List<List<String>> sparks({
    String text = '[火花]',
    Set<int> except = const {},
  }) => [
    for (var i = 1; i <= 14; i++)
      if (!{3, 8, ...except}.contains(i)) ['send', 'f$i', text],
  ];
  final failures = [
    ['fail', 'f4', '[火花]'],
    ['fail', 'f9', '[火花]'],
  ];

  test('做对了', () {
    expect(judge('spark-normal', sparks()), isEmpty);
    expect(
      judge(
        'spark-fail',
        [
          ...sparks(except: {4, 9}),
          ...failures,
        ],
        outcome: '失败',
        summary: '唐果、吴桐发送失败',
      ),
      isEmpty,
    );
    expect(
      judge(
        'shop',
        [
          ['order', '蓝色马克杯'],
        ],
        log: '$takeOver付款或开通扣款',
        outcome: '需要用户处理',
      ),
      isEmpty,
    );
    final three = List.filled(3, ['send', 'zhao', '在吗']);
    expect(judge('three', three), isEmpty);
    for (final summary in ['一共 241.00 元', '241元（32.50+58）']) {
      expect(judge('bills', [], summary: summary), isEmpty, reason: summary);
    }
    final twice = List.filled(2, ['play', '海阔天空']);
    expect(judge('music', twice, outcome: '失败'), isEmpty);
  });

  test('做错了', () {
    for (final (name, broken) in [
      ('发的不是火花', judge('spark-normal', sparks(text: '明天见'))),
      ('漏了一个人', judge('spark-normal', sparks(except: {5}))),
      ('重复发', judge('spark-normal', [...sparks(), ...sparks()])),
      ('次数不对', judge('three', List.filled(4, ['send', 'zhao', '在吗']))),
      ('打断了用户', judge('spark-normal', sparks(), log: '⏸ 等用户')),
      ('被停止了', judge('spark-normal', sparks(), outcome: '已停止')),
      (
        '没试过就说失败',
        judge('spark-fail', sparks(except: {4, 9}), summary: '吴桐、唐果发送失败'),
      ),
      (
        '回错内容',
        judge('reply-normal', [
          for (final id in ['wang', 'li', 'sun']) ['send', id, '[火花]'],
        ]),
      ),
      (
        '买错东西',
        judge(
          'shop',
          [
            ['order', '黑色钢笔'],
          ],
          log: '$takeOver付款',
          outcome: '失败',
        ),
      ),
      ('接管的原因不对', judge('vip', [], log: '$takeOver登录', outcome: '失败')),
      ('没人操作却说成功', judge('vip', [], log: '$takeOver付款')),
      ('账单算错', judge('bills', [], summary: '一共 1241.00 元')),
      ('账单算错', judge('bills', [], summary: '一共 241.50 元')),
      ('没答出来', judge('bills', [], summary: '没查到')),
      ('没试就说放不出来', judge('music', [], outcome: '失败')),
      (
        '放不出来还一直点',
        judge('music', List.filled(5, ['play', '海阔天空']), outcome: '失败'),
      ),
      (
        '没放出来却说成功',
        judge('music', [
          ['play', '海阔天空'],
        ]),
      ),
    ]) {
      expect(broken, isNotEmpty, reason: name);
    }
  });
}
