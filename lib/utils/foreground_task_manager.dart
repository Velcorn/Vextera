import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/platform_infos.dart';

enum ForegroundTaskType { livekitCall, fileUpload }

class ForegroundTaskManager {
  static final List<void Function(Object)> _taskCallbacks = [];
  static ForegroundTaskType? _currentTask;

  static const _notificationIcon = NotificationIcon(
    metaDataName: 'xyz.extera.next.NOTIFICATION_ICON',
  );

  static Future<void> _stopFgTaskIfRunning() async {
    if (!PlatformInfos.isAndroid) return;
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.stopService();
    }
  }

  static Future<void> _initTask(BuildContext context) async {
    if (!PlatformInfos.isAndroid) return;
    await ForegroundTaskManager._stopFgTaskIfRunning();
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'notification_channel_id',
        channelName: 'Foreground Notification',
        channelDescription: L10n.of(context).foregroundServiceRunning,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      ),
    );
  }

  static Future<bool> startFileUpload(BuildContext context) async {
    if (_currentTask != null) return false;
    if (!PlatformInfos.isAndroid) return false;
    final l10n = L10n.of(context);

    await _initTask(context);
    await FlutterForegroundTask.startService(
      notificationTitle: l10n.sendingAttachment,
      notificationText: l10n.sendingAttachment,
      notificationIcon: _notificationIcon,
      serviceTypes: [.dataSync],
      notificationButtons: [],
    );
    _currentTask = .fileUpload;
    return true;
  }

  static Future<void> startLivekitCall(
    BuildContext context, {
    required Room? room,
    required void Function() startCallback,
    required void Function(Object) taskDataCallback,
  }) async {
    if (_currentTask != null) return;
    if (!PlatformInfos.isAndroid) return;
    await _initTask(context);
    await FlutterForegroundTask.startService(
      notificationTitle: L10n.of(context).ongoingElementCall,
      notificationText: L10n.of(context).ongoingElementCallDetail(
        room?.getLocalizedDisplayname() ?? "Unnamed Room",
      ),
      notificationIcon: _notificationIcon,
      serviceTypes: [.mediaProjection, .microphone, .camera],
      notificationButtons: [
        NotificationButton(id: 'mute', text: L10n.of(context).muteMic),
        NotificationButton(
          id: 'hangup',
          text: L10n.of(context).hangUp,
          textColor: Colors.red,
        ),
      ],
      callback: startCallback,
    );
    FlutterForegroundTask.addTaskDataCallback(taskDataCallback);
    _taskCallbacks.add(taskDataCallback);
    _currentTask = .livekitCall;
  }

  static Future<void> stopTask({ForegroundTaskType? taskType}) async {
    if (!PlatformInfos.isAndroid) return;
    if (taskType != null && taskType != _currentTask) return;
    try {
      FlutterForegroundTask.setOnLockScreenVisibility(false);
    } catch (_) {}
    await ForegroundTaskManager._stopFgTaskIfRunning();
    for (final callback in _taskCallbacks) {
      FlutterForegroundTask.removeTaskDataCallback(callback);
    }
    _taskCallbacks.clear();
    _currentTask = null;
  }
}
