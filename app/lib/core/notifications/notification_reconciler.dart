import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../database/app_database.dart';

final class DesiredNotification {
  const DesiredNotification({
    required this.taskId,
    required this.title,
    required this.body,
    required this.scheduledForUtc,
    required this.triggerReason,
    this.isImmediate = false,
  });

  final String taskId;
  final String title;
  final String body;
  final DateTime scheduledForUtc;
  final String triggerReason;
  final bool isImmediate;

  int get stableNotificationId {
    final digest = sha256
        .convert(utf8.encode('$taskId:${scheduledForUtc.millisecondsSinceEpoch}'))
        .bytes;
    final raw = (digest[0] << 24) |
        (digest[1] << 16) |
        (digest[2] << 8) |
        digest[3];
    // Positive 31-bit integer safe for both Android and iOS notification IDs.
    return (raw & 0x7FFFFFFF) == 0 ? 1 : (raw & 0x7FFFFFFF);
  }

  String get payloadHash => sha256
      .convert(
        utf8.encode(
          '$taskId|$title|$body|${scheduledForUtc.millisecondsSinceEpoch}|$triggerReason',
        ),
      )
      .toString();
}

/// Abstract OS notification gateway so reconciler logic can be exhaustively
/// unit-tested without native Android/iOS plugins.
abstract interface class NotificationGateway {
  Future<void> showImmediate({
    required int id,
    required String title,
    required String body,
    required String taskId,
    String? groupKey,
  });

  Future<void> scheduleZoned({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledForUtc,
    required String taskId,
    required bool useExactAlarms,
    String? groupKey,
  });

  Future<void> cancel(int id);

  Future<void> cancelAll();
}

/// Keeps OS pending notifications strictly synchronized with SQLite desired
/// projections while enforcing iOS's 64-notification hard cap (60-slot buffer).
final class NotificationReconciler {
  const NotificationReconciler({
    required this._db,
    required this._gateway,
    this.iosPendingCap = 60,
  });

  final AppDatabase _db;
  final NotificationGateway _gateway;
  final int iosPendingCap;

  Future<int> reconcile({
    required List<DesiredNotification> desired,
    required DateTime nowUtc,
    required bool isIos,
    required bool useExactAlarms,
    required bool groupSameMinute,
  }) async {
    final immediateItems = desired.where((d) => d.isImmediate).toList();
    final futureItems = desired
        .where((d) => !d.isImmediate && d.scheduledForUtc.isAfter(nowUtc))
        .toList()
      ..sort((a, b) => a.scheduledForUtc.compareTo(b.scheduledForUtc));

    for (final item in immediateItems) {
      await _gateway.showImmediate(
        id: item.stableNotificationId,
        title: item.title,
        body: item.body,
        taskId: item.taskId,
        groupKey: groupSameMinute ? 'donforget_due_group' : null,
      );
    }

    final cappedFuture = isIos && futureItems.length > iosPendingCap
        ? futureItems.sublist(0, iosPendingCap)
        : futureItems;

    final existing = await _db.loadScheduledNotifications();
    final existingById = {for (final e in existing) e.osNotificationId: e};
    final desiredById = {
      for (final d in cappedFuture) d.stableNotificationId: d,
    };

    // Cancel obsolete or changed notifications.
    for (final old in existing) {
      final matching = desiredById[old.osNotificationId];
      if (matching == null || matching.payloadHash != old.payloadHash) {
        await _gateway.cancel(old.osNotificationId);
      }
    }

    // Schedule new or updated future notifications.
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final persisted = <ScheduledNotificationsCompanion>[];
    for (final d in cappedFuture) {
      final id = d.stableNotificationId;
      final existingRow = existingById[id];
      final needsSchedule =
          existingRow == null || existingRow.payloadHash != d.payloadHash;
      if (needsSchedule) {
        await _gateway.scheduleZoned(
          id: id,
          title: d.title,
          body: d.body,
          scheduledForUtc: d.scheduledForUtc,
          taskId: d.taskId,
          useExactAlarms: useExactAlarms,
          groupKey: groupSameMinute
              ? 'slot_${d.scheduledForUtc.millisecondsSinceEpoch ~/ 60000}'
              : null,
        );
      }
      persisted.add(
        ScheduledNotificationsCompanion.insert(
          osNotificationId: Value(id),
          taskId: d.taskId,
          scheduledForUtc: d.scheduledForUtc.millisecondsSinceEpoch,
          triggerReason: d.triggerReason,
          payloadHash: d.payloadHash,
          createdAtUtc: existingRow?.createdAtUtc ?? nowMs,
        ),
      );
    }

    await _db.replaceScheduledNotifications(persisted);
    return persisted.length;
  }
}
