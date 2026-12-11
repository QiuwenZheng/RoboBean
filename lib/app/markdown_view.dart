import 'package:flutter/widgets.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

/// 显示 Markdown。图片只显示网址，不加载：屏幕上的恶意文字可能诱导模型在回复里写一张图片，
/// 把读到的内容拼在网址里，一显示就发给了别人（设计文档 9.3）。
class MarkdownView extends StatelessWidget {
  const MarkdownView(this.data, {super.key});

  final String data;

  @override
  Widget build(BuildContext context) => GptMarkdown(
    data,
    useDollarSignsForLatex: true,
    imageBuilder: (_, url, _, _) => Text(url),
  );
}
