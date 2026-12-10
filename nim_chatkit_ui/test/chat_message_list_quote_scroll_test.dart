// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nim_chatkit/service_locator.dart';
import 'package:nim_chatkit/services/login/im_login_service.dart';
import 'package:nim_chatkit/services/message/chat_message.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/chat_kit_message_list.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/item/chat_kit_message_item.dart';
import 'package:nim_chatkit_ui/view_model/chat_view_model.dart';
import 'package:nim_core_v2/nim_core.dart';
import 'package:provider/provider.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:visibility_detector/visibility_detector.dart';

NIMMessage _message(String id, int createTime) => NIMMessage(isSelf: false)
  ..conversationId = 'conversation-a'
  ..conversationType = NIMConversationType.p2p
  ..senderId = 'other'
  ..messageClientId = id
  ..messageServerId = id
  ..createTime = createTime
  ..messageType = NIMMessageType.text
  ..text = id;

/// 60 messages, newest first. The newest message replies to the oldest one.
List<ChatMessage> _buildMessages() {
  final messages = List.generate(60, (index) {
    final number = 60 - index;
    return ChatMessage(_message('message-$number', number));
  });
  messages.first.nimMessage.serverExtension = jsonEncode({
    ChatMessage.keyReplyMsgKey: {
      'idClient': 'message-1',
      'idServer': 'message-1',
      'time': 1,
      'from': 'other',
      'to': 'conversation-a',
      'scene': 1,
    },
  });
  return messages;
}

const _channel = MethodChannel('flutter.yunxin.163.com/nim_core');

Map<String, Object> _page(List<ChatMessage> messages) => {
      'code': 0,
      'data': {
        'messages':
            messages.map((message) => message.nimMessage.toJson()).toList(),
      },
    };

Widget _buildChatList(
  ChatViewModel viewModel,
  AutoScrollController scrollController,
) {
  return ChangeNotifierProvider<ChatViewModel>.value(
    value: viewModel,
    child: MaterialApp(
      home: Scaffold(
        body: ChatKitMessageList(
          scrollController: scrollController,
          messageBuilder: ChatKitMessageBuilder()
            ..textMessageBuilder = (message) => SizedBox(
                  height: 100,
                  child: Text('bubble-${message.text}'),
                ),
        ),
      ),
    ),
  );
}

