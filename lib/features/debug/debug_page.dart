import 'package:flutter/material.dart';

/// Developer page for M1: accessibility status, UI tree preview and manual agent runs.
class DebugPage extends StatelessWidget {
  const DebugPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('调试')),
      body: const Center(child: Text('M1：无障碍状态、UI 树预览、手动运行任务')),
    );
  }
}
