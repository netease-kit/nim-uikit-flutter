// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nim_chatkit_ui/helper/text_utils.dart';

void main() {
  testWidgets('middle ellipsis tolerates zero available width', (tester) async {
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 0,
          child: getSingleMiddleEllipsisText('long-filename.pdf'),
        ),
      ),
    ));

    expect(tester.takeException(), isNull);
    expect(find.text('...'), findsOneWidget);
  });
}
