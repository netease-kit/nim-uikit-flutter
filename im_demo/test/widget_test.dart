// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:flutter_test/flutter_test.dart';
import 'package:im_demo/main.dart';
import 'package:im_demo/src/home/splash_page.dart';

void main() {
  testWidgets('Demo starts on the splash page', (WidgetTester tester) async {
    await tester.pumpWidget(const MainApp());

    expect(find.byType(SplashPage), findsOneWidget);
  });
}
