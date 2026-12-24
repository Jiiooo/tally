import 'package:expense_tracker/background/background_task.dart';
import 'package:expense_tracker/background/notices.dart';
import 'package:expense_tracker/background/notifier.dart';

class FakeNotifier implements Notifier {
  final shown = <Notice>[];
  var cancelled = 0;
  var asked = 0;
  var opened = 0;

  /// Izin notifikasi di HP.
  bool allowed = true;

  /// Jawaban dialog izin Android 13+.
  bool grant = true;
  NoticeTarget? launch;
  void Function(NoticeTarget)? tap;

  @override
  Future<bool> show(Notice notice) async {
    if (!allowed) return false;
    shown.add(notice);
    return true;
  }

  @override
  Future<bool> enabled() async => allowed;

  @override
  Future<bool> requestPermission() async {
    asked++;
    return allowed = grant;
  }

  @override
  Future<void> cancelAll() async => cancelled++;

  @override
  Future<bool> openAppSettings() async {
    opened++;
    return true;
  }

  var autoStart = 0;

  @override
  Future<bool> openAutoStart() async {
    autoStart++;
    return true;
  }

  @override
  Future<NoticeTarget?> launchTarget() async {
    final target = launch;
    launch = null;
    return target;
  }

  @override
  void onTap(void Function(NoticeTarget target)? handler) => tap = handler;
}

class FakeScheduler implements WorkScheduler {
  final calls = <String>[];
  Object? error;

  bool get scheduled => calls.lastWhere((c) => c != 'run', orElse: () => 'cancel') == 'schedule';

  Future<void> _call(String name) async {
    if (error != null) throw error!;
    calls.add(name);
  }

  @override
  Future<void> schedule() => _call('schedule');

  @override
  Future<void> cancel() => _call('cancel');

  @override
  Future<void> runNow() => _call('run');
}
