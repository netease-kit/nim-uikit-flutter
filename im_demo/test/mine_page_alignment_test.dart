// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:im_demo/src/mine/mine_page.dart';
import 'package:netease_common_ui/duo/duo_shell_controller.dart';
import 'package:nim_chatkit/service_locator.dart';
import 'package:nim_chatkit/services/login/im_login_service.dart';
import 'package:nim_core_v2/nim_core.dart';

const Size _windowSize = Size(430, 900);
const double _duoRightSafeArea = 90;

/// Duo 折叠单屏的窗口尺寸与右侧工具栏宽度（与首页壳层保持一致）。
const Size _duoFoldedWindowSize = Size(466, 678);
const double _duoToolbarWidth = 76;
final double _duoFoldedContentWidth =
    _duoFoldedWindowSize.width - _duoToolbarWidth;

/// “我的”页依赖登录信息，测试里提供一个空的登录服务。
class _FakeLoginService extends IMLoginService {
  @override
  Future<NIMResult<void>> loginIM(
    String accountId,
    String token, {
    NIMLoginOption? option,
  }) async {
    return NIMResult.success();
  }

  @override
  Future<void> syncUserInfo(String account) async {}

  @override
  Future<NIMResult<void>> logoutIM() async {
    return NIMResult.success();
  }

  @override
  Future<NIMUserInfo?> getUserInfo() async => userInfo;
}

/// 只挑出右侧箭头，过滤掉列表行前面的分类图标。
List<Rect> _arrowRects(WidgetTester tester) {
  final Finder finder = find.byWidgetPredicate((Widget widget) {
    if (widget is! SvgPicture) return false;
    final BytesLoader loader = widget.bytesLoader;
    return loader is SvgAssetLoader &&
        loader.assetName.contains('ic_right_arrow');
  });
  final int count = tester.widgetList<SvgPicture>(finder).length;
  return List<Rect>.generate(
    count,
    (int index) => tester.getRect(finder.at(index)),
  );
}

Future<void> _pumpMinePage(
  WidgetTester tester, {
  required bool duoEnabled,
  required bool duoDual,
  required double rightSafeArea,
  Size windowSize = _windowSize,
  double? contentWidth,
}) async {
  tester.view.physicalSize = windowSize;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(right: rightSafeArea);
  addTearDown(tester.view.reset);

  if (!getIt.isRegistered<IMLoginService>()) {
    getIt.registerSingleton<IMLoginService>(_FakeLoginService());
    addTearDown(() => getIt.unregister<IMLoginService>());
  }

  final DuoShellController shell = DuoShellController.instance;
  shell
    ..enabled = duoEnabled
    ..dual = duoDual;
  addTearDown(() {
    shell
      ..enabled = false
      ..dual = false;
  });

  // 折叠单屏时首页壳层会把 Tab 内容限制在工具栏左侧，这里用同样宽度的
  // SizedBox 模拟内容区，避免把整窗宽度当成页面宽度。
  final Widget page = contentWidth == null
      ? const MinePage()
      : Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: contentWidth,
            height: windowSize.height,
            child: const MinePage(),
          ),
        );
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Duo 右侧安全区下列表箭头与头像箭头右对齐', (tester) async {
    await _pumpMinePage(
      tester,
      duoEnabled: true,
      duoDual: true,
      rightSafeArea: _duoRightSafeArea,
    );

    // 头像卡片 1 个箭头 + 收藏/关于云信/设置 3 行箭头。
    final List<Rect> arrows = _arrowRects(tester);
    expect(arrows.length, 4);
    for (final Rect arrow in arrows) {
      expect(arrow.right, closeTo(arrows.first.right, 0.01));
    }
    // 头像箭头和列表箭头共用 36 的右侧留白。
    expect(
      arrows.first.right,
      closeTo(_windowSize.width - 36, 0.01),
    );
  });

  testWidgets('非 Duo 设备箭头同样保持对齐', (tester) async {
    await _pumpMinePage(
      tester,
      duoEnabled: false,
      duoDual: false,
      rightSafeArea: 0,
    );

    final List<Rect> arrows = _arrowRects(tester);
    expect(arrows.length, 4);
    for (final Rect arrow in arrows) {
      expect(arrow.right, closeTo(arrows.first.right, 0.01));
    }
  });

  testWidgets('Duo 折叠单屏时箭头贴齐右侧工具栏', (tester) async {
    await _pumpMinePage(
      tester,
      duoEnabled: true,
      duoDual: false,
      rightSafeArea: _duoRightSafeArea,
      windowSize: _duoFoldedWindowSize,
      contentWidth: _duoFoldedContentWidth,
    );

    // 头像卡片 1 个箭头 + 收藏/关于云信/设置 3 行箭头，全部贴齐工具栏左侧。
    final List<Rect> arrows = _arrowRects(tester);
    expect(arrows.length, 4);
    for (final Rect arrow in arrows) {
      expect(arrow.right, closeTo(arrows.first.right, 0.01));
    }
    expect(
      arrows.first.right,
      closeTo(_duoFoldedContentWidth - 16, 0.01),
    );
  });
}
