// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:netease_common_ui/duo/duo_page_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/svg.dart';
import 'package:intl/intl.dart' as Intl;
import 'package:netease_common_ui/ui/avatar.dart';
import 'package:netease_common_ui/ui/progress_ring.dart';
import 'package:netease_common_ui/utils/color_utils.dart';
import 'package:netease_common_ui/utils/string_utils.dart';
import 'package:netease_common_ui/widgets/radio_button.dart';
import 'package:netease_plugin_core_kit/netease_plugin_core_kit.dart';
import 'package:nim_chatkit/chatkit_utils.dart';
import 'package:nim_chatkit/extension.dart';
import 'package:nim_chatkit/im_kit_client.dart';
import 'package:nim_chatkit/im_kit_config_center.dart';
import 'package:nim_chatkit/manager/ai_user_manager.dart';
import 'package:nim_chatkit/message/message_helper.dart';
import 'package:nim_chatkit/message/message_voice_to_text.dart';
import 'package:nim_chatkit/message/message_reply_info.dart';
import 'package:nim_chatkit/message/message_revoke_info.dart';
import 'package:nim_chatkit/message/message_translation.dart';
import 'package:nim_chatkit/repo/chat_message_repo.dart';
import 'package:nim_chatkit/repo/config_repo.dart';
import 'package:nim_chatkit/service_locator.dart';
import 'package:nim_chatkit/services/contact/contact_provider.dart';
import 'package:nim_chatkit/services/login/im_login_service.dart';
import 'package:nim_chatkit/services/message/chat_message.dart';
import 'package:nim_chatkit/services/message/nim_chat_cache.dart';
import 'package:nim_chatkit/services/team/team_provider.dart';
import 'package:nim_chatkit/utils/toast_utils.dart';
import 'package:nim_chatkit_ui/chat_kit_client.dart';
import 'package:nim_chatkit_ui/helper/chat_message_helper.dart';
import 'package:nim_chatkit_ui/helper/chat_message_user_helper.dart';
import 'package:nim_chatkit_ui/helper/message_reaction_helper.dart';
import 'package:nim_chatkit_ui/helper/reply_message_display_helper.dart';
import 'package:nim_chatkit_ui/l10n/S.dart';
import 'package:nim_chatkit_ui/model/message_reaction.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/item/chat_kit_message_audio_item.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/item/chat_kit_message_file_item.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/item/chat_kit_message_image_item.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/item/chat_kit_message_merged_item.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/item/chat_kit_message_nonsupport_item.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/item/chat_kit_message_notify_item.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/item/chat_kit_message_tips_item.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/item/chat_kit_message_video_item.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/pop_menu/chat_kit_desktop_context_menu.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/pop_menu/chat_kit_message_pop_menu.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/pop_menu/chat_kit_pop_actions.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/pop_menu/chat_kit_translation_pop_menu.dart';
import 'package:nim_chatkit_ui/view/chat_kit_message_list/reaction/message_reaction_bar.dart';
import 'package:nim_chatkit_ui/view/page/chat_message_ack_page.dart';
import 'package:nim_chatkit_ui/view_model/chat_view_model.dart';
import 'package:nim_core_v2/nim_core.dart';
import 'package:provider/provider.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../../helper/desktop_dialog_helper.dart';
import '../../../helper/merge_message_helper.dart';
import 'chat_kit_message_multi_line_text_item.dart';
import 'chat_kit_message_text_item.dart';

typedef ChatMessageItemBuilder = Widget Function(NIMMessage message);

class ChatKitMessageBuilder {
  ChatMessageItemBuilder? textMessageBuilder;
  ChatMessageItemBuilder? audioMessageBuilder;
  ChatMessageItemBuilder? imageMessageBuilder;
  ChatMessageItemBuilder? videoMessageBuilder;
  ChatMessageItemBuilder? notifyMessageBuilder;
  ChatMessageItemBuilder? tipsMessageBuilder;
  ChatMessageItemBuilder? fileMessageBuilder;
  ChatMessageItemBuilder? avChatMessageBuilder;
  ChatMessageItemBuilder? locationMessageBuilder;
  ChatMessageItemBuilder? mergedMessageBuilder;
  Map<NIMMessageType, ChatMessageItemBuilder?>? extendBuilder;
}

class ChatKitMessageItem extends StatefulWidget {
  final ChatMessage chatMessage;

  final ChatMessage? lastMessage;

  final NIMTeam? teamInfo;

  final ChatKitMessageBuilder? messageBuilder;

  final bool Function(ChatMessage message)? onMessageItemClick;

  final bool Function(ChatMessage message)? onMessageItemLongClick;

  final bool Function(String? userID, {bool isSelf})? onTapAvatar;

  final bool Function(String? userID, {bool isSelf})? onAvatarLongPress;

  final void Function(ChatMessage message)? onTapFailedMessage;

  final Function(NIMMessageRefer messageRefer) scrollToIndex;

  final PopMenuAction? popMenuAction;

  final bool showReadAck;

  /// Whether to hide a reply when it points to the current topic root.
  final bool hideThreadRootReply;

  final ChatUIConfig? chatUIConfig;

  ChatKitMessageItem({
    Key? key,
    required this.chatMessage,
    required this.lastMessage,
    this.messageBuilder,
    this.showReadAck = true,
    this.hideThreadRootReply = false,
    this.onTapAvatar,
    this.popMenuAction,
    this.onTapFailedMessage,
    required this.scrollToIndex,
    this.teamInfo,
    this.chatUIConfig,
    this.onMessageItemClick,
    this.onAvatarLongPress,
    this.onMessageItemLongClick,
  }) : super(key: key);

  @override
  State<StatefulWidget> createState() => ChatKitMessageItemState();
}

class ChatKitMessageItemState extends State<ChatKitMessageItem> {
  int showTimeInterval = ChatKitClient.instance.chatUIConfig.showTimeInterval;

  final GlobalKey _messageReactionTargetKey = GlobalKey();

  static const maxReceiptNum = 100;

  static const errorCodeAIRegenNone = 107404;

  final subscriptions = <StreamSubscription>[];

  //重新编辑展示时间
  static const reeditTime = 2 * 60 * 1000;

  late UserAvatarInfo _userAvatarInfo = widget.chatMessage.nimMessage.senderId!
      .getCacheAvatar(widget.chatMessage.nimMessage.senderId!);

  MessageItemConfig _getMessageItemConfig(NIMMessage message) {
    if (message.messageType == NIMMessageType.image ||
        message.messageType == NIMMessageType.video ||
        message.messageType == NIMMessageType.location) {
      return MessageItemConfig(showMsgCommonBg: false);
    } else if (message.messageType == NIMMessageType.file) {
      return MessageItemConfig(
        showMsgCommonBg: false,
        showMsgLoadingState: true,
      );
    }
    return MessageItemConfig();
  }

  bool isSelf() {
    if (ChatMessageHelper.isReceivedMessageFromAi(
      widget.chatMessage.nimMessage,
    )) {
      return false;
    }
    return widget.chatMessage.nimMessage.isSelf == true;
  }

  ChatKitMessagePopMenu? _popMenu;

  ChatKitDesktopContextMenu? _desktopContextMenu;

