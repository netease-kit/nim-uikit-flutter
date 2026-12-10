// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nim_chatkit/service_locator.dart';
import 'package:nim_conversationkit_ui/model/conversation_info.dart';
import 'package:nim_conversationkit_ui/view_model/conversation_view_model.dart';
import 'package:nim_core_v2/nim_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const connectivity = MethodChannel('dev.fluttercommunity.plus/connectivity');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(setupLocator);

  test('deleting a conversation forwards the explicit history preference',
      () async {
    messenger.setMockMethodCallHandler(connectivity, (_) async => ['wifi']);
    addTearDown(() => messenger.setMockMethodCallHandler(connectivity, null));
    final model = _DeleteRecordingModel();
    addTearDown(model.dispose);
    final conversation = ConversationInfo(NIMConversation(
      conversationId: 'conversation-a',
      type: NIMConversationType.p2p,
      name: 'b',
      mute: false,
      stickTop: false,
      createTime: 0,
      updateTime: 0,
    ));

    model.deleteConversation(conversation, clearMessageHistory: false);

    expect(await model.preference.future, isFalse);
  });
}

class _DeleteRecordingModel extends ConversationViewModel {
  _DeleteRecordingModel() : super(null, null);

  final preference = Completer<bool?>();

  @override
  Future<void> queryConversationList() async {}

  @override
  Future<void> doUnreadCallback() async {}

  @override
  void deleteConversationById(String conversationId,
      {bool? clearMessageHistory}) {
    preference.complete(clearMessageHistory);
  }
}
