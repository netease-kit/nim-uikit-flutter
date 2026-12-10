// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nim_chatkit_ui/view_model/chat_view_model.dart';
import 'package:nim_core_v2/nim_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter.yunxin.163.com/nim_core');

  testWidgets(
    'returning to latest waits for a date fetch before refreshing latest',
    (tester) async {
      final firstDatePage = Completer<Map<String, dynamic>>();
      var datePageCalls = 0;
      var latestPageCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getMessageListEx') {
          datePageCalls++;
          if (datePageCalls == 1) return firstDatePage.future;
          return {
            'code': 0,
            'data': {'messages': <Object>[]},
          };
        }
        if (call.method == 'getMessageList') {
          latestPageCalls++;
          return {
            'code': 0,
            'data': <String, Object>{'messages': <Object>[]},
          };
        }
        return {'code': 0};
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final model = ChatViewModel(
        'conversation-a',
        NIMConversationType.p2p,
        initializeRuntime: false,
        messageListConnectivityChecker: () async => true,
      );
      addTearDown(model.dispose);

      model.loadMessageWithAnchorDate(100);
      await tester.pump();
      expect(model.isLoading, isTrue);

      model.srollToNewMessage(forceRefresh: true);
      firstDatePage.complete({
        'code': 0,
        'data': {'messages': <Object>[]},
      });
      await tester.pumpAndSettle();

      expect(datePageCalls, 2);
      expect(latestPageCalls, 1);
      expect(model.isLoading, isFalse);
    },
  );
}
