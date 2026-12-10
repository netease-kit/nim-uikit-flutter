// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:intl/intl.dart';
import 'package:nim_core_v2/nim_core.dart';

/// 历史消息按日期分组的缓存：列表未变化时复用分组与 DateFormat。
class ChatHistoryGroupCache {
  static final Map<String, DateFormat> _formats = {};

  static DateFormat formatFor(String pattern) {
    return _formats.putIfAbsent(pattern, () => DateFormat(pattern, 'zh'));
  }

  int? _signature;
  Map<String, List<NIMMessage>>? _grouped;

  Map<String, List<NIMMessage>> group(
    List<NIMMessage> messages, {
    required String currentYearPattern,
    required String otherYearPattern,
  }) {
    final now = DateTime.now();
    final signature = Object.hash(
      messages.length,
      messages.isEmpty ? null : messages.first.createTime,
      messages.isEmpty ? null : messages.last.createTime,
      Object.hashAll(messages.map((message) => message.createTime)),
      currentYearPattern,
      otherYearPattern,
      now.year,
    );
    if (_grouped != null && _signature == signature) {
      return _grouped!;
    }

    final currentFormatter = formatFor(currentYearPattern);
    final otherFormatter = formatFor(otherYearPattern);
    final grouped = <String, List<NIMMessage>>{};
    for (final message in messages) {
      final date = DateTime.fromMillisecondsSinceEpoch(
        message.createTime!.toInt(),
      );
      final key = date.year == now.year
          ? currentFormatter.format(date)
          : otherFormatter.format(date);
      grouped.putIfAbsent(key, () => <NIMMessage>[]).add(message);
    }
    _signature = signature;
    _grouped = grouped;
    return grouped;
  }
}
