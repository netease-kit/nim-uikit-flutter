// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netease_common_ui/base/default_language.dart';
import 'package:netease_common_ui/duo/duo_shell_controller.dart';
import 'package:nim_chatkit_ui/view/history/chat_date_picker_widget.dart';

const double _windowWidth = 466;
const double _windowHeight = 678;
const double _toolbarWidth = 76;

void main() {
  testWidgets('折叠单屏选择聊天日期弹框的完成按钮不被右侧工具栏遮挡', (tester) async {
    CommonUIDefaultLanguage.commonDefaultLanguage = languageZh;
    addTearDown(() => CommonUIDefaultLanguage.commonDefaultLanguage = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(_windowWidth, _windowHeight);
    addTearDown(tester.view.reset);
    DuoShellController.instance
      ..enabled = true
      ..dual = false
      ..leftWidth = 0
      ..toolbarWidth = _toolbarWidth;
    addTearDown(() {
      DuoShellController.instance
        ..enabled = false
        ..dual = false
        ..toolbarWidth = 0;
    });

    await tester.pumpWidget(const MaterialApp(home: DatePickerPage()));
    await tester.pumpAndSettle();

    // 点击顶部吸顶月份，打开“选择聊天日期”底部弹框。
    await tester.tap(find.textContaining('年').first);
    await tester.pumpAndSettle();

    expect(find.text('选择聊天日期'), findsOneWidget);
    final Finder done = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('完成'),
    );
    expect(done, findsOneWidget);
    expect(
      tester.getRect(done).right,
      lessThanOrEqualTo(_windowWidth - _toolbarWidth),
    );

    // 完成按钮可以正常点击并关闭弹框。
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(find.text('选择聊天日期'), findsNothing);
  });
}
