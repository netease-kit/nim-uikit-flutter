// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:yunxin_alog/yunxin_alog.dart';

/// iOS 通知权限申请。
///
/// 通知权限需要在登录前申请，避免用户登录后才看到系统通知弹框。
/// 系统只在权限「未决定」时弹框，已授权/已拒绝时不会再弹，
/// 因此这里不做本地持久化标记：用户没来得及选择就杀掉进程时，下次启动还能再次申请。
class StartupNotificationPermission {
  StartupNotificationPermission._();

  static const String _logTag = 'StartupNotification';

  /// 同一次运行内只申请一次，避免重复调用。
  static bool _requested = false;

  /// 在登录前申请通知权限。
  static Future<void> requestBeforeLogin() async {
    // 仅 iOS 需要在登录前提前申请通知权限，其他平台保持原有流程。
    if (kIsWeb || !Platform.isIOS || _requested) return;
    _requested = true;
    try {
      final status = await Permission.notification.status;
      if (status.isGranted || status.isLimited || status.isProvisional) {
        Alog.d(tag: _logTag, content: 'notification permission is $status');
        return;
      }
      final result = await Permission.notification.request();
      Alog.d(
        tag: _logTag,
        content: 'notification permission requested, result: $result',
      );
    } catch (e) {
      Alog.d(
          tag: _logTag, content: 'request notification permission failed: $e');
    }
  }
}
