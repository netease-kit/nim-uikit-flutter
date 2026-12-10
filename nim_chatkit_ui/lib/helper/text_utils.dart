// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:flutter/cupertino.dart';

Widget getSingleMiddleEllipsisText(String? data, {TextStyle? style}) {
  return LayoutBuilder(
    builder: (context, constrain) {
      String info = data ?? "";
      final TextPainter textPainter = TextPainter(
        text: TextSpan(text: info, style: style),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout(minWidth: 0, maxWidth: double.infinity);
      final textWidth = textPainter.width;
      final exceedWidth = textWidth - constrain.maxWidth;
      if (exceedWidth >= 1) {
        final exceedLength =
            (exceedWidth.toInt() / textWidth * info.length).toInt();
        final index = (info.length - exceedLength) ~/ 2;
        final end = (index + exceedLength + 4).clamp(index, info.length);
        info = "${info.substring(0, index)}...${info.substring(end)}";
      }
      return Text(info, maxLines: 1, style: style);
    },
  );
}
