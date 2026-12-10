// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:im_demo/src/duo/duo_rail.dart';
import 'package:netease_common_ui/duo/duo_page_chrome.dart';
import 'package:netease_common_ui/duo/duo_shell_controller.dart';
import 'package:nim_chatkit/router/imkit_router_constants.dart';

Widget _host() {
  return MaterialApp(
    home: Scaffold(
      body: DuoRail(
        currentIndex: 0,
        onTabSelected: (_) {},
        items: const <DuoRailItem>[
          DuoRailItem(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'chat',
          ),
        ],
        floating: false,
        showNavigation: false,
      ),
    ),
  );
}

/// 模拟真实 Duo 壳层：工具栏位于 Navigator 之上，本身不在任何一个路由内。
Widget _overlayHost(DuoRail rail) {
  return MaterialApp(
    builder: (BuildContext context, Widget? child) {
      return Stack(
        children: <Widget>[
          Positioned.fill(child: child ?? const SizedBox.shrink()),
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            child: Material(type: MaterialType.transparency, child: rail),
          ),
        ],
      );
    },
    home: const Scaffold(body: SizedBox.expand()),
  );
}

void main() {
  final DuoShellController shell = DuoShellController.instance;

  tearDown(() {
    shell
      ..enabled = false
      ..dual = false;
  });

  testWidgets('二级页面未提供 leading 时工具栏仍展示返回按钮', (tester) async {
    const Object token = 'duo-rail-test-page';
    shell
      ..enabled = true
      ..dual = false;
    shell.detailRouteInstalled(routeKey: 'duo-rail-test');
    shell.chrome.upsert(token, const DuoChromeData(actions: <Widget>[]));
    addTearDown(() {
      shell.chrome.remove(token);
      shell.detailRouteDisposed(routeKey: 'duo-rail-test');
    });

    await tester.pumpWidget(_host());
    await tester.pump();

    // 群设置等页面在展开态注册的 leading 可能为空；折叠单屏仍必须能返回。
    expect(find.byIcon(Icons.arrow_back_ios_rounded), findsOneWidget);
  });

  testWidgets('双屏首层抽屉页面不展示返回按钮', (tester) async {
    const Object token = 'duo-rail-test-first-level';
    shell
      ..enabled = true
      ..dual = true;
    shell.detailRouteInstalled(routeKey: 'duo-rail-test-first-level');
    shell.chrome.upsert(token, const DuoChromeData(actions: <Widget>[]));
    addTearDown(() {
      shell.chrome.remove(token);
      shell.detailRouteDisposed(routeKey: 'duo-rail-test-first-level');
    });

    await tester.pumpWidget(_host());
    await tester.pump();

    expect(find.byIcon(Icons.arrow_back_ios_rounded), findsNothing);
  });

  testWidgets('双屏切换抽屉路由过渡期间不展示返回按钮', (tester) async {
    const Object token = 'duo-rail-replacing';
    shell
      ..enabled = true
      ..dual = true;
    shell.detailRouteInstalled(routeKey: 'duo-rail-old-page');
    shell.chrome.upsert(token, const DuoChromeData(actions: <Widget>[]));
    addTearDown(() {
      shell.chrome.remove(token);
      shell.detailRouteDisposed(routeKey: 'duo-rail-new-page');
      shell.detailRouteDisposed(routeKey: 'duo-rail-old-page');
    });

    // 模拟 pushReplacement：旧路由尚未 dispose、新路由已 install。
    shell.markDetailRouteReplacing();
    shell.detailRouteInstalled(routeKey: 'duo-rail-new-page');

    await tester.pumpWidget(_host());
    await tester.pump();

    // 过渡期间有效层级仍为 1，不能闪出返回按钮。
    expect(shell.detailDepth, 1);
    expect(find.byIcon(Icons.arrow_back_ios_rounded), findsNothing);
  });

  testWidgets('双屏聊天页残留二级抽屉时不展示返回按钮', (tester) async {
    const Object token = 'duo-rail-chat-second-level';
    shell
      ..enabled = true
      ..dual = true;
    // 模拟折叠单屏“我的群聊 -> 群聊”留下的两级抽屉，展开后聊天页在栈顶。
    shell.detailRouteInstalled(routeKey: 'duo-rail-group-page');
    shell.detailRouteInstalled(routeKey: RouterConstants.PATH_CHAT_PAGE);
    shell.chrome.upsert(token, const DuoChromeData(actions: <Widget>[]));
    addTearDown(() {
      shell.chrome.remove(token);
      shell.detailRouteDisposed(routeKey: RouterConstants.PATH_CHAT_PAGE);
      shell.detailRouteDisposed(routeKey: 'duo-rail-group-page');
    });

    await tester.pumpWidget(_host());
    await tester.pump();

    expect(shell.detailDepth, 2);
    expect(find.byIcon(Icons.arrow_back_ios_rounded), findsNothing);
  });

  testWidgets('页面显式 hideBack 时不展示兜底返回按钮', (tester) async {
    const Object token = 'duo-rail-hide-back';
    shell
      ..enabled = true
      ..dual = true;
    shell.detailRouteInstalled(routeKey: 'duo-rail-hide-back-first');
    shell.detailRouteInstalled(routeKey: 'duo-rail-hide-back-second');
    shell.chrome.upsert(
      token,
      const DuoChromeData(
        actions: <Widget>[],
        hideBack: true,
      ),
    );
    addTearDown(() {
      shell.chrome.remove(token);
      shell.detailRouteDisposed(routeKey: 'duo-rail-hide-back-second');
      shell.detailRouteDisposed(routeKey: 'duo-rail-hide-back-first');
    });

    await tester.pumpWidget(_host());
    await tester.pump();

    expect(shell.detailDepth, 2);
    expect(find.byIcon(Icons.arrow_back_ios_rounded), findsNothing);
  });

  testWidgets('双屏首层页面显式注册 leading 时展示返回按钮', (tester) async {
    const Object token = 'duo-rail-test-leading';
    shell
      ..enabled = true
      ..dual = true;
    shell.detailRouteInstalled(routeKey: 'duo-rail-test-leading');
    shell.chrome.upsert(
      token,
      const DuoChromeData(
        leading: Icon(Icons.arrow_back_ios_rounded, size: 26),
      ),
    );
    addTearDown(() {
      shell.chrome.remove(token);
      shell.detailRouteDisposed(routeKey: 'duo-rail-test-leading');
    });

    await tester.pumpWidget(_host());
    await tester.pump();

    // 个人信息页的昵称/性别编辑等子页面需要返回入口。
    expect(find.byIcon(Icons.arrow_back_ios_rounded), findsOneWidget);
  });

  testWidgets('未注册 leading 时默认返回按钮调用首页注入的回调', (tester) async {
    const Object token = 'duo-rail-test-default-back';
    int backCount = 0;
    shell
      ..enabled = true
      ..dual = false
      ..onBack = () => backCount++;
    shell.detailRouteInstalled(routeKey: 'duo-rail-default-back');
    shell.chrome.upsert(token, const DuoChromeData(actions: <Widget>[]));
    addTearDown(() {
      shell
        ..onBack = null
        ..chrome.remove(token)
        ..detailRouteDisposed(routeKey: 'duo-rail-default-back');
    });

    await tester.pumpWidget(
      _overlayHost(
        DuoRail(
          currentIndex: 0,
          onTabSelected: (_) {},
          items: const <DuoRailItem>[],
          floating: false,
          showNavigation: false,
        ),
      ),
    );
    await tester.pump();

    // 工具栏在 Navigator 之上，自身 context 取不到 Navigator；
    // 默认返回必须走首页注入的 onBack，点击才生效。
    await tester.tap(find.byIcon(Icons.arrow_back_ios_rounded));
    expect(backCount, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('工具栏返回/保存按钮使用 45x45 圆形背景', (tester) async {
    const Object token = 'duo-rail-circle';
    int saveCount = 0;
    shell
      ..enabled = true
      ..dual = false;
    shell.detailRouteInstalled(routeKey: 'duo-rail-circle');
    shell.chrome.upsert(
      token,
      DuoChromeData(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_rounded),
          onPressed: () {},
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => saveCount++,
            child: const Text('保存'),
          ),
        ],
      ),
    );
    addTearDown(() {
      shell.chrome.remove(token);
      shell.detailRouteDisposed(routeKey: 'duo-rail-circle');
    });

    await tester.pumpWidget(_host());
    await tester.pump();

    final Finder circles = find.byKey(const ValueKey('duo-rail-chrome-circle'));
    expect(circles, findsNWidgets(2));
    for (int i = 0; i < 2; i++) {
      final Finder circle = circles.at(i);
      expect(tester.getSize(circle), const Size(45, 45));
      final BoxDecoration decoration =
          tester.widget<Container>(circle).decoration! as BoxDecoration;
      expect(decoration.shape, BoxShape.circle);
      expect(decoration.color, Colors.white);
      expect(
        (decoration.border! as Border).top.color,
        const Color(0xFFE5E7EB),
      );
    }

    await tester.tap(find.text('保存'));
    expect(saveCount, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('工具栏文字按钮长文案缩放后不溢出圆形', (tester) async {
    const Object token = 'duo-rail-long-text';
    shell
      ..enabled = true
      ..dual = false;
    shell.detailRouteInstalled(routeKey: 'duo-rail-long-text');
    shell.chrome.upsert(
      token,
      DuoChromeData(
        leading: DuoCountBadge(
          count: 3,
          child: IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {},
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {},
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    addTearDown(() {
      shell.chrome.remove(token);
      shell.detailRouteDisposed(routeKey: 'duo-rail-long-text');
    });

    await tester.pumpWidget(_host());
    await tester.pump();

    expect(find.text('3'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('文字操作外层 Padding 剥离后文字在圆形按钮内居中', (tester) async {
    const Object token = 'duo-rail-centered-text';
    shell
      ..enabled = true
      ..dual = true;
    shell.detailRouteInstalled(routeKey: 'duo-rail-centered-text');
    // 与验证消息页“清空”按钮一致：右侧间距放在 InkWell 外层，
    // 由工具栏剥离后再将文字居中，避免 padding 把文字挤向左侧。
    shell.chrome.upsert(
      token,
      DuoChromeData(
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: InkWell(
              onTap: () {},
              child: Container(
                alignment: Alignment.center,
                child: const Text('清空'),
              ),
            ),
          ),
        ],
      ),
    );
    addTearDown(() {
      shell.chrome.remove(token);
      shell.detailRouteDisposed(routeKey: 'duo-rail-centered-text');
    });

    await tester.pumpWidget(_host());
    await tester.pump();

    final Finder circle = find.byKey(const ValueKey('duo-rail-chrome-circle'));
    final Finder text = find.text('清空');
    expect(circle, findsOneWidget);
    expect(text, findsOneWidget);
    expect(
      tester.getCenter(text).dx,
      moreOrLessEquals(tester.getCenter(circle).dx, epsilon: 0.5),
    );
  });
}
