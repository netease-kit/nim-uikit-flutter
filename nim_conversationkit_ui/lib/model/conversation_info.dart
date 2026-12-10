// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:convert';

import 'package:netease_common_ui/extension.dart';
import 'package:intl/intl.dart';
import 'package:nim_chatkit/chatkit_utils.dart';
import 'package:nim_chatkit/manager/ai_robot_manager.dart';
import 'package:nim_chatkit/manager/ai_user_manager.dart';
import 'package:nim_core_v2/nim_core.dart';

class ConversationInfo {
  static final DateFormat _hourMinuteFormat = DateFormat('HH:mm');
  static final Map<String, DateFormat> _dateFormatCache = {};

  static DateFormat _dateFormatFor(String pattern) {
    return _dateFormatCache.putIfAbsent(pattern, () => DateFormat(pattern));
  }

  NIMConversation conversation;
  String? _targetId;
  bool haveBeenAit = false;
  String? _nickName;

  ///是否在线，只有P2P 有效
  bool isOnline = false;

  ConversationInfo(this.conversation) {
    _targetId = ChatKitUtils.getConversationTargetId(
      this.conversation.conversationId,
    );
  }

  String get targetId {
    return _targetId!;
  }

  setNickName(String? nick) {
    this._nickName = nick;
  }

  String getName() {
    String name = this._nickName ?? '';
    if (name.isEmpty) {
      name = conversation.name ?? '';
    }
    if (name.isEmpty) {
      name = this.targetId;
    }
    return name;
  }

  String? getAvatar() {
    if (conversation.avatar?.isNotEmpty != true &&
        AIUserManager.instance.isAIUser(targetId)) {
      return AIUserManager.instance.getAIUserById(targetId)?.avatar;
    }
    return conversation.avatar;
  }

  bool isStickTop() {
    return this.conversation.stickTop;
  }

  bool isMute() {
    return this.conversation.mute;
  }

  ///是否是机器人
  bool isRobot() {
    return AIRobotManager.instance.isRobot(targetId);
  }

  NIMLastMessage? getLastMessage() {
    return conversation.lastMessage;
  }

  int? _formatTimeCreateTime;
  String? _formatTimeCurrentPattern;
  String? _formatTimeOtherPattern;
  int? _formatTimeDayKey;
  String? _formatTimeValue;

  String getFormatTime({
    String? currentYearDateFormat,
    String? otherYearDateFormat,
  }) {
    final createTime = conversation.lastMessage?.messageRefer?.createTime;
    if (createTime == null) {
      return '';
    }
    final now = DateTime.now();
    final dayKey = now.year * 10000 + now.month * 100 + now.day;
    if (_formatTimeValue != null &&
        _formatTimeCreateTime == createTime &&
        _formatTimeCurrentPattern == currentYearDateFormat &&
        _formatTimeOtherPattern == otherYearDateFormat &&
        _formatTimeDayKey == dayKey) {
      return _formatTimeValue!;
    }

    String value;
    if (currentYearDateFormat == null || otherYearDateFormat == null) {
      value = createTime.formatDateTime();
    } else {
      final dateTime = DateTime.fromMillisecondsSinceEpoch(createTime);
      if (dateTime.year == now.year &&
          dateTime.month == now.month &&
          dateTime.day == now.day) {
        value = _hourMinuteFormat.format(dateTime);
      } else {
        final format = dateTime.year == now.year
            ? currentYearDateFormat
            : otherYearDateFormat;
        value = _dateFormatFor(format).format(dateTime);
      }
    }
    _formatTimeCreateTime = createTime;
    _formatTimeCurrentPattern = currentYearDateFormat;
    _formatTimeOtherPattern = otherYearDateFormat;
    _formatTimeDayKey = dayKey;
    _formatTimeValue = value;
    return value;
  }

  String? _lastCustomSummaryRaw;
  Map<String, dynamic>? _lastCustomSummaryMap;
  bool _hasLastCustomSummaryCache = false;

  /// 解析自定义消息的附件（仅在附件字符串变化时解析一次）。
  Map<String, dynamic>? getLastCustomMessageMap() {
    final raw = getLastMessage()?.attachment?.raw;
    if (raw == null || raw.isEmpty) {
      return null;
    }
    if (_hasLastCustomSummaryCache && _lastCustomSummaryRaw == raw) {
      return _lastCustomSummaryMap;
    }
    Map<String, dynamic>? decoded;
    try {
      final value = jsonDecode(raw);
      if (value is Map<String, dynamic>) {
        decoded = value;
      }
    } catch (_) {
      // 非标准 JSON 附件，按无自定义摘要处理。
    }
    _lastCustomSummaryRaw = raw;
    _lastCustomSummaryMap = decoded;
    _hasLastCustomSummaryCache = true;
    return decoded;
  }

  NIMMessageAttachment? getLastAttachment() {
    return this.conversation.lastMessage?.attachment;
  }

  String getConversationId() {
    return conversation.conversationId;
  }

  NIMConversationType getConversationType() {
    return conversation.type;
  }

  int getUnreadCount() {
    return conversation.unreadCount ?? 0;
  }

  bool isSame(ConversationInfo info) {
    return this.getConversationId() == info.getConversationId();
  }

  @override
  String toString() {
    return 'conversation:${conversation.toJson()}';
  }
}