  ChatKitTranslationPopMenu? _translationPopMenu;

  bool get _isDesktopOrWeb => ChatKitUtils.isDesktopOrWeb;

  bool isTeam() {
    return widget.chatMessage.nimMessage.conversationType ==
        NIMConversationType.team;
  }

  bool _showMsgAck(ChatMessage message) {
    if (message.nimMessage.conversationType == NIMConversationType.p2p &&
        widget.chatUIConfig?.showP2pMessageStatus == false) {
      return false;
    }
    if (message.nimMessage.conversationType == NIMConversationType.team &&
        widget.chatUIConfig?.showTeamMessageStatus == false) {
      return false;
    }
    return message.nimMessage.messageConfig?.readReceiptEnabled == true &&
        (widget.teamInfo?.memberCount ?? 0) < maxReceiptNum;
  }

  int _getProcess(ChatMessage message) {
    if (widget.chatMessage.nimMessage.conversationType ==
        NIMConversationType.p2p) {
      int receiptTime = _receiptTime;
      if (receiptTime >= message.nimMessage.createTime!) {
        return 1;
      } else {
        return 0;
      }
    }
    if (message.ackCount != null) {
      return message.ackCount!;
    }
    return 0;
  }

  int _getAllAck(ChatMessage message) {
    if (message.nimMessage.conversationType == NIMConversationType.p2p) {
      return 1;
    } else {
      if (message.ackCount != null && message.unAckCount != null) {
        return message.ackCount! + message.unAckCount!;
      }
    }
    return 0;
  }

  double getMaxWidth(isSelect) {
    final size = MediaQuery.of(context).size;
    final width = size.width;
    return width -
        (isSelect ? 135 : 110) -
        (ChatMessageHelper.isReceivedMessageFromAi(
          widget.chatMessage.nimMessage,
        )
            ? 7
            : 0);
  }

  bool showNickname() {
    return widget.chatMessage.nimMessage.conversationType ==
            NIMConversationType.team &&
        !isSelf();
  }

  _onSecondaryTap(BuildContext context, TapUpDetails details) async {
    //如果是撤回消息，不弹出菜单
    if (widget.chatMessage.isRevoke) {
      return;
    }
    //如果是正在流式消息，Stream 或者PlaceHolder 右键无反应
    if (ChatMessageHelper.isReceivedMessageFromAi(
          widget.chatMessage.nimMessage,
        ) &&
        (widget.chatMessage.nimMessage.aiConfig?.aiStreamStatus ==
                V2NIMMessageAIStreamStatus
                    .V2NIM_MESSAGE_AI_STREAM_STATUS_STREAMING ||
            widget.chatMessage.nimMessage.aiConfig?.aiStreamStatus ==
                V2NIMMessageAIStreamStatus
                    .V2NIM_MESSAGE_AI_STREAM_STATUS_PLACEHOLDER)) {
      return;
    }
    _desktopContextMenu?.clean();
    _desktopContextMenu = null;
    int v = await ConfigRepo.getAudioPlayModel();
    bool voiceFromSpeaker = v == ConfigRepo.audioPlayOutside;
    _desktopContextMenu = ChatKitDesktopContextMenu(
      context: context,
      message: widget.chatMessage,
      globalPosition: details.globalPosition,
      popMenuAction: widget.popMenuAction,
      chatUIConfig: widget.chatUIConfig,
      isVoiceFromSpeaker: voiceFromSpeaker,
    );
    _desktopContextMenu!.show();
  }

  _onLongPress(BuildContext context, LongPressStartDetails details) async {
    //如果是正在流式消息，Stream 或者PlaceHolder 长按无反应
    if (ChatMessageHelper.isReceivedMessageFromAi(
          widget.chatMessage.nimMessage,
        ) &&
        (widget.chatMessage.nimMessage.aiConfig?.aiStreamStatus ==
                V2NIMMessageAIStreamStatus
                    .V2NIM_MESSAGE_AI_STREAM_STATUS_STREAMING ||
            widget.chatMessage.nimMessage.aiConfig?.aiStreamStatus ==
                V2NIMMessageAIStreamStatus
                    .V2NIM_MESSAGE_AI_STREAM_STATUS_PLACEHOLDER)) {
      return;
    }
    _popMenu?.clean();
    _popMenu = null;
    int v = await ConfigRepo.getAudioPlayModel();
    bool voiceFromSpeaker = v == ConfigRepo.audioPlayOutside;
    _popMenu = ChatKitMessagePopMenu(
      widget.chatMessage,
      voiceFromSpeaker,
      context,
      popMenuAction: widget.popMenuAction,
      chatUIConfig: widget.chatUIConfig,
      globalPosition: details.globalPosition,
    );
    _popMenu!.show();
  }

  void _toggleReaction(ChatViewModel viewModel, int index) {
    final errorText = S.of(context).chatMessageReactionFailed;
    final limitErrorText = S.of(context).chatMessageReactionLimit;
    viewModel.toggleMessageReaction(widget.chatMessage, index).then((result) {
      if (!result.isSuccess &&
          result.code != ChatViewModel.messageReactionNetworkUnavailableCode) {
        ChatUIToast.show(
          result.code == ChatMessageRepo.errorQuickCommentLimited
              ? limitErrorText
              : errorText,
        );
      }
    });
  }

  void _onTranslationLongPress(
    BuildContext targetContext,
    LongPressStartDetails details,
    String translatedText,
  ) {
    _showTranslationPopMenu(
      targetContext,
      details.globalPosition,
      translatedText,
    );
  }

  void _onTranslationSecondaryTap(
    BuildContext targetContext,
    TapUpDetails details,
    String translatedText,
  ) {
    _showTranslationPopMenu(
      targetContext,
      details.globalPosition,
      translatedText,
    );
  }

  void _showTranslationPopMenu(
    BuildContext targetContext,
    Offset globalPosition,
    String translatedText,
  ) {
    _popMenu?.clean();
    _popMenu = null;
    _desktopContextMenu?.clean();
    _desktopContextMenu = null;
    _translationPopMenu?.clean();
    _translationPopMenu = ChatKitTranslationPopMenu(
      context: targetContext,
      message: widget.chatMessage,
      globalPosition: globalPosition,
      onCopy: () {
        Clipboard.setData(ClipboardData(text: translatedText));
        ChatUIToast.show(S.of().chatMessageCopySuccess);
      },
      onForward: () {
        // 转发期间布局切换（如 Duo 展开双屏）会重建消息列表，
        // 先缓存 ViewModel，避免回调里访问已失效的 context。
        final viewModel = context.read<ChatViewModel>();
        final sessionName = viewModel.chatTitle;
        ChatMessageHelper.showForwardSelector(
          context,
          (
            conversationId, {
            String? postScript,
            bool? isLastUser,
          }) {
            viewModel.forwardTranslatedText(
              translatedText,
              conversationId,
              postScript: postScript,
            );
          },
          sessionName: sessionName,
        );
      },
      onHide: () {
        context
            .read<ChatViewModel>()
            .hideMessageTranslation(widget.chatMessage);
      },
    );
    _translationPopMenu!.show();
  }

