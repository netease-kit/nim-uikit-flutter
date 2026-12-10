// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netease_common_ui/base/default_language.dart';
import 'package:netease_common_ui/duo/duo_shell_controller.dart';
import 'package:nim_conversationkit_ui/model/conversation_group_ui_model.dart';
import 'package:nim_conversationkit_ui/page/conversation_group_manage_page.dart';
import 'package:nim_conversationkit_ui/view_model/conversation_group_view_model.dart';

const double _windowWidth = 466;
const double _windowHeight = 678;
const double _toolbarWidth = 76;

/// 仅提供新建分组弹窗渲染所需的空分组列表，避免测试触发 SDK 请求。
class _FakeGroupModel extends ChangeNotifier
    implements ConversationGroupViewModel {
  @override
  List<ConversationGroupUiModel> get visibleGroups =>
      const <ConversationGroupUiModel>[];

  @override
  List<ConversationGroupUiModel> get hiddenGroups =>
      const <ConversationGroupUiModel>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('折叠单屏新建分组弹窗内容不被工具栏遮挡，工具栏按钮为取消/确定', (tester) async {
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

    await tester.pumpWidget(
      MaterialApp(home: ConversationGroupManagePage(model: _FakeGroupModel())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('新建分组').first);
    await tester.pumpAndSettle();

    // 弹窗标题应在可见内容区（窗口宽度减去右侧工具栏）内居中。
    final Finder sheetTitle = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('新建分组'),
    );
    expect(sheetTitle, findsOneWidget);
    expect(
      tester.getRect(sheetTitle).center.dx,
      closeTo((_windowWidth - _toolbarWidth) / 2, 0.5),
    );

    // 工具栏上应为“取消/确定”，而不是返回按钮。
    final chrome = DuoShellController.instance.chrome.current;
    expect(chrome, isNotNull);
    final Widget? leading = chrome!.leading;
    expect(leading, isA<Padding>());
    final Widget cancelButton = (leading as Padding).child!;
    expect(cancelButton, isA<TextButton>());
    expect((cancelButton as TextButton).child, isA<Text>());
    expect((cancelButton.child as Text).data, '取消');

    expect(chrome.actions, hasLength(1));
    final Widget action = chrome.actions.first;
    expect(action, isA<TextButton>());
    expect((action as TextButton).child, isA<Text>());
    expect((action.child as Text).data, '确定');

    // 折叠单屏高度较矮，键盘弹起后弹框顶部不能被顶出屏幕，输入框要在键盘上方。
    tester.view.viewInsets = const FakeViewPadding(bottom: 380);
    await tester.pumpAndSettle();
    expect(tester.getRect(sheetTitle).top, greaterThanOrEqualTo(44));
    expect(
      tester.getRect(find.byType(TextField)).bottom,
      lessThanOrEqualTo(_windowHeight - 380),
    );
  });

  testWidgets('非 Duo 单屏 iPhone 保持弹框内的取消/确定布局', (tester) async {
    CommonUIDefaultLanguage.commonDefaultLanguage = languageZh;
    addTearDown(() => CommonUIDefaultLanguage.commonDefaultLanguage = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(_windowWidth, _windowHeight);
    addTearDown(tester.view.reset);
    DuoShellController.instance
      ..enabled = false
      ..dual = false
      ..leftWidth = 0
      ..toolbarWidth = 0;
    addTearDown(() {
      DuoShellController.instance
        ..enabled = false
        ..dual = false
        ..toolbarWidth = 0;
    });

    await tester.pumpWidget(
      MaterialApp(home: ConversationGroupManagePage(model: _FakeGroupModel())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('新建分组').first);
    await tester.pumpAndSettle();

    final Finder sheet = find.byType(BottomSheet);
    final Finder sheetTitle = find.descendant(
      of: sheet,
      matching: find.text('新建分组'),
    );
    expect(sheetTitle, findsOneWidget);
    // 非 Duo 设备按整窗展示，不扣除右侧工具栏。
    expect(
      tester.getRect(sheetTitle).center.dx,
      closeTo(_windowWidth / 2, 0.5),
    );
    expect(
      find.descendant(of: sheet, matching: find.text('取消')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('确定')),
      findsOneWidget,
    );
    expect(DuoShellController.instance.chrome.current, isNull);
  });
}
