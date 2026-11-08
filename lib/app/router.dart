import 'package:go_router/go_router.dart';

import '../features/chat/chat_page.dart';
import '../features/debug/debug_page.dart';

final appRouter = GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const ChatPage(),
      routes: [
        GoRoute(path: 'debug', builder: (context, state) => const DebugPage()),
      ],
    ),
  ],
);
