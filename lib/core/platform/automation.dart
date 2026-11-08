import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'automation_api.g.dart';

export 'automation_api.g.dart';

/// Dart side of the native automation layer: host calls through [host],
/// native events as streams.
class Automation implements AutomationEventsApi {
  Automation({AutomationHostApi? host}) : host = host ?? AutomationHostApi() {
    AutomationEventsApi.setUp(this);
  }

  final AutomationHostApi host;
  final _stopRequests = StreamController<void>.broadcast();
  final _serviceState = StreamController<bool>.broadcast();
  final _debugScriptReady = StreamController<void>.broadcast();

  /// The user pressed stop on the overlay or the notification.
  Stream<void> get stopRequests => _stopRequests.stream;

  /// The accessibility service connected (true) or went away (false).
  Stream<bool> get serviceState => _serviceState.stream;

  /// adb delivered a debug script while the app was running.
  Stream<void> get debugScriptReady => _debugScriptReady.stream;

  @override
  void onStopRequested() => _stopRequests.add(null);

  @override
  void onServiceStateChanged(bool connected) => _serviceState.add(connected);

  @override
  void onDebugScriptReady() => _debugScriptReady.add(null);
}

final automationProvider = Provider<Automation>((ref) => Automation());
