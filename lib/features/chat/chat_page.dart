import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// 首页。M2 实现聊天客户端之前先显示占位内容。
class ChatPage extends StatelessWidget {
  const ChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Andrent'),
        actions: [
          IconButton(
            tooltip: '调试',
            icon: const Icon(Icons.bug_report_outlined),
            onPressed: () => context.push('/debug'),
          ),
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: const Center(child: Text('聊天界面将在 M2 实现')),
    );
  }
}
