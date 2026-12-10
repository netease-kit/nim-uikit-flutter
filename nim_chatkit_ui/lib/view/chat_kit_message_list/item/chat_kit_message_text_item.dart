// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:netease_common_ui/duo/duo_page_route.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lottie/lottie.dart';
import 'package:netease_common_ui/utils/color_utils.dart';
import 'package:nim_chatkit/message/message_translation.dart';
import 'package:nim_chatkit_ui/chat_kit_client.dart';
import 'package:nim_chatkit_ui/l10n/S.dart';
import 'package:nim_chatkit_ui/view/page/chat_kit_message_detail_text_page.dart';
import 'package:nim_core_v2/nim_core.dart';

import '../../../helper/chat_message_helper.dart';

class ChatKitMessageTextItem extends StatefulWidget {
  final NIMMessage message;

  final ChatUIConfig? chatUIConfig;

  final bool needPadding;

  final int? maxLines;

  final String? keyword;

  final bool checkDetailEnable;

  final MessageTranslationState? translationState;

  final bool isTranslating;

  final VoidCallback? onRetryTranslate;

  final void Function(
    BuildContext context,
    LongPressStartDetails details,
    String translatedText,
  )? onTranslationLongPress;

  final void Function(
    BuildContext context,
    TapUpDetails details,
    String translatedText,
  )? onTranslationSecondaryTap;

  const ChatKitMessageTextItem({
    Key? key,
    required this.message,
    this.chatUIConfig,
    this.needPadding = true,
    this.checkDetailEnable = false,
    this.keyword,
    this.maxLines,
    this.translationState,
    this.isTranslating = false,
    this.onRetryTranslate,
    this.onTranslationLongPress,
    this.onTranslationSecondaryTap,
  }) : super(key: key);

  @override
  State<StatefulWidget> createState() => ChatKitMessageTextState();
}

class ChatKitMessageTextState extends State<ChatKitMessageTextItem> {
  static final RegExp _emojiPattern = RegExp("\\[[^\\[]{1,10}\\]");

  String? _remoteExtensionSource;
  dynamic _remoteExtensionCache;
  bool _hasRemoteExtensionCache = false;

  String? _matchesSource;
  List<RegExpMatch>? _matchesCache;

  String? _spansKey;
  List<InlineSpan>? _spansCache;
  List<GestureRecognizer> _spanRecognizers = <GestureRecognizer>[];

  dynamic _getRemoteExtension() {
    final source = widget.message.serverExtension;
    if (_hasRemoteExtensionCache && _remoteExtensionSource == source) {
      return _remoteExtensionCache;
    }
    dynamic parsed;
    if (source?.isNotEmpty == true &&
        !ChatMessageHelper.isReceivedMessageFromAi(widget.message)) {
      parsed = jsonDecode(source!);
    }
    _remoteExtensionSource = source;
    _remoteExtensionCache = parsed;
    _hasRemoteExtensionCache = true;
    return parsed;
  }

  List<RegExpMatch> _getEmojiMatches(String text) {
    if (_matchesSource == text && _matchesCache != null) {
      return _matchesCache!;
    }
    final matches = _emojiPattern.allMatches(text).toList(growable: false);
    _matchesSource = text;
    _matchesCache = matches;
    return matches;
  }