/// Scrolls into history and taps the quick "scroll to bottom" entry.
Future<void> _quickScrollToBottom(
  WidgetTester tester,
  AutoScrollController scrollController,
) async {
  scrollController.jumpTo(scrollController.position.maxScrollExtent);
  await tester.pump();
  await tester.pump();
  // Second scroll event: the first one is consumed by loading older messages,
  // the second one refreshes the quick-entry visibility.
  scrollController.jumpTo(scrollController.position.maxScrollExtent - 1);
  await tester.pump();
  await tester.pump();
  final quickScrollDown = find.byKey(const Key('chat-new-message-entry'));
  expect(quickScrollDown, findsOneWidget);
  await tester.tap(quickScrollDown);
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void _expectInViewport(WidgetTester tester, String text) {
  final finder = find.text(text);
  expect(finder, findsOneWidget);
  final rect = tester.getRect(finder);
  final viewport = tester.getRect(find.byType(CustomScrollView));
  expect(rect.top, lessThan(viewport.bottom));
  expect(rect.bottom, greaterThan(viewport.top));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    setupLocator();
    getIt<IMLoginService>().userInfo = NIMUserInfo(accountId: 'self');
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  testWidgets(
    'quote jump after quick scroll to bottom does not bounce',
    (tester) async {
      final scrollController = AutoScrollController();
      final viewModel = ChatViewModel(
        'conversation-a',
        NIMConversationType.p2p,
        initializeRuntime: false,
        messageListConnectivityChecker: () async => true,
      );
      addTearDown(scrollController.dispose);
      addTearDown(viewModel.dispose);

      final messages = _buildMessages();
      viewModel.messageList = messages;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'getMessageList') {
          return _page(messages);
        }
        if (call.method == 'getMessageListByRefers') {
          return {
            'code': 0,
            'data': {'messages': <Object>[]},
          };
        }
        return {'code': 0, 'data': <String, dynamic>{}};
      });

      await tester.pumpWidget(_buildChatList(viewModel, scrollController));
      await tester.pumpAndSettle();

      await _quickScrollToBottom(tester, scrollController);
      expect(
        scrollController.offset,
        closeTo(scrollController.position.minScrollExtent, 1),
      );

      // The newest message replies to the oldest one, so the jump has to
      // scroll far away from the bottom.
      final replyPreview = find.textContaining('| ');
      expect(replyPreview, findsOneWidget);
      await tester.tap(replyPreview, warnIfMissed: false);
      await tester.pump();

      final offsets = <double>[];
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (!scrollController.hasClients) break;
        offsets.add(scrollController.offset);
      }

      // The list must not be dragged back to the bottom after it started
      // moving towards the quoted message.
      final bottom = scrollController.position.minScrollExtent;
      var bounceBacks = 0;
      var movedAway = false;
      for (final offset in offsets) {
        if ((offset - bottom).abs() > 50) {
          movedAway = true;
        } else if (movedAway) {
          bounceBacks++;
          movedAway = false;
        }
      }
      expect(bounceBacks, 0);

      // The quoted message is displayed and the position is stable.
      _expectInViewport(tester, 'bubble-message-1');
      final settledOffset = scrollController.offset;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(scrollController.offset, closeTo(settledOffset, 0.5));
    },
  );

  testWidgets(
    'quote jump to a message outside the latest page does not bounce',
    (tester) async {
      final scrollController = AutoScrollController();
      final viewModel = ChatViewModel(
        'conversation-a',
        NIMConversationType.p2p,
        initializeRuntime: false,
        messageListConnectivityChecker: () async => true,
      );
      addTearDown(scrollController.dispose);
      addTearDown(viewModel.dispose);

      final messages = _buildMessages();
      viewModel.messageList = messages;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'getMessageList') {
          final arguments = call.arguments as Map?;
          final option = arguments?['option'] as Map?;
          if (option?['anchorMessage'] == null) {
            // After the quick scroll to bottom only the latest page is loaded.
            return _page(messages.take(20).toList());
          }
          // Load both directions around the quoted anchor.
          return _page(
            option?['direction'] == 1
                ? messages
                    .where((message) => message.nimMessage.createTime! > 1)
                    .toList()
                : <ChatMessage>[],
          );
        }
        if (call.method == 'getMessageListByRefers') {
          return _page([messages.last]);
        }
        return {'code': 0, 'data': <String, dynamic>{}};
      });

      await tester.pumpWidget(_buildChatList(viewModel, scrollController));
      await tester.pumpAndSettle();

      await _quickScrollToBottom(tester, scrollController);
      expect(viewModel.messageList.length, 20);

      final replyPreview = find.textContaining('| ');
      expect(replyPreview, findsOneWidget);
      await tester.tap(replyPreview, warnIfMissed: false);
      await tester.pump();

      final offsets = <double>[];
      for (var i = 0; i < 250; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (!scrollController.hasClients) break;
        offsets.add(scrollController.offset);
      }

      // No repeated back-and-forth scrolling while locating the anchor.
      var reversals = 0;
      var lastDirection = 0;
      double? lastMovingOffset;
      for (final offset in offsets) {
        if (lastMovingOffset == null) {
          lastMovingOffset = offset;
          continue;
        }
        final delta = offset - lastMovingOffset;
        if (delta.abs() < 2) continue;
        final direction = delta > 0 ? 1 : -1;
        if (lastDirection != 0 && direction != lastDirection) reversals++;
        lastDirection = direction;
        lastMovingOffset = offset;
      }
      expect(reversals, lessThanOrEqualTo(1));

      expect(viewModel.messageList.length, 60);
      _expectInViewport(tester, 'bubble-message-1');
      // The anchor must be fully released, otherwise later "scroll to bottom"
      // requests would keep being treated as anchor navigation.
      expect(viewModel.findAnchorDate, isNull);
      final settledOffset = scrollController.offset;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(scrollController.offset, closeTo(settledOffset, 0.5));
    },
  );
}
