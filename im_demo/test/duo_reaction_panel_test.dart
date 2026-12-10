// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netease_common_ui/duo/duo_shell_controller.dart';
import 'package:nim_chatkit_ui/l10n/S.dart';
import 'package:nim_chatkit_ui/model/message_reaction.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/reaction/message_reaction_bar.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/reaction/message_reaction_picker.dart';

const double _windowWidth = 951;
const double _windowHeight = 669;
const double _duoLeftWidth = 318;
const double _duoToolbarWidth = 76;

Widget _app(Widget child) {
  return MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const <Locale>[Locale('en'), Locale('zh')],
    home: Scaffold(body: child),
  );
}

void main() {
  final DuoShellController shell = DuoShellController.instance;

  setUp(() {
    shell
      ..enabled = true
      ..dual = true
      ..leftWidth = _duoLeftWidth
      ..toolbarWidth = _duoToolbarWidth;
  });

  tearDown(() {
    shell
      ..enabled = false
      ..dual = false
      ..leftWidth = 0
      ..toolbarWidth = 0;
  });

  testWidgets('Duo 双屏自己消息的快捷回复面板不超出右侧聊天区', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(_windowWidth, _windowHeight);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final state = MessageReactionState(
      loaded: true,
      summaries: <int, MessageReactionSummary>{
        3: MessageReactionSummary(
          index: 3,
          operatorIds: const <String>['other'],
        ),
      },
    );

    await tester.pumpWidget(
      _app(
        Stack(
          children: [
            Positioned(
              left: _duoLeftWidth,
              right: _duoToolbarWidth,
              top: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment.bottomRight,
                child: SizedBox(
                  width: 260,
                  child: MessageReactionBar(
                    state: state,
                    currentAccountId: 'me',
                    emojiBuilder: (context, index, size) =>
                        SizedBox.square(dimension: size),
                    onSelected: (_) {},
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('message-reaction-add')),
    );
    await tester.pumpAndSettle();

    final Finder picker = find.byType(MessageReactionPicker);
    expect(picker, findsOneWidget);
    final Rect pickerRect = tester.getRect(picker);
    const double paneLeft = _duoLeftWidth;
    const double paneRight = _windowWidth - _duoToolbarWidth;

    // 面板必须完整落在右侧聊天区内，不能被 Duo 工具栏遮住。
    expect(pickerRect.left, greaterThanOrEqualTo(paneLeft));
    expect(pickerRect.right, lessThanOrEqualTo(paneRight));
    expect(tester.takeException(), isNull);
  });
}