  @override
  void didUpdateWidget(covariant ChatKitMessageTextItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.message, widget.message)) {
      _hasRemoteExtensionCache = false;
      _matchesSource = null;
      _matchesCache = null;
      _spansCache = null;
      _spansKey = null;
      final oldRecognizers = _spanRecognizers;
      _spanRecognizers = <GestureRecognizer>[];
      _disposeLater(oldRecognizers);
    }
  }

  String _spansKeyFor(String text) {
    return '${widget.message.messageClientId}|${widget.message.isSelf}|'
        '${widget.keyword}|${widget.message.serverExtension}|'
        '${identityHashCode(widget.chatUIConfig)}|${text.length}:${text.hashCode}';
  }

  List<InlineSpan> _getSpans(
    BuildContext context,
    String text,
    dynamic remoteExtension,
  ) {
    final key = _spansKeyFor(text);
    if (_spansCache != null && _spansKey == key) {
      return _spansCache!;
    }
    final spans = _createSpans(context, text, remoteExtension);
    final oldRecognizers = _spanRecognizers;
    _spanRecognizers = _collectRecognizers(spans);
    _disposeLater(oldRecognizers);
    _spansCache = spans;
    _spansKey = key;
    return spans;
  }

  List<InlineSpan> _createSpans(
    BuildContext context,
    String text,
    dynamic remoteExtension,
  ) {
    final matches = _getEmojiMatches(text);
    final spans = <InlineSpan>[];
    int preIndex = 0;
    if (matches.isNotEmpty) {
      for (final match in matches) {
        if (match.start > preIndex) {
          spans.addAll(
            _buildTextSpans(
              context,
              text.substring(preIndex, match.start),
              preIndex,
              end: match.start,
              chatUIConfig: widget.chatUIConfig,
              remoteExtension: remoteExtension,
            ),
          );
        }
        var span = ChatMessageHelper.imageSpan(match.group(0));
        if (span != null) {
          spans.add(span);
        } else if (match.group(0)?.isNotEmpty == true) {
          spans.addAll(
            _buildTextSpans(
              context,
              match.group(0)!,
              0,
              chatUIConfig: widget.chatUIConfig,
              remoteExtension: remoteExtension,
            ),
          );
        }
        preIndex = match.end;
      }
      if (preIndex < text.length) {
        spans.addAll(
          _buildTextSpans(
            context,
            text.substring(preIndex),
            preIndex,
            chatUIConfig: widget.chatUIConfig,
            remoteExtension: remoteExtension,
          ),
        );
      }
    } else {
      spans.addAll(
        _buildTextSpans(
          context,
          text,
          0,
          chatUIConfig: widget.chatUIConfig,
          remoteExtension: remoteExtension,
        ),
      );
    }
    return spans;
  }

  List<GestureRecognizer> _collectRecognizers(List<InlineSpan> spans) {
    final result = <GestureRecognizer>[];
    void walk(InlineSpan span) {
      if (span is! TextSpan) {
        return;
      }
      if (span.recognizer != null) {
        result.add(span.recognizer!);
      }
      final children = span.children;
      if (children != null) {
        for (final child in children) {
          walk(child);
        }
      }
    }

    for (final span in spans) {
      walk(span);
    }
    return result;
  }

  void _disposeLater(List<GestureRecognizer> recognizers) {
    if (recognizers.isEmpty) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final recognizer in recognizers) {
        recognizer.dispose();
      }
    });
  }

  @override
  void dispose() {
    for (final recognizer in _spanRecognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isRobotMessage =
        ChatMessageHelper.isReceivedMessageFromRobot(widget.message);
    final isAiMessage =
        ChatMessageHelper.isReceivedMessageFromAi(widget.message);
    final isSpecialMessage = isAiMessage || isRobotMessage;
    //处理数字人返回的消息
    if (widget.maxLines == null && isSpecialMessage) {
      if (isAiMessage &&
          widget.message.aiConfig?.aiStreamStatus ==
              V2NIMMessageAIStreamStatus
                  .V2NIM_MESSAGE_AI_STREAM_STATUS_PLACEHOLDER) {
        return Container(
          // lottie 动画占位
          padding: widget.needPadding
              ? const EdgeInsets.only(left: 16, top: 12, right: 16, bottom: 12)
              : null,
          child: Lottie.asset(
            'lottie/ani_ai_stream_holder.json',
            package: kPackage,
            width: 24,
            height: 24,
          ),
        );
      }
      final markdownContent = MarkdownBody(
        data: widget.message.text ?? '',
        shrinkWrap: true,
        fitContent: true,
      );
      if (_shouldShowTranslation()) {
        return _buildTextContent(context, markdownContent);
      }
      return Container(
        padding: widget.needPadding
            ? const EdgeInsets.only(left: 16, top: 12, right: 16, bottom: 12)
            : null,
        child: markdownContent,
      );
    }
    final String text = widget.message.text ?? '';
    final remoteExtension = _getRemoteExtension();
    final spans = _getSpans(context, text, remoteExtension);
    Widget textContent = widget.maxLines == null
        ? Text.rich(TextSpan(children: spans))
        : Text.rich(
            TextSpan(children: spans),
            maxLines: widget.maxLines,
            overflow: TextOverflow.ellipsis,
          );
    return _buildTextContent(context, textContent);
  }

  Widget _buildTextContent(BuildContext context, Widget textContent) {
    if (_shouldShowTranslation()) {
      textContent = IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            textContent,
            const SizedBox(height: 10),
            Container(
              height: 1,
              width: double.infinity,
              color: const Color(0x14000000),
            ),
            const SizedBox(height: 8),
            _buildTranslationContent(context),
          ],
        ),
      );
    }
    final content = Container(
      //放到里面
      padding: widget.needPadding
          ? const EdgeInsets.only(left: 16, top: 12, right: 16, bottom: 12)
          : null,
      child: textContent,
    );
    if (widget.checkDetailEnable) {
      return GestureDetector(
        onTap: () {
          Navigator.push(
            context,
            DuoPageRoute(
              builder: (context) {
                return ChatKitMessageDetailTextPage(
                  content: widget.message.text ?? '',
                  chatUIConfig: widget.chatUIConfig,
                );
              },
            ),
          );
        },
        child: content,
      );
    }
    return content;
  }

  bool _shouldShowTranslation() {
    if (widget.maxLines != null) {
      return false;
    }
    return (widget.translationState?.translation != null &&
            widget.translationState?.translation?.hidden != true) ||
        widget.translationState?.failed == true ||
        widget.isTranslating;
  }

  Widget _buildTranslationContent(BuildContext context) {
    if (widget.isTranslating) {
      return _buildTranslationStatus(
        text: S.of(context).messageTranslationTranslating,
        icon: 'images/ic_chat_translate.svg',
      );
    }
    final translation = widget.translationState?.translation;
    if (translation != null && !translation.hidden) {
      return Builder(
        builder: (translationContext) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPressStart: widget.onTranslationLongPress == null
              ? null
              : (details) => widget.onTranslationLongPress!(
                    translationContext,
                    details,
                    translation.text,
                  ),
          onSecondaryTapUp: widget.onTranslationSecondaryTap == null
              ? null
              : (details) => widget.onTranslationSecondaryTap!(
                    translationContext,
                    details,
                    translation.text,
                  ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                translation.text,
                style: _translationTextStyle(),
              ),
              const SizedBox(height: 4),
              _buildTranslationStatus(
                text: S.of(context).messageTranslationTranslatedLabel,
                icon: 'images/ic_chat_translate.svg',
              ),
            ],
          ),
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onRetryTranslate,
      child: _buildTranslationStatus(
        text: S.of(context).messageTranslationFailedRetry,
        icon: 'images/ic_chat_failed.svg',
      ),
    );
  }

  Widget _buildTranslationStatus({
    required String text,
    required String icon,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SvgPicture.asset(
          icon,
          package: kPackage,
          width: 14,
          height: 14,
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: const TextStyle(
              color: CommonColors.color_999999,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }

  TextStyle _translationTextStyle() {
    final isSelf = widget.message.isSelf == true;
    return TextStyle(
      fontSize: isSelf
          ? widget.chatUIConfig?.sendMessageTextSize ?? 16
          : widget.chatUIConfig?.receiveMessageTextSize ?? 16,
      color: isSelf
          ? widget.chatUIConfig?.sendMessageTextColor ??
              CommonColors.color_333333
          : widget.chatUIConfig?.receiveMessageTextColor ??
              CommonColors.color_333333,
    );
  }

  List<InlineSpan> _buildTextSpans(
    BuildContext context,
    String text,
    int startIndex, {
    int? end,
    ChatUIConfig? chatUIConfig,
    dynamic remoteExtension,
  }) {
    // 如果是数字人消息，使用原有逻辑
    if (ChatMessageHelper.isReceivedMessageFromAi(widget.message)) {
      return ChatMessageHelper.textSpan(
        context,
        false,
        text,
        startIndex,
        end: end,
        chatUIConfig: chatUIConfig,
        remoteExtension: remoteExtension,
      );
    }

    var spans = ChatMessageHelper.buildTextSpansWithPhoneAndUrlDetection(
      context,
      widget.message.isSelf ?? false,
      text,
      startIndex,
      end: end,
      chatUIConfig: chatUIConfig,
      remoteExtension: remoteExtension,
    );

    if (widget.keyword != null && widget.keyword!.isNotEmpty) {
      List<InlineSpan> newSpans = [];
      for (var span in spans) {
        if (span is TextSpan && span.text != null) {
          newSpans.addAll(_highlightSpan(span, widget.keyword!));
        } else {
          newSpans.add(span);
        }
      }
      return newSpans;
    }
    return spans;
  }

  List<InlineSpan> _highlightSpan(TextSpan span, String keyword) {
    String text = span.text!;
    List<InlineSpan> result = [];
    int currentStartIndex = 0;
    int matchIndex = text.indexOf(keyword);

    if (matchIndex == -1) {
      return [span];
    }

    while (matchIndex != -1) {
      if (matchIndex > currentStartIndex) {
        result.add(
          TextSpan(
            text: text.substring(currentStartIndex, matchIndex),
            style: span.style,
            recognizer: span.recognizer,
            mouseCursor: span.mouseCursor,
            onEnter: span.onEnter,
            onExit: span.onExit,
            semanticsLabel: span.semanticsLabel,
            locale: span.locale,
            spellOut: span.spellOut,
          ),
        );
      }

      // Highlighted part
      TextStyle highlightStyle = (span.style ?? const TextStyle()).copyWith(
        color: CommonColors.color_007aff,
      );

      result.add(
        TextSpan(
          text: keyword,
          style: highlightStyle,
          recognizer: span.recognizer,
          mouseCursor: span.mouseCursor,
          onEnter: span.onEnter,
          onExit: span.onExit,
          semanticsLabel: span.semanticsLabel,
          locale: span.locale,
          spellOut: span.spellOut,
        ),
      );

      currentStartIndex = matchIndex + keyword.length;
      matchIndex = text.indexOf(keyword, currentStartIndex);
    }

    if (currentStartIndex < text.length) {
      result.add(
        TextSpan(
          text: text.substring(currentStartIndex),
          style: span.style,
          recognizer: span.recognizer,
          mouseCursor: span.mouseCursor,
          onEnter: span.onEnter,
          onExit: span.onExit,
          semanticsLabel: span.semanticsLabel,
          locale: span.locale,
          spellOut: span.spellOut,
        ),
      );
    }

    return result;
  }
}
