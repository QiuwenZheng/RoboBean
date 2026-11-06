import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Home screen. Placeholder until the chat client lands in M2.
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
        ],
      ),
      body: const Center(child: Text('聊天界面将在 M2 实现')),
    );
  }
}
