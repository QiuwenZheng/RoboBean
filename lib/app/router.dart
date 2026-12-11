import 'package:go_router/go_router.dart';

import '../features/chat/chat_page.dart';
import '../features/chat/run_page.dart';
import '../features/debug/debug_page.dart';
import '../features/settings/phone_setup_page.dart';
import '../features/settings/provider_page.dart';
import '../features/settings/settings_page.dart';
import '../features/settings/update_page.dart';

final appRouter = GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const ChatPage(),
      routes: [
        GoRoute(
          path: 'run/:messageId',
          builder: (context, state) =>
              RunPage(int.parse(state.pathParameters['messageId']!)),
        ),
        GoRoute(path: 'debug', builder: (context, state) => const DebugPage()),
        GoRoute(
          path: 'settings',
          builder: (context, state) => const SettingsPage(),
          routes: [
            GoRoute(
              path: 'phone',
              builder: (context, state) => const PhoneSetupPage(),
            ),
            GoRoute(
              path: 'update',
              builder: (context, state) => const UpdatePage(),
            ),
            // id 为 new 时新建。
            GoRoute(
              path: 'provider/:id',
              builder: (context, state) => ProviderPage(
                providerId: int.tryParse(state.pathParameters['id']!),
              ),
            ),
          ],
        ),
      ],
    ),
  ],
);