  bool _showReeditText(RevokedMessageInfo? revokedMessageInfo) {
    var message = widget.chatMessage;
    return isSelf() &&
        revokedMessageInfo != null &&
        DateTime.now().millisecondsSinceEpoch -
                (revokedMessageInfo.revokeTime ??
                    message.nimMessage.createTime!) <
            reeditTime;
  }

  double getRevokeMessageTextSize() {
    if (isSelf() && widget.chatUIConfig?.sendMessageTextSize != null) {
      return widget.chatUIConfig!.sendMessageTextSize!;
    } else {
      return widget.chatUIConfig?.receiveMessageTextSize ?? 16;
    }
  }

  Color getRevokeMessageTextColor() {
    if (isSelf() && widget.chatUIConfig?.sendMessageTextColor != null) {
      return widget.chatUIConfig!.sendMessageTextColor!;
    } else {
      return widget.chatUIConfig?.receiveMessageTextColor ??
          '#333333'.toColor();
    }
  }

  Widget _buildRevokedMessage(ChatMessage message) {
    RevokedMessageInfo? revokedMessageInfo;
    var localExtension = null;
    if (message.nimMessage.localExtension?.isNotEmpty == true) {
      localExtension = jsonDecode(message.nimMessage.localExtension!);
    }
    if ((localExtension?[ChatMessage.keyRevokeMsgContent] is Map) &&
        (localExtension?[ChatMessage.keyRevokeMsgContent] as Map?)
                ?.isNotEmpty ==
            true) {
      revokedMessageInfo = RevokedMessageInfo.fromMap(
        (localExtension![ChatMessage.keyRevokeMsgContent] as Map)
            .cast<String, dynamic>(),
      );
    }
    return Container(
      padding: const EdgeInsets.only(left: 16, top: 12, right: 16, bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            S.of().chatMessageHaveBeenRevoked,
            style: TextStyle(
              fontSize: getRevokeMessageTextSize(),
              color: getRevokeMessageTextColor(),
            ),
          ),
          if (_showReeditText(revokedMessageInfo))
            InkWell(
              onTap: () {
                context.read<ChatViewModel>().reeditMessage =
                    revokedMessageInfo;
              },
              child: Text(
                S.of().chatMessageReedit,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: getRevokeMessageTextSize(),
                  color: '#1861DF'.toColor(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  NIMMessageRefer? _getReplyMessageRefer(ChatMessage message) {
    final key =
        '${message.nimMessage.serverExtension}|${message.nimMessage.threadReply?.messageClientId}|${message.nimMessage.threadRoot?.messageClientId}|${widget.hideThreadRootReply}';
    if (_hasReplyReferCache && _replyReferKey == key) {
      return _replyReferCache;
    }
    final refer = _computeReplyMessageRefer(message);
    _replyReferKey = key;
    _replyReferCache = refer;
    _hasReplyReferCache = true;
    return refer;
  }

  NIMMessageRefer? _computeReplyMessageRefer(ChatMessage message) {
    if (message.nimMessage.threadReply != null &&
        shouldDisplayReplyMessage(
          replyMessageClientId: message.nimMessage.threadReply?.messageClientId,
          threadRootMessageClientId:
              message.nimMessage.threadRoot?.messageClientId,
          hideThreadRootReply: widget.hideThreadRootReply,
        )) {
      return message.nimMessage.threadReply;
    }
    var remoteExtension = null;
    if (message.nimMessage.serverExtension?.isNotEmpty == true) {
      remoteExtension = jsonDecode(message.nimMessage.serverExtension!);
    }
    var replyMessageInfoMap =
        remoteExtension?[ChatMessage.keyReplyMsgKey] as Map?;
    if (replyMessageInfoMap != null) {
      final info = ReplyMessageInfo.fromMap(
        replyMessageInfoMap.cast<String, dynamic>(),
      );

      return NIMMessageRefer(
        senderId: info.from,
        conversationId: info.to,
        receiverId: info.receiverId,
        messageClientId: info.idClient,
        messageServerId: info.idServer,
        conversationType: ConversationTypeEx.getTypeFromValue(info.scene),
        createTime: info.time,
      );
    }
    return null;
  }

  bool _showReplyMessage(ChatMessage message) {
    final refer = _getReplyMessageRefer(message);
    return shouldDisplayReplyMessage(
      replyMessageClientId: refer?.messageClientId,
      threadRootMessageClientId: message.nimMessage.threadRoot?.messageClientId,
      hideThreadRootReply: widget.hideThreadRootReply,
    );
  }

  Widget _buildMessageReply(ChatMessage message) {
    NIMMessageRefer? messageRefer = _getReplyMessageRefer(message);
    return Container(
      padding: const EdgeInsets.only(left: 16, top: 12, right: 16),
      child: GestureDetector(
        child: FutureBuilder<String>(
          future: _replyFuture,
          builder: (context, snapshot) {
            return Text(
              '| ${snapshot.data}',
              textWidthBasis: TextWidthBasis.parent,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: TextStyle(fontSize: 13, color: '#929299'.toColor()),
            );
          },
        ),
        onTap: () {
          widget.scrollToIndex(messageRefer!);
        },
      ),
    );
  }

  Widget _buildMessage(ChatMessage message, {bool reactionInBubble = false}) {
    var messageItemBuilder = widget.messageBuilder;
    switch (message.nimMessage.messageType) {
      case NIMMessageType.text:
        if (messageItemBuilder?.textMessageBuilder != null) {
          return messageItemBuilder!.textMessageBuilder!(message.nimMessage);
        }
        return ChatKitMessageTextItem(
          message: message.nimMessage,
          chatUIConfig: widget.chatUIConfig,
          needPadding: !reactionInBubble,
          translationState: _translationState,
          isTranslating: _isTranslating,
          onRetryTranslate: () {
            context.read<ChatViewModel>().translateMessage(message);
          },
          onTranslationLongPress: _onTranslationLongPress,
          onTranslationSecondaryTap:
              _isDesktopOrWeb ? _onTranslationSecondaryTap : null,
        );
      case NIMMessageType.audio:
        if (messageItemBuilder?.audioMessageBuilder != null) {
          return messageItemBuilder!.audioMessageBuilder!(message.nimMessage);
        }
        return _buildAudioMessage(message);
      case NIMMessageType.image:
        if (messageItemBuilder?.imageMessageBuilder != null) {
          return messageItemBuilder!.imageMessageBuilder!(message.nimMessage);
        }
        return ChatKitMessageImageItem(message: message.nimMessage);
      case NIMMessageType.video:
        if (messageItemBuilder?.videoMessageBuilder != null) {
          return messageItemBuilder!.videoMessageBuilder!(message.nimMessage);
        }
        return ChatKitMessageVideoItem(message: message.nimMessage);
      case NIMMessageType.notification:
        //如果被过滤，则返回空Widget
        if (!_filterNotification(message.nimMessage)) {
          return Container();
        }
        if (messageItemBuilder?.notifyMessageBuilder != null) {
          return messageItemBuilder!.notifyMessageBuilder!(message.nimMessage);
        }
        return ChatKitMessageNotificationItem(
          message: message.nimMessage,
          teamInfo: widget.teamInfo,
        );
      case NIMMessageType.tip:
        if (messageItemBuilder?.tipsMessageBuilder != null) {
          return messageItemBuilder!.tipsMessageBuilder!(message.nimMessage);
        }
        return ChatKitMessageTipsItem(message: message.nimMessage);
      case NIMMessageType.file:
        if (messageItemBuilder?.fileMessageBuilder != null) {
          return messageItemBuilder!.fileMessageBuilder!(message.nimMessage);
        }
        return ChatKitMessageFileItem(message: message.nimMessage);

      case NIMMessageType.location:
      default:
        if (message.nimMessage.messageType == NIMMessageType.location &&
            messageItemBuilder?.locationMessageBuilder != null) {
          return messageItemBuilder!.locationMessageBuilder!.call(
            message.nimMessage,
          );
        }
        if (message.nimMessage.messageType == NIMMessageType.call &&
            messageItemBuilder?.avChatMessageBuilder != null) {
          return messageItemBuilder!.avChatMessageBuilder!.call(
            message.nimMessage,
          );
        }
        if (message.nimMessage.messageType == NIMMessageType.custom) {
          var mergedMessage = MergeMessageHelper.parseMergeMessage(
            message.nimMessage,
          );
          var multiLineMap = MessageHelper.parseMultiLineMessage(
            message.nimMessage,
          );
          var multiLineTitle = multiLineMap?[ChatMessage.keyMultiLineTitle];
          var multiLineBody = multiLineMap?[ChatMessage.keyMultiLineBody];
          if (mergedMessage != null) {
            if (messageItemBuilder?.mergedMessageBuilder != null) {
              return messageItemBuilder!.mergedMessageBuilder!.call(
                message.nimMessage,
              );
            }
            return ChatKitMessageMergedItem(
              message: message.nimMessage,
              mergedMessage: mergedMessage,
              chatUIConfig: widget.chatUIConfig,
            );
          } else if (multiLineTitle != null) {
            return ChatKitMessageMultiLineItem(
              message: message.nimMessage,
              chatUIConfig: widget.chatUIConfig,
              title: multiLineTitle,
              body: multiLineBody,
            );
          }
        }

        ///插件消息
        Widget? pluginBuilder = NimPluginCoreKit()
            .messageBuilderPool
            .buildMessageContent(context, message.nimMessage);
        if (pluginBuilder != null) {
          return pluginBuilder;
        }
        if (messageItemBuilder?.extendBuilder != null) {
          if (messageItemBuilder
                  ?.extendBuilder![message.nimMessage.messageType] !=
              null) {
            return messageItemBuilder!.extendBuilder![
                message.nimMessage.messageType]!(message.nimMessage);
          }
        }
        return ChatKitMessageNonsupportItem();
    }
  }

  Widget _buildAudioMessage(ChatMessage message) {
    final voiceToTextState = _voiceToTextState;
    final isConverting = _isVoiceConverting;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          isSelf() ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        ChatKitMessageAudioItem(message: message.nimMessage),
        if (isConverting || voiceToTextState?.voiceToText?.isValid == true)
          _buildVoiceToTextContent(
            voiceToTextState,
            isConverting: isConverting,
          ),
      ],
    );
  }

  Widget _buildVoiceToTextContent(
    MessageVoiceToTextState? state, {
    required bool isConverting,
  }) {
    final text = state?.voiceToText?.text.trim();
    return Container(
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 12),
      constraints: const BoxConstraints(minWidth: 78),
      child: isConverting
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    valueColor: AlwaysStoppedAnimation('#656A72'.toColor()),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  S.of(context).chatMessageVoiceToTextConverting,
                  style: TextStyle(
                    fontSize: 13,
                    color: '#656A72'.toColor(),
                  ),
                ),
              ],
            )
          : Text(
              text ?? '',
              style: TextStyle(
                fontSize: 14,
                color: '#333333'.toColor(),
                height: 1.4,
              ),
            ),
    );
  }

  ///过滤消息
  ///返回结果为是否展示
  bool _filterNotification(NIMMessage message) {
    if (message.attachment is NIMMessageNotificationAttachment) {
      NIMMessageNotificationAttachment attachment =
          message.attachment as NIMMessageNotificationAttachment;
      if (attachment.type == NIMMessageNotificationType.teamOwnerTransfer &&
          getIt<TeamProvider>().isGroupTeam(widget.teamInfo)) {
        return false;
      }
    }
    return true;
  }

  bool _showMessageStatus(ChatMessage message) {
    return message.nimMessage.sendingState == NIMMessageSendingState.sending ||
        message.nimMessage.sendingState == NIMMessageSendingState.failed ||
        message.nimMessage.messageStatus?.errorCode ==
            ChatMessage.SERVER_ANTISPAM ||
        message.nimMessage.conversationType == NIMConversationType.p2p ||
        message.nimMessage.messageConfig?.unreadEnabled == true;
  }

  void _onVisibleChange(VisibilityInfo info) {
    if (!mounted) {
      return;
    }
    //可见并且未发送回执的时候发送回执
    if (info.visibleFraction > 0 &&
        widget.chatMessage.nimMessage.isSelf != true) {
      if (widget.chatMessage.nimMessage.conversationType ==
              NIMConversationType.team &&
          widget.chatMessage.nimMessage.messageConfig?.readReceiptEnabled ==
              true &&
          widget.chatMessage.nimMessage.messageStatus?.readReceiptSent !=
              true) {
        context.read<ChatViewModel>().sendTeamMessageReceipt(
              widget.chatMessage,
            );
      } else if (widget.chatMessage.nimMessage.conversationType ==
          NIMConversationType.p2p) {
        context.read<ChatViewModel>().sendMessageP2PReceipt(
              widget.chatMessage.nimMessage,
            );
      }
    }
  }

  Widget _getMessageStatus(ChatMessage message) {
    if (message.nimMessage.sendingState == NIMMessageSendingState.sending &&
        _getMessageItemConfig(message.nimMessage).showMsgLoadingState) {
      return SizedBox(
        child: CircularProgressIndicator(
          backgroundColor: Colors.grey[200],
          valueColor: const AlwaysStoppedAnimation(Colors.blue),
          strokeWidth: 2,
        ),
        width: 16,
        height: 16,
      );
    } else if (message.nimMessage.sendingState ==
        NIMMessageSendingState.failed) {
      return GestureDetector(
        onTap: () {
          if (widget.onTapFailedMessage != null) {
            widget.onTapFailedMessage!(message);
          }
        },
        child: SvgPicture.asset(
          'images/ic_failed.svg',
          package: kPackage,
          width: 16,
          height: 16,
        ),
      );
    } else if (message.nimMessage.messageStatus?.errorCode ==
        ChatMessage.SERVER_ANTISPAM) {
      //反垃圾显示
      return SvgPicture.asset(
        'images/ic_antispam.svg',
        package: kPackage,
        width: 16,
        height: 16,
      );
    } else if (_showMsgAck(message)) {
      return InkWell(
        onTap: () async {
          ///多选模式下不可点击
          if (context.read<ChatViewModel>().isMultiSelected) {
            return;
          }
          if (message.nimMessage.conversationType == NIMConversationType.team &&
              message.unAckCount != null &&
              message.unAckCount! > 0) {
            final receiptDetail =
                await ChatMessageRepo.fetchTeamMessageReceiptDetail(
              widget.chatMessage.nimMessage,
            );
            if (!mounted) return;
            if (receiptDetail != null) {
              widget.chatMessage.ackCount =
                  receiptDetail.readReceipt?.readCount;
              widget.chatMessage.unAckCount =
                  receiptDetail.readReceipt?.unreadCount;
            }
            if (ChatKitUtils.isDesktopOrWeb) {
              showDesktopDialog(
                context,
                ChatMessageAckPage(
                  message: message.nimMessage,
                  ackInfo: receiptDetail,
                  isDialog: true,
                ),
              );
            } else {
              Navigator.push(
                context,
                DuoPageRoute(
                  builder: (context) {
                    return ChatMessageAckPage(
                      message: message.nimMessage,
                      ackInfo: receiptDetail,
                    );
                  },
                ),
              );
            }
          }
        },
        child: ProgressRing(
          size: 16,
          progress: _getProcess(widget.chatMessage),
          max: _getAllAck(widget.chatMessage),
          startImage: SvgPicture.asset(
            'images/ic_unread.svg',
            package: kPackage,
          ),
          finishImage: SvgPicture.asset(
            'images/ic_read.svg',
            package: kPackage,
          ),
        ),
      );
    } else {
      return Container();
    }
  }

  Color? _getBgColor() {
    if (widget.chatMessage.getPinAccId() != null) {
      return widget.chatUIConfig?.signalBgColor ?? '#FFFBEA'.toColor();
    }
    return null;
  }

  //PIN消息时候展示
  Future<String> _getUserName(String accId) async {
    if (accId == getIt<IMLoginService>().userInfo!.accountId) {
      return S.of(context).chatMessageYou;
    }
    if (widget.chatMessage.nimMessage.conversationType ==
        NIMConversationType.team) {
      var teamId = await _getTeamIdByConversationId();
      return getUserNickInTeam(teamId, accId);
    } else {
      return accId.getUserName();
    }
  }

  // 根据ConversationID 获取TeamId
  Future<String> _getTeamIdByConversationId() async {
    var teamId = widget.teamInfo?.teamId;
    if (teamId == null) {
      teamId = ChatKitUtils.getConversationTargetId(
        widget.chatMessage.nimMessage.conversationId!,
      );
    }
    return teamId;
  }

  //获取对方的用户信息
  Future<UserAvatarInfo> _getUserInfo(NIMMessage message) async {
    if (ChatMessageHelper.isReceivedMessageFromAi(message)) {
      final aiUser = AIUserManager.instance.getAIUserById(
        message.aiConfig!.accountId!,
      );
      final name = aiUser?.name ?? aiUser?.accountId ?? '';
      _userAvatarInfo = UserAvatarInfo(
        name,
        avatar: aiUser?.avatar,
        avatarName: name,
      );
    } else {
      final accId = message.senderId!;
      String name = (accId == getIt<IMLoginService>().userInfo!.accountId)
          ? (S.of(context).chatMessageYou)
          : (await (isTeam()
              ? getUserNickInTeam((await _getTeamIdByConversationId()), accId)
              : accId.getUserName()));
      String? avatar = await accId.getAvatar();

      String? avatarName = await accId.getUserName(needAlias: false);
      _userAvatarInfo = UserAvatarInfo(
        name,
        avatar: avatar,
        avatarName: avatarName,
      );
    }

    return _userAvatarInfo;
  }

  bool _showTime(ChatMessage currentMessage, ChatMessage? lastMessage) {
    if (lastMessage == null) {
      return true;
    }
    var currentTime = currentMessage.nimMessage.createTime! == 0
        ? DateTime.now().millisecondsSinceEpoch
        : currentMessage.nimMessage.createTime!;
    if (currentTime - lastMessage.nimMessage.createTime! > showTimeInterval) {
      return true;
    }
    return false;
  }

  //是否展示流式停止按钮
  //展示流式停止按钮的时候不能被多选
  bool _showStreamStop(NIMMessage message) {
    return message.aiConfig?.aiStreamStatus ==
            V2NIMMessageAIStreamStatus
                .V2NIM_MESSAGE_AI_STREAM_STATUS_STREAMING ||
        message.aiConfig?.aiStreamStatus ==
            V2NIMMessageAIStreamStatus
                .V2NIM_MESSAGE_AI_STREAM_STATUS_PLACEHOLDER;
  }

  bool _hideAvatarMessage(ChatMessage message) {
    var configShowAvatar = widget.chatUIConfig?.isShowAvatar?.call(
      message.nimMessage,
    );
    if (configShowAvatar != null) {
      return configShowAvatar;
    }
    return message.nimMessage.messageType == NIMMessageType.notification ||
        message.nimMessage.messageType == NIMMessageType.tip;
  }

  String _timeFormat(int milliSecond) {
    var nowTime = DateTime.now();
    var messageTime = DateTime.fromMillisecondsSinceEpoch(milliSecond);
    if (nowTime.year != messageTime.year) {
      return Intl.DateFormat('yyyy-MM-dd HH:mm').format(messageTime);
    } else if (nowTime.month != messageTime.month ||
        nowTime.day != messageTime.day) {
      return Intl.DateFormat('MM-dd HH:mm').format(messageTime);
    } else {
      return Intl.DateFormat('HH:mm').format(messageTime);
    }
  }

  BoxDecoration _getMessageDecoration() {
    if (isSelf() && widget.chatUIConfig?.selfMessageBg != null) {
      return widget.chatUIConfig!.selfMessageBg!;
    } else if (!isSelf() && widget.chatUIConfig?.receiveMessageBg != null) {
      return widget.chatUIConfig!.receiveMessageBg!;
    } else {
      Color color = isSelf() ? '#D6E5F6'.toColor() : '#E8EAED'.toColor();
      return BoxDecoration(
        color: !_getMessageItemConfig(
          widget.chatMessage.nimMessage,
        ).showMsgCommonBg
            ? Colors.transparent
            : color,
        borderRadius: isSelf()
            ? const BorderRadius.only(
                topLeft: Radius.circular(12),
                bottomLeft: Radius.circular(12),
                bottomRight: Radius.circular(12),
              )
            : const BorderRadius.only(
                topRight: Radius.circular(12),
                bottomLeft: Radius.circular(12),
                bottomRight: Radius.circular(12),
              ),
      );
    }
  }

  bool _shouldPadReactionHorizontally() {
    return _getMessageItemConfig(
      widget.chatMessage.nimMessage,
    ).showMsgCommonBg;
  }

  bool _shouldShowReactionBar(
    bool isMultiSelected,
    MessageReactionState reactionState,
  ) {
    if (!IMKitConfigCenter.enableMessageReaction ||
        isMultiSelected ||
        !MessageReactionHelper.isSupported(widget.chatMessage)) {
      return false;
    }
    return reactionState.summaries.isNotEmpty;
  }

  Future<String>? _replyFuture;

  NIMMessageRefer? _messageRefer;

  Future<UserAvatarInfo>? _userInfoFuture;

  Locale? _replyLocale;

  bool _haveLoadedReply = false;

  /// 以下状态在 build 顶部通过 context.select 订阅，
  /// 供 FutureBuilder 等后代构建阶段读取，避免在 build 之外调用 context.select。
  int _receiptTime = 0;
  MessageTranslationState? _translationState;
  bool _isTranslating = false;
  MessageVoiceToTextState? _voiceToTextState;
  bool _isVoiceConverting = false;

  void _loadReply() {
    _messageRefer = _getReplyMessageRefer(widget.chatMessage);
    if (_messageRefer?.messageClientId?.isNotEmpty == true) {
      _replyFuture = ChatMessageHelper.getReplayMessageText(
        context,
        _messageRefer!,
        widget.chatMessage.nimMessage.conversationId!,
      );
    } else {
      _replyFuture = null;
    }
  }

  String? _replyReferKey;
  NIMMessageRefer? _replyReferCache;
  bool _hasReplyReferCache = false;

  String? _userInfoSenderId;
  String? _userInfoTeamId;
  Locale? _userInfoLocale;

  String? _currentUserInfoTeamId() {
    if (!isTeam()) return null;
    return widget.teamInfo?.teamId ??
        ChatKitUtils.getConversationTargetId(
          widget.chatMessage.nimMessage.conversationId!,
        );
  }

  void _loadUserInfo({bool force = false}) {
    final senderId = widget.chatMessage.nimMessage.senderId;
    final teamId = _currentUserInfoTeamId();
    final locale = Localizations.maybeLocaleOf(context);
    if (!force &&
        _userInfoSenderId == senderId &&
        _userInfoTeamId == teamId &&
        _userInfoLocale == locale) {
      return;
    }
    _userInfoSenderId = senderId;
    _userInfoTeamId = teamId;
    _userInfoLocale = locale;
    _userInfoFuture = _getUserInfo(widget.chatMessage.nimMessage);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.maybeLocaleOf(context);
    if (!_haveLoadedReply || _replyLocale != locale) {
      _haveLoadedReply = true;
      _replyLocale = locale;
      _loadReply();
    }
    _loadUserInfo();
  }

  @override
  void didUpdateWidget(covariant ChatKitMessageItem oldWidget) {
    if (widget.chatMessage != oldWidget.chatMessage) {
      _hasReplyReferCache = false;
      _loadReply();
      _loadUserInfo(force: true);
    }
    super.didUpdateWidget(oldWidget);
  }

  @override
  void initState() {
    super.initState();
    if (widget.chatMessage.nimMessage.conversationType ==
            NIMConversationType.team &&
        widget.chatMessage.nimMessage.senderId == IMKitClient.account()) {
      ChatMessageRepo.fetchTeamMessageReceiptDetail(
        widget.chatMessage.nimMessage,
      ).then((result) {
        if (result != null) {
          widget.chatMessage.unAckCount = result.readReceipt?.unreadCount;
          widget.chatMessage.ackCount = result.readReceipt?.readCount;
          if (mounted) {
            setState(() {});
          }
        }
      });
    }
    subscriptions.add(
      NIMChatCache.instance.teamMembersNotifier.listen((members) {
        for (var member in members) {
          if (member.teamInfo.accountId ==
              widget.chatMessage.nimMessage.senderId) {
            if (mounted) {
              setState(() {
                _loadUserInfo(force: true);
              });
            }
          }
        }
      }),
    );
    var userInfoUpdated = getIt<ContactProvider>().onContactInfoUpdated;
    if (userInfoUpdated != null) {
      subscriptions.add(
        userInfoUpdated.listen((event) {
          if (event.user.accountId == widget.chatMessage.nimMessage.senderId) {
            if (mounted) {
              setState(() {
                _loadUserInfo(force: true);
              });
            }
          }
        }),
      );
    }
  }

  Widget _getSingleMiddleEllipsisText(
    String? data, {
    TextStyle? style,
    String? userName,
    required bool isMultiSelected,
  }) {
    String info = data ?? "";
    final TextPainter textPainter = TextPainter(
      text: TextSpan(text: info, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: 0, maxWidth: double.infinity);
    //超出的宽度,多计算上头像占位
    final exceedWidth =
        (textPainter.size.width - (getMaxWidth(isMultiSelected) - 50)).toInt();
    if (exceedWidth > 0 && userName?.isNotEmpty == true) {
      //每一个字符的宽度
      final pre = textPainter.width / info.length;
      //多余出来的字符个数
      final exceedLength = exceedWidth ~/ pre;
      final nameLen = userName!.length;
      final index = nameLen - exceedLength - 1;
      if (index > 0) {
        info =
            "${info.subStringWithoutEmoji(0, index)}...${info.subStringWithoutEmoji(nameLen)}";
      }
    }
    return Text(
      info,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }

  Widget _getPinText(
    String content, {
    TextStyle? style,
    String? userName,
    required bool isMultiSelected,
  }) {
    return _getSingleMiddleEllipsisText(
      content,
      style: style,
      userName: userName,
      isMultiSelected: isMultiSelected,
    );
  }

  String _getPintContent(String? userName) {
    return isTeam()
        ? S.of(context).chatMessagePinMessageForTeam(userName ?? '')
        : S.of(context).chatMessagePinMessage(userName ?? '');
  }

  Widget _getSelectWidget(
    bool isSelectModel,
    bool isSelected,
    ChatViewModel chatViewModel,
  ) {
    if (isSelectModel) {
      if (_isMultiSelectAble()) {
        return Container(
          width: 18,
          margin: const EdgeInsets.only(right: 8, top: 10),
          child: CheckBoxButton(
            isChecked: isSelected,
            onChanged: (value) {
              if (value) {
                chatViewModel.addSelectedMessage(widget.chatMessage.nimMessage);
              } else {
                chatViewModel.removeSelectedMessage(
                  widget.chatMessage.nimMessage,
                );
              }
            },
          ),
        );
      } else {
        return Container(width: 25);
      }
    }
    return Container();
  }

  //是否可以多选
  bool _isMultiSelectAble() {
    return !widget.chatMessage.isRevoke &&
        !_showStreamStop(widget.chatMessage.nimMessage) &&
        widget.chatMessage.nimMessage.messageStatus?.errorCode !=
            ChatMessage.SERVER_ANTISPAM;
  }

  @override
  void dispose() {
    _popMenu?.clean();
    _popMenu = null;
    _translationPopMenu?.clean();
    _translationPopMenu = null;
    _desktopContextMenu?.clean();
    _desktopContextMenu = null;
    for (var sub in subscriptions) {
      sub.cancel();
    }
    subscriptions.clear();
    super.dispose();
  }

  //是否展示重新生成数字人消息或者停止按钮
  //只有发起者才能操作
  bool _showStopOrRegenMessage(NIMMessage message) {
    if (message.conversationType == NIMConversationType.p2p &&
        AIUserManager.instance.isAIUser(message.senderId)) {
      return true;
    }
    return ChatMessageHelper.isReceivedMessageFromAi(message) &&
        message.threadReply?.senderId == IMKitClient.account();
  }

  @override
  Widget build(BuildContext context) {
    var pinTextStyle = TextStyle(color: '#3EAF96'.toColor(), fontSize: 11);

    final chatViewModel = context.read<ChatViewModel>();
    final isMultiSelected =
        context.select<ChatViewModel, bool>((vm) => vm.isMultiSelected);
    final isSelected = context.select<ChatViewModel, bool>(
      (vm) => vm.isSelectedMessage(widget.chatMessage.nimMessage),
    );
    final reactionState = context.select<ChatViewModel, MessageReactionState>(
      (vm) => vm.getMessageReactionState(widget.chatMessage.nimMessage),
    );
    final currentAccountId =
        context.select<ChatViewModel, String?>((vm) => vm.currentAccountId);
    _receiptTime = context.select<ChatViewModel, int>((vm) => vm.receiptTime);
    _translationState = context.select<ChatViewModel, MessageTranslationState?>(
      (vm) => vm.getMessageTranslationState(widget.chatMessage.nimMessage),
    );
    _isTranslating = context.select<ChatViewModel, bool>(
      (vm) => vm.isMessageTranslating(widget.chatMessage.nimMessage),
    );
    _voiceToTextState = context.select<ChatViewModel, MessageVoiceToTextState?>(
      (vm) => vm.getVoiceToTextState(widget.chatMessage.nimMessage),
    );
    _isVoiceConverting = context.select<ChatViewModel, bool>(
      (vm) => vm.isVoiceToTextConverting(widget.chatMessage.nimMessage),
    );
    return VisibilityDetector(
      key: widget.key!,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (_showTime(widget.chatMessage, widget.lastMessage))
            Text(
              _timeFormat(widget.chatMessage.nimMessage.createTime!),
              style: TextStyle(
                fontSize: widget.chatUIConfig?.timeTextSize ?? 12,
                color:
                    widget.chatUIConfig?.timeTextColor ?? '#B3B7BC'.toColor(),
              ),
            ),
          _hideAvatarMessage(widget.chatMessage)
              ? _buildMessage(widget.chatMessage)
              : Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 5,
                  ),
                  margin: const EdgeInsets.only(bottom: 10),
                  color: _getBgColor(),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _getSelectWidget(
                        isMultiSelected,
                        isSelected,
                        chatViewModel,
                      ),
                      FutureBuilder<UserAvatarInfo>(
                        future: _userInfoFuture,
                        builder: (context, snapshot) {
                          return Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: isSelf()
                                  ? MainAxisAlignment.end
                                  : MainAxisAlignment.start,
                              children: [
                                //对方头像
                                if (!isSelf())
                                  InkWell(
                                    onTap: () {
                                      if (widget.onTapAvatar != null) {
                                        if (ChatMessageHelper
                                            .isReceivedMessageFromAi(
                                          widget.chatMessage.nimMessage,
                                        )) {
                                          widget.onTapAvatar!(
                                            widget.chatMessage.nimMessage
                                                .aiConfig?.accountId,
                                          );
                                        } else {
                                          widget.onTapAvatar!(
                                            widget.chatMessage.nimMessage
                                                .senderId,
                                          );
                                        }
                                      }
                                    },
                                    onLongPress: () {
                                      if (widget.onAvatarLongPress != null) {
                                        if (ChatMessageHelper
                                            .isReceivedMessageFromAi(
                                          widget.chatMessage.nimMessage,
                                        )) {
                                          widget.onAvatarLongPress!.call(
                                            widget.chatMessage.nimMessage
                                                .aiConfig?.accountId,
                                          );
                                        } else {
                                          widget.onAvatarLongPress!.call(
                                            widget.chatMessage.nimMessage
                                                .senderId,
                                            isSelf: isSelf(),
                                          );
                                        }
                                      }
                                    },
                                    child: Avatar(
                                      width: 32,
                                      height: 32,
                                      avatar: snapshot.data == null
                                          ? _userAvatarInfo.avatar
                                          : snapshot.data!.avatar,
                                      name: snapshot.data == null
                                          ? _userAvatarInfo.avatarName
                                          : snapshot.data!.avatarName,
                                      nameColor:
                                          widget.chatUIConfig?.userNickColor,
                                      fontSize:
                                          widget.chatUIConfig?.userNickTextSize,
                                      radius: widget
                                          .chatUIConfig?.avatarCornerRadius,
                                      bgCode: AvatarColor.avatarColor(
                                        content: widget
                                            .chatMessage.nimMessage.senderId,
                                      ),
                                    ),
                                  ),
                                //消息
                                Flexible(
                                  child: Container(
                                    margin: isSelf()
                                        ? const EdgeInsets.only(right: 8)
                                        : const EdgeInsets.only(left: 8),
                                    child: Column(
                                      crossAxisAlignment: isSelf()
                                          ? CrossAxisAlignment.end
                                          : CrossAxisAlignment.start,
                                      children: [
                                        if (showNickname())
                                          Container(
                                            child: Text(
                                              snapshot.data?.name ??
                                                  _userAvatarInfo.name,
                                              overflow: TextOverflow.ellipsis,
                                              maxLines: 1,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color:
                                                    CommonColors.color_999999,
                                              ),
                                            ),
                                          ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment: isSelf()
                                              ? CrossAxisAlignment.end
                                              : CrossAxisAlignment.start,
                                          children: [
                                            if (isSelf() &&
                                                !widget.chatMessage.isRevoke &&
                                                _showMessageStatus(
                                                  widget.chatMessage,
                                                ))
                                              _getMessageStatus(
                                                widget.chatMessage,
                                              ),
                                            Flexible(
                                              child: Container(
                                                key: _messageReactionTargetKey,
                                                margin: EdgeInsets.only(
                                                  left: isSelf() ? 8 : 0,
                                                ),
                                                decoration:
                                                    _getMessageDecoration(),
                                                constraints: BoxConstraints(
                                                  maxWidth: getMaxWidth(
                                                    isMultiSelected,
                                                  ),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment: isSelf()
                                                      ? CrossAxisAlignment.end
                                                      : CrossAxisAlignment
                                                          .start,
                                                  children: [
                                                    Builder(
                                                      builder: (context) {
                                                        final showReactionBar =
                                                            _shouldShowReactionBar(
                                                          isMultiSelected,
                                                          reactionState,
                                                        );
                                                        final messageContent =
                                                            widget.chatMessage
                                                                    .isRevoke
                                                                ? _buildRevokedMessage(
                                                                    widget
                                                                        .chatMessage,
                                                                  )
                                                                : Column(
                                                                    crossAxisAlignment:
                                                                        CrossAxisAlignment
                                                                            .start,
                                                                    children: [
                                                                      if (_showReplyMessage(
                                                                        widget
                                                                            .chatMessage,
                                                                      ))
                                                                        _buildMessageReply(
                                                                          widget
                                                                              .chatMessage,
                                                                        ),
                                                                      if (showReactionBar &&
                                                                          widget.chatMessage.nimMessage.messageType ==
                                                                              NIMMessageType.text)
                                                                        Padding(
                                                                          padding:
                                                                              const EdgeInsets.only(
                                                                            left:
                                                                                16,
                                                                            top:
                                                                                12,
                                                                            right:
                                                                                16,
                                                                          ),
                                                                          child:
                                                                              _buildMessage(
                                                                            widget.chatMessage,
                                                                            reactionInBubble:
                                                                                true,
                                                                          ),
                                                                        )
                                                                      else
                                                                        _buildMessage(
                                                                          widget
                                                                              .chatMessage,
                                                                        ),
                                                                    ],
                                                                  );
                                                        return GestureDetector(
                                                          child: IgnorePointer(
                                                            ignoring:
                                                                isMultiSelected,
                                                            child:
                                                                messageContent,
                                                          ),
                                                          onTap:
                                                              widget.onMessageItemClick !=
                                                                      null
                                                                  ? () {
                                                                      widget
                                                                          .onMessageItemClick
                                                                          ?.call(
                                                                        widget
                                                                            .chatMessage,
                                                                      );
                                                                    }
                                                                  : null,
                                                          onSecondaryTapUp:
                                                              _isDesktopOrWeb
                                                                  ? (details) {
                                                                      _onSecondaryTap(
                                                                        context,
                                                                        details,
                                                                      );
                                                                    }
                                                                  : null,
                                                          onLongPressStart:
                                                              (details) {
                                                            //long press
                                                            if (widget.chatUIConfig
                                                                        ?.enableMessageLongPress ==
                                                                    true &&
                                                                (widget.onMessageItemLongClick ==
                                                                        null ||
                                                                    widget.onMessageItemLongClick!(
                                                                          widget
                                                                              .chatMessage,
                                                                        ) !=
                                                                        true)) {
                                                              if (!widget
                                                                  .chatMessage
                                                                  .isRevoke) {
                                                                _onLongPress(
                                                                  context,
                                                                  details,
                                                                );
                                                              }
                                                            }
                                                          },
                                                        );
                                                      },
                                                    ),
                                                    if (_shouldShowReactionBar(
                                                      isMultiSelected,
                                                      reactionState,
                                                    ))
                                                      Padding(
                                                        padding:
                                                            EdgeInsets.only(
                                                          left:
                                                              _shouldPadReactionHorizontally()
                                                                  ? 16
                                                                  : 0,
                                                          right:
                                                              _shouldPadReactionHorizontally()
                                                                  ? 16
                                                                  : 0,
                                                          bottom: 12,
                                                        ),
                                                        child:
                                                            MessageReactionBar(
                                                          state: reactionState,
                                                          currentAccountId:
                                                              currentAccountId,
                                                          emojiBuilder: widget
                                                              .chatUIConfig
                                                              ?.messageReactionEmojiBuilder,
                                                          messageTargetKey:
                                                              _messageReactionTargetKey,
                                                          onSelected: (index) =>
                                                              _toggleReaction(
                                                            chatViewModel,
                                                            index,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            if (!isMultiSelected &&
                                                _showStopOrRegenMessage(
                                                  widget.chatMessage.nimMessage,
                                                ))
                                              Padding(
                                                padding:
                                                    EdgeInsets.only(left: 7),
                                                child: InkWell(
                                                  onTap: () {
                                                    if (isMultiSelected) {
                                                      return;
                                                    }
                                                    if (_showStreamStop(
                                                      widget.chatMessage
                                                          .nimMessage,
                                                    )) {
                                                      //正在输出流式布局.可以停止输出
                                                      NIMMessageAIStreamStopParams
                                                          params =
                                                          NIMMessageAIStreamStopParams(
                                                        operationType:
                                                            V2NIMMessageAIStreamStopOpType
                                                                .V2NIM_MESSAGE_AI_STREAM_STOP_OP_DEFAULT,
                                                      );
                                                      ChatMessageRepo
                                                          .stopAIStreamMessage(
                                                        widget.chatMessage
                                                            .nimMessage,
                                                        params,
                                                      );
                                                    } else {
                                                      //其他，可以重新生成
                                                      NIMMessageAIRegenParams
                                                          params =
                                                          NIMMessageAIRegenParams(
                                                        operationType:
                                                            V2NIMMessageAIRegenOpType
                                                                .V2NIM_MESSAGE_AI_REGEN_OP_NEW,
                                                      );
                                                      ChatMessageRepo
                                                          .regenAIMessage(
                                                        widget.chatMessage
                                                            .nimMessage,
                                                        params,
                                                      ).then((result) {
                                                        if (!result.isSuccess) {
                                                          if (result.code ==
                                                              errorCodeAIRegenNone) {
                                                            ChatUIToast.show(
                                                              S
                                                                  .of(context)
                                                                  .chatMessageRemovedTip,
                                                              context: context,
                                                            );
                                                          } else {
                                                            ChatUIToast.show(
                                                              S
                                                                  .of(context)
                                                                  .chatAiSearchError,
                                                              context: context,
                                                            );
                                                          }
                                                        }
                                                      });
                                                    }
                                                  },
                                                  child: _showStreamStop(
                                                    widget
                                                        .chatMessage.nimMessage,
                                                  )
                                                      ? SvgPicture.asset(
                                                          'images/ic_ai_stream_stop.svg',
                                                          package: kPackage,
                                                          width: 24,
                                                          height: 24,
                                                        )
                                                      : SvgPicture.asset(
                                                          'images/ic_ai_stream_regen.svg',
                                                          package: kPackage,
                                                          width: 24,
                                                          height: 24,
                                                        ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        if (widget.chatMessage.getPinAccId() !=
                                            null)
                                          FutureBuilder<String>(
                                            future: _getUserName(
                                              widget.chatMessage.getPinAccId()!,
                                            ),
                                            builder: (context, snapshot) {
                                              return Container(
                                                constraints: BoxConstraints(
                                                  maxWidth: getMaxWidth(
                                                    isMultiSelected,
                                                  ),
                                                ),
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.center,
                                                  mainAxisAlignment: isSelf()
                                                      ? MainAxisAlignment.end
                                                      : MainAxisAlignment.start,
                                                  children: [
                                                    SvgPicture.asset(
                                                      'images/ic_message_pin.svg',
                                                      package: kPackage,
                                                    ),
                                                    Flexible(
                                                      child: _getPinText(
                                                        _getPintContent(
                                                          snapshot.data,
                                                        ),
                                                        style: pinTextStyle,
                                                        userName: snapshot.data,
                                                        isMultiSelected:
                                                            isMultiSelected,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            },
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (isSelf())
                                  InkWell(
                                    onTap: () {
                                      if (widget.onTapAvatar != null) {
                                        widget.onTapAvatar!(null, isSelf: true);
                                      }
                                    },
                                    child: Avatar(
                                      width: 32,
                                      height: 32,
                                      avatar: getIt<IMLoginService>()
                                          .userInfo!
                                          .avatar,
                                      name: getIt<IMLoginService>()
                                          .userInfo!
                                          .name,
                                      nameColor:
                                          widget.chatUIConfig?.userNickColor,
                                      fontSize:
                                          widget.chatUIConfig?.userNickTextSize,
                                      radius: widget
                                          .chatUIConfig?.avatarCornerRadius,
                                      bgCode: AvatarColor.avatarColor(
                                        content: getIt<IMLoginService>()
                                            .userInfo!
                                            .accountId,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
        ],
      ),
      onVisibilityChanged: _onVisibleChange,
    );
  }
}

class MessageItemConfig {
  // 是否展示消息发送loading状态
  bool showMsgLoadingState = true;

  // 是否展示消息通用背景
  bool showMsgCommonBg = true;

  MessageItemConfig({
    this.showMsgLoadingState = true,
    this.showMsgCommonBg = true,
  });
}
