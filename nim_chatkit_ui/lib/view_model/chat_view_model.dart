// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, protected, visibleForTesting;
import 'package:flutter/widgets.dart';
import 'package:netease_common_ui/utils/connectivity_checker.dart';
import 'package:nim_chatkit/chatkit_client_repo.dart';
import 'package:nim_chatkit/chatkit_utils.dart';
import 'package:nim_chatkit/extension.dart';
import 'package:nim_chatkit/im_kit_client.dart';
import 'package:nim_chatkit/im_kit_config_center.dart';
import 'package:nim_chatkit/location.dart';
import 'package:nim_chatkit/manager/ai_user_manager.dart';
import 'package:nim_chatkit/manager/subscription_manager.dart';
import 'package:nim_chatkit/message/message_translation.dart';
import 'package:nim_chatkit/message/message_voice_to_text.dart';
import 'package:nim_chatkit/message/message_revoke_info.dart';
import 'package:nim_chatkit/model/ait/ait_contacts_model.dart';
import 'package:nim_chatkit/model/contact_info.dart';
import 'package:nim_chatkit/repo/chat_message_repo.dart';
import 'package:nim_chatkit/repo/chat_service_observer_repo.dart';
import 'package:nim_chatkit/repo/config_repo.dart';
import 'package:nim_chatkit/service_locator.dart';
import 'package:nim_chatkit/services/contact/contact_provider.dart';
import 'package:nim_chatkit/services/message/chat_message.dart';
import 'package:nim_chatkit/services/message/nim_chat_cache.dart';
import 'package:nim_chatkit/utils/toast_utils.dart';
import 'package:nim_chatkit_ui/helper/chat_message_helper.dart';
import 'package:nim_chatkit_ui/helper/merge_message_helper.dart';
import 'package:nim_chatkit_ui/model/chat_message_antispam_result.dart';
import 'package:nim_chatkit_ui/model/message_reaction.dart';
import 'package:nim_core_v2/nim_core.dart';
import 'package:universal_html/html.dart' as html;
import 'package:uuid/uuid.dart';

import '../chat_kit_client.dart';
import '../helper/chat_message_user_helper.dart';
import '../helper/message_reaction_helper.dart';
import '../l10n/S.dart';
import '../media/audio_player.dart';
import '../model/history_read_position_tracker.dart';
import '../view/chat_kit_message_list/pop_menu/chat_kit_menu_helper.dart';

typedef QuickCommentListLoader
    = Future<NIMResult<Map<String, List<NIMMessageQuickComment>?>>> Function(
  List<NIMMessage> messages,
);
typedef QuickCommentAdder = Future<NIMResult<void>> Function(
  NIMMessage message,
  int index,
);
typedef QuickCommentRemover = Future<NIMResult<void>> Function(
  NIMMessageRefer messageRefer,
  int index,
);
typedef MessageListConnectivityChecker = Future<bool> Function();
typedef MessageReactionConnectivityChecker = Future<bool> Function();

class ChatViewModel extends ChangeNotifier {
  static const String logTag = 'ChatViewModel';
  static const int _quickCommentBatchSize = 20;

  /// 表情快捷回复因网络不可用而未执行。
  static const int messageReactionNetworkUnavailableCode = -10001;

  static final Map<String, List<NIMMessage>> _routePendingNewMessages = {};

  static const String typeState = "typing";

  //默认上下文的取值范围
  static const int aiMessageSize = 30;

  // 用于控制随机性和多样性的程度
  static const double translateTemperature = 0.2;

  // 获取翻译 prompt key
  static const String translatePromptKey = "Language";

  String? _sessionId;

  // 翻译 request id
  String? translationLanguageRequestId;

  // 数字人请求成功code
  int aiUserRequestSuccess = 200;

  // p2p 消息标记已读回执的时间戳
  int markP2PMessageReadReceiptTime = 0;

  //是否展示警告提醒
  bool _showWarningTips = false;

  bool get showWarningTips => _showWarningTips;

  set showWarningTips(bool value) {
    _showWarningTips = value;
    notifyListeners();
  }

  String get sessionId {
    if (_sessionId?.isNotEmpty == true) {
      return _sessionId!;
    }
    _sessionId = ChatKitUtils.getConversationTargetId(conversationId);
    return _sessionId!;
  }

  String? get p2pUserAccId {
    if (conversationType == NIMConversationType.p2p) {
      return _sessionId;
    }
    return null;
  }

  //会话ID
  final String conversationId;

  final NIMConversationType conversationType;

  int _receiptTime = 0;

  int get receiptTime => _receiptTime;

  ///only for p2p
  bool isTyping = false;

  ///当消息列表中的数据少于这个值的时候自动拉取更多消息
  ///用于批量删除和删除回调
  final int _autoFetchMessageSize = 15;

  set receiptTime(int value) {
    if (value <= _receiptTime) {
      return;
    }
    _receiptTime = value;
    notifyListeners();
  }

  bool showReadAck;

  String chatTitle = '';

  //联系人信息，P2P
  ContactInfo? contactInfo;

  //群信息，群组
  NIMTeam? teamInfo;

  bool mute = false;

  // 本端撤回消息 id
  String? revokeMessageId;

  //重新编辑的消息
  RevokedMessageInfo? _reeditMessage;

  RevokedMessageInfo? get reeditMessage => _reeditMessage;

  List<ChatMessage> newMessages = [];

  bool showNewMessage = true;

  /// 页面生命周期内冻结的最早未读消息状态和数量。
  final HistoryReadPositionTracker historyReadPositionTracker =
      HistoryReadPositionTracker();
  int? historyReadPositionCount;
  bool historyReadPositionCountTruncated = false;
  String? _historyReadPositionTargetId;
  int _historyReadPositionLifecycleVersion = 0;
  bool _historyReadPositionLoading = false;

  HistoryReadPositionState get historyReadPositionState =>
      historyReadPositionTracker.state;

  bool get historyReadPositionLoading => _historyReadPositionLoading;

  bool get showHistoryReadPosition =>
      (historyReadPositionState == HistoryReadPositionState.ready ||
          historyReadPositionState == HistoryReadPositionState.locating) &&
      (historyReadPositionCount ?? 0) > 0;

  String get historyReadPositionDisplayCount {
    if (historyReadPositionCountTruncated ||
        (historyReadPositionCount ?? 0) >= 100) {
      return '99+';
    }
    return '${historyReadPositionCount ?? 0}';
  }

  bool _isChatRouteVisible = true;

  @protected
  String get routePendingNewMessageKey => conversationId;

  void setChatRouteVisible(bool visible) {
    _isChatRouteVisible = visible;
    if (!visible && newMessages.isNotEmpty) {
      _cacheRoutePendingNewMessages(
        newMessages.map((message) => message.nimMessage),
      );
    }
  }

  void _upsertPendingNewMessage(ChatMessage message) {
    final index = newMessages.indexWhere(
      (item) => _isSameNIMMessage(item.nimMessage, message.nimMessage),
    );
    if (index >= 0) {
      newMessages[index] = message;
    } else {
      newMessages.add(message);
    }
    newMessages.sort(
      (a, b) => (b.nimMessage.createTime ?? 0) - (a.nimMessage.createTime ?? 0),
    );
  }

  void _cacheRoutePendingNewMessages(Iterable<NIMMessage> messages) {
    final pending = _routePendingNewMessages.putIfAbsent(
      routePendingNewMessageKey,
      () => <NIMMessage>[],
    );
    for (final message in messages) {
      final index = pending.indexWhere(
        (item) => _isSameNIMMessage(item, message),
      );
      if (index >= 0) {
        pending[index] = message;
      } else {
        pending.add(message);
      }
    }
    pending.sort(
      (a, b) => (b.createTime ?? 0) - (a.createTime ?? 0),
    );
  }

  void _removeRoutePendingNewMessages(Iterable<NIMMessage> messages) {
    final pending = _routePendingNewMessages[routePendingNewMessageKey];
    if (pending == null) {
      return;
    }
    pending.removeWhere(
      (cached) => messages.any(
        (message) => _isSameNIMMessage(cached, message),
      ),
    );
    if (pending.isEmpty) {
      clearRoutePendingNewMessages();
    }
  }

  @protected
  void clearRoutePendingNewMessages() {
    _routePendingNewMessages.remove(routePendingNewMessageKey);
  }

  @protected
  void prepareForAnchorLoading({NIMMessage? visibleThrough}) {
    showNewMessage = false;
    if (visibleThrough != null) {
      newMessages.removeWhere(
        (message) => _isMessageCoveredByAnchor(
          message.nimMessage,
          visibleThrough,
        ),
      );
    }
    final pending = _routePendingNewMessages.remove(
      routePendingNewMessageKey,
    );
    if (pending?.isNotEmpty != true) {
      return;
    }
    final messagesToRestore = visibleThrough == null
        ? pending!
        : pending!
            .where(
              (message) => !_isMessageCoveredByAnchor(message, visibleThrough),
            )
            .toList();
    if (messagesToRestore.isNotEmpty) {
      unawaited(_restoreRoutePendingNewMessages(messagesToRestore));
    }
  }

  bool _isMessageCoveredByAnchor(
    NIMMessage message,
    NIMMessage anchor,
  ) {
    if (_isSameNIMMessage(message, anchor)) {
      return true;
    }
    final messageCreateTime = message.createTime;
    final anchorCreateTime = anchor.createTime;
    return messageCreateTime != null &&
        anchorCreateTime != null &&
        messageCreateTime <= anchorCreateTime;
  }

  Future<void> _restoreRoutePendingNewMessages(
    List<NIMMessage> pending,
  ) async {
    final messages = await ChatMessageRepo.fillUserInfo(pending);
    if (_isDisposed) {
      return;
    }
    for (final message in messages) {
      _upsertPendingNewMessage(message);
    }
    unawaited(ensureQuickCommentsLoaded(messages));
    checkAutoTranslateMessages(messages);
    notifyListeners();
  }

  set reeditMessage(RevokedMessageInfo? value) {
    _reeditMessage = value;
    _replyMessage = null;
    //如果被撤回的消息有被回复的消息，则重新编辑时需要显示被回复的消息
    if (value?.replyMsgId?.isNotEmpty == true) {
      NimCore.instance.messageService.getMessageListByIds(
          messageClientIds: [value!.replyMsgId!]).then((value) {
        if (value.data?.isNotEmpty == true) {
          replyMessage = ChatMessage(value.data!.first);
        }
      });
    }
    notifyListeners();
  }

  void resetTyping() {
    isTyping = false;
    notifyListeners();
  }

  ChatMessage? _replyMessage;

  ChatMessage? get replyMessage => _replyMessage;

  set replyMessage(ChatMessage? value) {
    _replyMessage = value;
    notifyListeners();
  }

  bool hasMoreForwardMessages = true;
  bool hasMoreNewerMessages = false;
  bool isLoading = false;
  bool _scrollToLatestAfterLoading = false;
  Future<void>? _messagePagination;

  bool initListener = false;
  static const int messageLimit = 100;

  //是否是多选状态
  bool _isMultiSelected = false;
  bool _isDeletingSelectedMessages = false;

  bool get isMultiSelected => _isMultiSelected;

  //锚点时间
  int? findAnchorDate;

  set isMultiSelected(bool value) {
    _isMultiSelected = value;
    if (!value) {
      _selectedMessages.clear();
    }
    notifyListeners();
  }

  //多选状态下选中的消息
  List<NIMMessage> _selectedMessages = [];

  List<NIMMessage> get selectedMessages => _selectedMessages.toList();

  bool get hasSelectedMessages => _selectedMessages.isNotEmpty;

  ChatUIConfig? chatUIConfig;

  /// Future created when the chat page enters the conversation.
  ///
  /// The page owns this future so rebuilds do not restart the entry flow. It
  /// remains optional for existing callers that create a ChatViewModel
  /// directly.
  final Future<NIMResult<int>>? conversationEntryFuture;

  final QuickCommentListLoader? _quickCommentListLoader;
  final QuickCommentAdder? _quickCommentAdder;
  final QuickCommentRemover? _quickCommentRemover;
  final MessageListConnectivityChecker? _messageListConnectivityChecker;
  final MessageReactionConnectivityChecker? _messageReactionConnectivityChecker;
  final String? Function()? _currentAccountIdProvider;
  final bool _runtimeInitialized;

  ChatViewModel(
    this.conversationId,
    this.conversationType, {
    this.showReadAck = true,
    NIMMessage? anchorMessage,
    this.findAnchorDate,
    this.chatUIConfig,
    this.conversationEntryFuture,
    QuickCommentListLoader? quickCommentListLoader,
    QuickCommentAdder? quickCommentAdder,
    QuickCommentRemover? quickCommentRemover,
    MessageListConnectivityChecker? messageListConnectivityChecker,
    MessageReactionConnectivityChecker? messageReactionConnectivityChecker,
    String? Function()? currentAccountIdProvider,
    @visibleForTesting bool initializeRuntime = true,
  })  : _quickCommentListLoader = quickCommentListLoader,
        _quickCommentAdder = quickCommentAdder,
        _quickCommentRemover = quickCommentRemover,
        _messageListConnectivityChecker = messageListConnectivityChecker,
        _messageReactionConnectivityChecker =
            messageReactionConnectivityChecker,
        _currentAccountIdProvider = currentAccountIdProvider,
        _runtimeInitialized = initializeRuntime {
    if (initializeRuntime) {
      _setNIMMessageListener();
      initData(anchorMessage: anchorMessage);
      //初始化语音播放器
      ChatAudioPlayer.instance.initAudioPlayer();
      showWarningTips = chatUIConfig?.warningWidgetBuilder != null;
      unawaited(_initHistoryReadPosition());
    }
  }

  Future<void> _initHistoryReadPosition() async {
    final lifecycleVersion = _historyReadPositionLifecycleVersion;
    if (!IMKitConfigCenter.enableLastReadPosition ||
        conversationEntryFuture == null) {
      historyReadPositionTracker.initialize(null);
      historyReadPositionCount = null;
      historyReadPositionCountTruncated = false;
      return;
    }
    late final NIMResult<int> entry;
    try {
      entry = await conversationEntryFuture!;
    } catch (_) {
      historyReadPositionTracker.initialize(null);
      historyReadPositionCount = null;
      historyReadPositionCountTruncated = false;
      return;
    }
    if (!_isHistoryReadPositionLifecycleActive(lifecycleVersion)) return;
    if (!entry.isSuccess || entry.data == null || entry.data! < 0) {
      historyReadPositionTracker.initialize(null);
      historyReadPositionCount = null;
      historyReadPositionCountTruncated = false;
      return;
    }
    historyReadPositionTracker.initialize(entry.data);
    final count = await ChatMessageRepo.getLocalUnreadMessageCount(
      conversationId,
      entry.data!,
    );
    if (!_isHistoryReadPositionLifecycleActive(lifecycleVersion)) return;
    if (!count.isSuccess || count.data == null || count.data!.count <= 0) {
      historyReadPositionTracker.initialize(null);
      historyReadPositionCount = 0;
      historyReadPositionCountTruncated = false;
      return;
    }
    historyReadPositionCount = count.data!.count;
    historyReadPositionCountTruncated = count.data!.truncated;
    notifyListeners();
  }

  /// 在消息列表稳定后上报顶部真实消息，用于决定入口是否可见。
  void evaluateHistoryReadPositionTop(
    int createTime, {
    bool hasReachedHistoryStart = false,
  }) {
    if (_isDisposed) return;
    final changed = historyReadPositionTracker.evaluateTopMessage(
      createTime,
      hasReachedHistoryStart: hasReachedHistoryStart,
    );
    if (changed) {
      notifyListeners();
    }
  }

  /// 开始查询最早未读消息，调用方负责完成实际滚动。
  Future<NIMResult<NIMMessage>?> beginHistoryReadPositionLocation() async {
    if (_isDisposed || !historyReadPositionTracker.beginLocation()) {
      return null;
    }
    final lifecycleVersion = _historyReadPositionLifecycleVersion;
    _historyReadPositionTargetId = null;
    _historyReadPositionLoading = true;
    notifyListeners();
    final readTime = historyReadPositionTracker.lastReadTime;
    if (readTime == null) {
      completeHistoryReadPositionLocation(success: false);
      return null;
    }
    final strictMode = await _getMessageListStrictMode();
    if (!_isHistoryReadPositionLifecycleActive(lifecycleVersion)) return null;
    final result = await ChatMessageRepo.getFirstMessageAfterReadTime(
      conversationId,
      readTime,
      enableStrictMode: strictMode,
    );
    if (!_isHistoryReadPositionLifecycleActive(lifecycleVersion)) return result;
    if (!result.isSuccess || result.data == null) {
      completeHistoryReadPositionLocation(success: false);
    } else {
      _historyReadPositionTargetId = _historyReadPositionMessageId(
        result.data!,
      );
    }
    return result;
  }

  /// Starts a location using the current page when it covers the unread edge.
  ///
  /// This path does not show loading because it performs no message query.
  NIMMessage? beginLoadedHistoryReadPositionLocation() {
    if (_isDisposed ||
        historyReadPositionState != HistoryReadPositionState.ready) {
      return null;
    }
    final readTime = historyReadPositionTracker.lastReadTime;
    if (readTime == null) return null;

    final candidates = _messageList
        .map((message) => message.nimMessage)
        .where(
          (message) => ChatMessageRepo.isValidHistoryReadPositionTarget(
            message,
            conversationId,
            readTime,
          ),
        )
        .toList();
    if (candidates.isEmpty) return null;

    final count = historyReadPositionCount;
    final coversUnreadByCount = !historyReadPositionCountTruncated &&
        count != null &&
        count > 0 &&
        candidates.length >= count;
    final coversReadBoundary = !hasMoreForwardMessages ||
        _messageList.any(
          (message) => (message.nimMessage.createTime ?? 0) <= readTime,
        );
    if (!coversUnreadByCount && !coversReadBoundary) return null;

    candidates.sort(
      (a, b) => (a.createTime ?? 0).compareTo(b.createTime ?? 0),
    );
    final target = candidates.first;
    if (!historyReadPositionTracker.beginLocation()) return null;
    _historyReadPositionTargetId = _historyReadPositionMessageId(target);
    _historyReadPositionLoading = false;
    notifyListeners();
    return target;
  }

  /// Stops the progress indicator once the target is ready for scrolling.
  void finishHistoryReadPositionLoading() {
    if (_isDisposed || !_historyReadPositionLoading) return;
    _historyReadPositionLoading = false;
    notifyListeners();
  }

  bool _isHistoryReadPositionLifecycleActive(int lifecycleVersion) {
    return !_isDisposed &&
        lifecycleVersion == _historyReadPositionLifecycleVersion;
  }

  bool isHistoryReadPositionTarget(NIMMessage message) {
    final targetId = _historyReadPositionTargetId;
    if (targetId == null || targetId.isEmpty) return false;
    return _historyReadPositionMessageId(message) == targetId;
  }

  String? _historyReadPositionMessageId(NIMMessage message) {
    final serverId = message.messageServerId;
    if (serverId != null && serverId.isNotEmpty && serverId != '-1') {
      return serverId;
    }
    return message.messageClientId;
  }

  void completeHistoryReadPositionLocation({required bool success}) {
    if (_isDisposed) return;
    final loadingChanged = _historyReadPositionLoading;
    _historyReadPositionLoading = false;
    if (historyReadPositionTracker.completeLocation(success: success)) {
      if (!success) {
        _historyReadPositionTargetId = null;
      }
      notifyListeners();
    } else if (loadingChanged) {
      notifyListeners();
    }
  }

  bool voiceFromSpeaker = false;

  initData({NIMMessage? anchorMessage}) async {
    await initBaseData();
    if (anchorMessage != null) {
      loadMessageWithAnchor(anchorMessage);
    } else if (this.findAnchorDate != null) {
      loadMessageWithAnchorDate(this.findAnchorDate!);
    } else {
      _initFetch();
    }
  }

  @protected
  Future<void> initBaseData({bool updateTitle = true}) async {
    int v = await ConfigRepo.getAudioPlayModel();
    voiceFromSpeaker = v == ConfigRepo.audioPlayOutside;
    _sessionId =
        (await NimCore.instance.conversationIdUtil.conversationTargetId(
      conversationId,
    ))
            .data;
    if (conversationType == NIMConversationType.p2p && _sessionId != null) {
      getIt<ContactProvider>().getContact(_sessionId!).then((value) {
        updateContactInfo(value);

        if (updateTitle) {
          chatTitle = value!.getName();
        }
        if (value?.user.accountId?.isNotEmpty == true) {
          initUserState(value!.user.accountId!);
        }
        notifyListeners();
      });
      ChatMessageRepo.getP2PMessageReceipt(conversationId).then((result) {
        if (result.isSuccess && result.data?.timestamp != null) {
          receiptTime = result.data!.timestamp!;
        }
      });
    } else if (conversationType == NIMConversationType.team &&
        _sessionId != null) {
      ChatMessageRepo.queryTeam(_sessionId!).then((value) {
        if (value.isSuccess) {
          teamInfo = value.data;
          if (updateTitle) {
            chatTitle = value.data!.name;
          }
          NIMChatCache.instance.getMyTeamMember(_sessionId!).then((value) {
            mute = (teamInfo?.chatBannedMode ==
                        NIMTeamChatBannedMode.chatBannedModeBannedNormal &&
                    value?.teamInfo.memberRole ==
                        NIMTeamMemberRole.memberRoleNormal) ||
                teamInfo?.chatBannedMode ==
                    NIMTeamChatBannedMode.chatBannedModeBannedAll;
            notifyListeners();
          });
        }
      });
    }
  }

  ///更新语音消息的播放模式
  void updateVoicePlayModel(bool isVoiceFromSpeaker) async {
    await ConfigRepo.updateAudioPlayMode(
      voiceFromSpeaker
          ? ConfigRepo.audioPlayEarpiece
          : ConfigRepo.audioPlayOutside,
    );
    voiceFromSpeaker = !voiceFromSpeaker;
    //切换后重新初始化
    ChatAudioPlayer.instance.stopAll();
    ChatAudioPlayer.instance.release();
    ChatAudioPlayer.instance.initAudioPlayer();
    notifyListeners();
  }

  ///更新对方的用户信息
  void updateContactInfo(ContactInfo? info) {
    if (contactInfo == null) {
      contactInfo = info;
    } else {
      final isOnline = contactInfo!.isOnline;
      contactInfo = info;
      contactInfo?.isOnline = isOnline;
    }
  }

  void srollToNewMessage({
    bool scrollToEnd = true,
    bool forceRefresh = false,
  }) {
    if (forceRefresh || hasMoreNewerMessages) {
      if (isLoading) {
        _scrollToLatestAfterLoading = true;
        return;
      }
      _startLatestMessageFetch();
      return;
    }
    if (newMessages.isNotEmpty) {
      final insertedMessages = newMessages
          .where(
            (pending) => !_messageList.any(
              (message) => _isSameNIMMessage(
                message.nimMessage,
                pending.nimMessage,
              ),
            ),
          )
          .toList();
      _messageList.insertAll(0, insertedMessages);
      newMessages.clear();
      unawaited(ensureQuickCommentsLoaded(insertedMessages));
      checkAutoTranslateMessages(insertedMessages);
    }
    clearRoutePendingNewMessages();
    showNewMessage = true;
    if (scrollToEnd) {
      _scrollToEnd?.call();
    }
    notifyListeners();
  }

  void _startLatestMessageFetch() {
    _scrollToLatestAfterLoading = false;
    findAnchorDate = null;
    _messageList.clear();
    showNewMessage = true;
    newMessages.clear();
    clearRoutePendingNewMessages();
    _initFetch(scrollToBottom: true);
  }

  bool _startLatestMessageFetchIfRequested() {
    if (_scrollToLatestAfterLoading && !_isDisposed) {
      _startLatestMessageFetch();
      return true;
    }
    return false;
  }

  ///初始化用户在线状态
  void initUserState(String accountId) {
    if (!AIUserManager.instance.isAIUser(accountId)) {
      SubscriptionManager.instance.subscribeUserStatus(
        [accountId],
        onCachedStatusAvailable: (cachedStatuses) {
          for (final user in cachedStatuses) {
            if (user.accountId == contactInfo?.user.accountId) {
              contactInfo?.isOnline = (user.statusType == 1);
              notifyListeners();
            }
          }
        },
      );
    }
  }

  final _VersionedChatMessageList _messageList = _VersionedChatMessageList();

  List<ChatMessage> get messageList => _messageList.toList();

  /// 内部只读访问：避免列表构建时反复复制整表。
  int get messageCount => _messageList.length;

  ChatMessage messageAt(int index) => _messageList[index];

  /// 仅结构/内容变化时递增，供列表层做细粒度订阅。
  int get messageListRevision => _messageList.revision;

  String? get currentAccountId =>
      _currentAccountIdProvider?.call() ?? IMKitClient.account();

  final Map<String, MessageReactionState> _messageReactionStates = {};
  final Map<String, bool> _reactionConfirmedSelections = {};
  final Map<String, int?> _reactionConfirmedCreateTimes = {};
  final Map<String, bool> _reactionDesiredSelections = {};
  final Set<String> _runningReactionOperations = {};
  final Map<String, Map<int, Map<String, bool>>> _reactionOverrides = {};
  final Map<String, List<Completer<NIMResult<void>>>>
      _reactionOperationCompleters = {};
  int _reactionLifecycleVersion = 0;

  ///获取指定消息的表情快捷回复状态
  MessageReactionState getMessageReactionState(NIMMessage message) {
    final identity = MessageReactionHelper.messageIdentity(message);
    return identity == null
        ? MessageReactionState.empty
        : _messageReactionStates[identity] ?? MessageReactionState.empty;
  }

  ///批量加载消息表情快捷回复，已加载和加载中的消息不会重复请求
  Future<void> ensureQuickCommentsLoaded(
    Iterable<ChatMessage> messages,
  ) async {
    if (!IMKitConfigCenter.enableMessageReaction || _isDisposed) {
      return;
    }
    final candidates = <String, ChatMessage>{};
    for (final message in messages) {
      if (!MessageReactionHelper.isSupported(message)) {
        continue;
      }
      final identity =
          MessageReactionHelper.messageIdentity(message.nimMessage);
      if (identity == null) {
        continue;
      }
      final state = _messageReactionStates[identity];
      if (state?.loaded == true || state?.loading == true) {
        continue;
      }
      candidates[identity] = message;
    }
    if (candidates.isEmpty) {
      return;
    }

    final requestVersions = <String, int>{};
    for (final identity in candidates.keys) {
      final current =
          _messageReactionStates[identity] ?? MessageReactionState.empty;
      final version = current.version + 1;
      requestVersions[identity] = version;
      _messageReactionStates[identity] = current.copyWith(
        loading: true,
        version: version,
      );
    }
    notifyListeners();

    final lifecycleVersion = _reactionLifecycleVersion;
    NIMResult<Map<String, List<NIMMessageQuickComment>?>>? failedResult;
    final quickComments = <String, List<NIMMessageQuickComment>?>{};
    try {
      final candidateMessages =
          candidates.values.map((message) => message.nimMessage).toList();
      for (var offset = 0;
          offset < candidateMessages.length;
          offset += _quickCommentBatchSize) {
        final end = min(
          offset + _quickCommentBatchSize,
          candidateMessages.length,
        );
        final batch = candidateMessages.sublist(offset, end);
        final batchResult = await (_quickCommentListLoader?.call(batch) ??
            ChatMessageRepo.getQuickCommentList(batch));
        if (!batchResult.isSuccess) {
          failedResult = batchResult;
          break;
        }
        quickComments.addAll(
          batchResult.data ?? const <String, List<NIMMessageQuickComment>?>{},
        );
      }
    } catch (error) {
      if (_isDisposed || lifecycleVersion != _reactionLifecycleVersion) {
        return;
      }
      for (final entry in requestVersions.entries) {
        final current = _messageReactionStates[entry.key];
        if (current?.version == entry.value) {
          _messageReactionStates[entry.key] = current!.copyWith(
            loading: false,
          );
        }
      }
      _logI('getQuickCommentList threw: $error');
      notifyListeners();
      return;
    }
    if (_isDisposed || lifecycleVersion != _reactionLifecycleVersion) {
      return;
    }
    if (failedResult != null) {
      for (final entry in requestVersions.entries) {
        final current = _messageReactionStates[entry.key];
        if (current?.version == entry.value) {
          _messageReactionStates[entry.key] = current!.copyWith(
            loading: false,
          );
        }
      }
      _logI(
        'getQuickCommentList failed, code=${failedResult.code}, error=${failedResult.errorDetails}',
      );
      notifyListeners();
      return;
    }

    final candidateIdentitiesBySdkKey = <String, String>{};
    for (final entry in candidates.entries) {
      final message = entry.value.nimMessage;
      final clientId = message.messageClientId;
      if (clientId?.isNotEmpty == true) {
        candidateIdentitiesBySdkKey[clientId!] = entry.key;
      }
      final serverId = message.messageServerId;
      if (serverId?.isNotEmpty == true && serverId != '-1') {
        candidateIdentitiesBySdkKey[serverId!] = entry.key;
      }
    }

    final grouped = <String, Map<int, Map<String, int>>>{};
    for (final resultEntry in quickComments.entries) {
      final sdkKeyIdentity = candidateIdentitiesBySdkKey[resultEntry.key];
      for (final comment
          in resultEntry.value ?? const <NIMMessageQuickComment>[]) {
        final refer = comment.messageRefer;
        final referIdentity =
            refer == null ? null : MessageReactionHelper.messageIdentity(refer);
        final identity =
            referIdentity != null && candidates.containsKey(referIdentity)
                ? referIdentity
                : sdkKeyIdentity;
        final index = comment.index;
        final operatorId = comment.operatorId;
        if (identity == null ||
            !candidates.containsKey(identity) ||
            index == null ||
            !MessageReactionConfig.supportedIndexes.contains(index) ||
            operatorId?.isNotEmpty != true) {
          continue;
        }
        final times = grouped
            .putIfAbsent(identity, () => <int, Map<String, int>>{})
            .putIfAbsent(index, () => <String, int>{});
        final time = comment.createTime ?? 0;
        final previous = times[operatorId];
        if (previous == null ||
            previous <= 0 ||
            (time > 0 && time < previous)) {
          times[operatorId!] = time;
        }
      }
    }
    for (final entry in candidates.entries) {
      final current = _messageReactionStates[entry.key];
      if (current == null) {
        continue;
      }
      final summaries = <int, MessageReactionSummary>{};
      for (final summary in grouped[entry.key]?.entries ??
          const <MapEntry<int, Map<String, int>>>[]) {
        summaries[summary.key] = MessageReactionSummary(
          index: summary.key,
          operatorIds: summary.value.keys,
          operatorCreateTimes: summary.value,
        );
      }
      for (final overrideEntry in _reactionOverrides[entry.key]?.entries ??
          const <MapEntry<int, Map<String, bool>>>[]) {
        final oldSummary = summaries[overrideEntry.key];
        final operators = Set<String>.from(
          oldSummary?.operatorIds ?? const <String>{},
        );
        final times = Map<String, int>.from(
          oldSummary?.operatorCreateTimes ?? const <String, int>{},
        );
        for (final operatorOverride in overrideEntry.value.entries) {
          operatorOverride.value
              ? operators.add(operatorOverride.key)
              : operators.remove(operatorOverride.key);
          if (operatorOverride.value) {
            final time = current.summaries[overrideEntry.key]
                ?.operatorCreateTimes[operatorOverride.key];
            if (time != null) times[operatorOverride.key] = time;
          }
        }
        if (operators.isEmpty) {
          summaries.remove(overrideEntry.key);
        } else {
          summaries[overrideEntry.key] = MessageReactionSummary(
            index: overrideEntry.key,
            operatorIds: operators,
            operatorCreateTimes: times,
            pending: current.summaries[overrideEntry.key]?.pending ?? false,
          );
        }
      }
      _messageReactionStates[entry.key] = MessageReactionState(
        summaries: summaries,
        loaded: true,
        version: current.version + 1,
      );
    }
    notifyListeners();
  }

  ///切换当前账号对消息的指定表情快捷回复
  Future<NIMResult<void>> toggleMessageReaction(
    ChatMessage message,
    int index,
  ) async {
    final identity = MessageReactionHelper.messageIdentity(message.nimMessage);
    final accountId = currentAccountId;
    if (!MessageReactionHelper.isSupported(message) ||
        identity == null ||
        accountId?.isNotEmpty != true ||
        !MessageReactionConfig.supportedIndexes.contains(index)) {
      return NIMResult<void>.failure(
        message: 'message reaction is not supported',
      );
    }
    final hasConnectivity =
        await (_messageReactionConnectivityChecker?.call() ??
            haveConnectivity());
    if (!hasConnectivity) {
      return NIMResult<void>.failure(
        code: messageReactionNetworkUnavailableCode,
        message: 'network unavailable',
      );
    }
    if (_isDisposed) {
      return NIMResult<void>.failure(message: 'chat page disposed');
    }
    final operationKey = '$identity:$index';
    final state =
        _messageReactionStates[identity] ?? MessageReactionState.empty;
    final currentSelected = state.summaries[index]?.contains(accountId) == true;
    _reactionConfirmedSelections.putIfAbsent(
      operationKey,
      () => currentSelected,
    );
    _reactionConfirmedCreateTimes.putIfAbsent(
      operationKey,
      () => state.summaries[index]?.operatorCreateTimes[accountId],
    );
    _reactionDesiredSelections[operationKey] = !currentSelected;
    _setSelfReactionSelection(
      identity,
      index,
      accountId!,
      !currentSelected,
      pending: true,
      createTime: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();

    final completer = Completer<NIMResult<void>>();
    _reactionOperationCompleters
        .putIfAbsent(operationKey, () => <Completer<NIMResult<void>>>[])
        .add(completer);
    if (_runningReactionOperations.add(operationKey)) {
      unawaited(_runReactionOperation(
        operationKey,
        identity,
        index,
        message.nimMessage,
        accountId,
      ));
    }
    return completer.future;
  }

  Future<void> _runReactionOperation(
    String operationKey,
    String identity,
    int index,
    NIMMessage message,
    String accountId,
  ) async {
    NIMResult<void> finalResult = NIMResult<void>.success();
    while (!_isDisposed &&
        _reactionDesiredSelections[operationKey] !=
            _reactionConfirmedSelections[operationKey]) {
      final desired = _reactionDesiredSelections[operationKey]!;
      final requestedCreateTime = _messageReactionStates[identity]
          ?.summaries[index]
          ?.operatorCreateTimes[accountId];
      late final NIMResult<void> result;
      try {
        result = desired
            ? await (_quickCommentAdder?.call(message, index) ??
                ChatMessageRepo.addQuickComment(message, index))
            : await (_quickCommentRemover?.call(message, index) ??
                ChatMessageRepo.removeQuickComment(message, index));
      } catch (error) {
        result = NIMResult<void>.failure(message: error.toString());
      }
      if (_isDisposed) {
        return;
      }
      if (!result.isSuccess) {
        finalResult = result;
        final confirmed =
            _reactionConfirmedSelections[operationKey] ?? !desired;
        _reactionDesiredSelections[operationKey] = confirmed;
        _setSelfReactionSelection(
          identity,
          index,
          accountId,
          confirmed,
          pending: false,
          createTime: _reactionConfirmedCreateTimes[operationKey],
        );
        _logI(
          'update quick comment failed, code=${result.code}, error=${result.errorDetails}',
        );
        break;
      }
      _reactionConfirmedSelections[operationKey] = desired;
      _reactionConfirmedCreateTimes[operationKey] = desired
          ? (_reactionConfirmedCreateTimes[operationKey] ?? requestedCreateTime)
          : null;
    }
    if (!_isDisposed) {
      final selected = _reactionConfirmedSelections[operationKey] ?? false;
      _setSelfReactionSelection(
        identity,
        index,
        accountId,
        selected,
        pending: false,
        createTime: _reactionConfirmedCreateTimes[operationKey],
      );
      notifyListeners();
    }
    _runningReactionOperations.remove(operationKey);
    _reactionConfirmedSelections.remove(operationKey);
    _reactionConfirmedCreateTimes.remove(operationKey);
    _reactionDesiredSelections.remove(operationKey);
    final completers = _reactionOperationCompleters.remove(operationKey);
    for (final completer
        in completers ?? const <Completer<NIMResult<void>>>[]) {
      if (!completer.isCompleted) {
        completer.complete(finalResult);
      }
    }
  }

  void _setSelfReactionSelection(
    String identity,
    int index,
    String accountId,
    bool selected, {
    required bool pending,
    required int? createTime,
  }) {
    _recordReactionOverride(identity, index, accountId, selected);
    final current =
        _messageReactionStates[identity] ?? MessageReactionState.empty;
    final summaries = Map<int, MessageReactionSummary>.from(current.summaries);
    final operators = Set<String>.from(
      summaries[index]?.operatorIds ?? const <String>{},
    );
    final times = Map<String, int>.from(
      summaries[index]?.operatorCreateTimes ?? const <String, int>{},
    );
    if (selected && createTime != null) {
      times[accountId] = createTime;
    } else {
      times.remove(accountId);
    }
    selected ? operators.add(accountId) : operators.remove(accountId);
    if (operators.isEmpty) {
      summaries.remove(index);
    } else {
      summaries[index] = MessageReactionSummary(
        index: index,
        operatorIds: operators,
        operatorCreateTimes: times,
        pending: pending,
      );
    }
    _messageReactionStates[identity] = current.copyWith(
      summaries: summaries,
      version: current.version + 1,
    );
  }

  void _recordReactionOverride(
    String identity,
    int index,
    String operatorId,
    bool selected,
  ) {
    _reactionOverrides
        .putIfAbsent(identity, () => <int, Map<String, bool>>{})
        .putIfAbsent(index, () => <String, bool>{})[operatorId] = selected;
  }

  void _handleQuickCommentNotification(
    NIMMessageQuickCommentNotification notification,
  ) {
    if (!IMKitConfigCenter.enableMessageReaction) {
      return;
    }
    final comment = notification.quickComment;
    final refer = comment?.messageRefer;
    if (comment == null ||
        refer == null ||
        refer.conversationId != conversationId ||
        !shouldHandleMessageRefer(refer)) {
      return;
    }
    final target =
        <ChatMessage>[..._messageList, ...newMessages].firstWhereOrNull(
      (message) => MessageReactionHelper.refersToSameMessage(
        message.nimMessage,
        refer,
      ),
    );
    if (target == null) {
      return;
    }
    final identity = MessageReactionHelper.messageIdentity(target.nimMessage);
    final index = comment.index;
    final operatorId = comment.operatorId;
    if (identity == null ||
        index == null ||
        !MessageReactionConfig.supportedIndexes.contains(index) ||
        operatorId?.isNotEmpty != true) {
      return;
    }
    final current =
        _messageReactionStates[identity] ?? MessageReactionState.empty;
    final summaries = Map<int, MessageReactionSummary>.from(current.summaries);
    final oldSummary = summaries[index];
    final operators = Set<String>.from(
      oldSummary?.operatorIds ?? const <String>{},
    );
    final times = Map<String, int>.from(
      oldSummary?.operatorCreateTimes ?? const <String, int>{},
    );
    if (notification.operationType == NIMMessageQuickCommentType.add) {
      operators.add(operatorId!);
      if ((comment.createTime ?? 0) > 0) {
        times[operatorId] = comment.createTime!;
        final operationKey = '$identity:$index';
        if (operatorId == currentAccountId &&
            _reactionConfirmedCreateTimes.containsKey(operationKey)) {
          _reactionConfirmedCreateTimes[operationKey] = comment.createTime;
        }
      }
      _recordReactionOverride(identity, index, operatorId, true);
    } else if (notification.operationType ==
        NIMMessageQuickCommentType.remove) {
      operators.remove(operatorId);
      _recordReactionOverride(identity, index, operatorId!, false);
    } else {
      return;
    }
    if (operators.isEmpty) {
      summaries.remove(index);
    } else {
      summaries[index] = MessageReactionSummary(
        index: index,
        operatorIds: operators,
        operatorCreateTimes: times,
        pending: oldSummary?.pending ?? false,
      );
    }
    _messageReactionStates[identity] = current.copyWith(
      summaries: summaries,
      version: current.version + 1,
    );
    notifyListeners();
  }

  @visibleForTesting
  void handleQuickCommentNotificationForTest(
    NIMMessageQuickCommentNotification notification,
  ) {
    _handleQuickCommentNotification(notification);
  }

  void _removeReactionState(NIMMessageRefer message) {
    final identity = MessageReactionHelper.messageIdentity(message);
    if (identity != null) {
      _messageReactionStates.remove(identity);
      _reactionOverrides.remove(identity);
    }
  }

  final Set<String> _translatingMessageIds = {};

  final Map<String, MessageTranslationState> _messageTranslationStates = {};

  String? _activeManualTranslationMessageId;

  int _manualTranslationSerial = 0;

  final Set<String> _voiceToTextConvertingMessageIds = {};

  final Map<String, MessageVoiceToTextState> _voiceToTextStates = {};

  //收到消息后滚动到最下边的回调
  void Function()? _scrollToEnd;

  /// Captures viewport state before deletion and optionally returns a handler
  /// for the messages removed by that batch.
  void Function(List<NIMMessage>)? Function()?
      captureSelectedMessagesDeleteViewport;

  set scrollToEnd(void Function() scrollToEnd) {
    _scrollToEnd = scrollToEnd;
  }

  NIMMessage? getAnchor(NIMQueryDirection direction) {
    if (_messageList.isEmpty) return null;
    return direction == NIMQueryDirection.asc
        ? _messageList.first.nimMessage
        : _messageList.last.nimMessage;
  }

  set messageList(List<ChatMessage> value) {
    _messageList.replaceAll(value);
    unawaited(ensureQuickCommentsLoaded(value));
    notifyListeners();
  }

  bool isMessageTranslating(NIMMessage message) {
    final messageId = MessageTranslationHelper.messageIdentity(message);
    return messageId.isNotEmpty && _translatingMessageIds.contains(messageId);
  }

  MessageTranslationState? getMessageTranslationState(NIMMessage message) {
    final messageId = MessageTranslationHelper.messageIdentity(message);
    final memoryState =
        messageId.isEmpty ? null : _messageTranslationStates[messageId];
    if (memoryState?.translation?.hidden == true) {
      return memoryState;
    }
    final info = MessageTranslationHelper.parseMessageTranslation(message);
    if (info != null) {
      return MessageTranslationState(translation: info, source: info.source);
    }
    if (messageId.isEmpty) {
      return null;
    }
    return memoryState;
  }

  bool isVoiceToTextConverting(NIMMessage message) {
    final messageId = MessageVoiceToTextHelper.messageIdentity(message);
    return messageId.isNotEmpty &&
        _voiceToTextConvertingMessageIds.contains(messageId);
  }

  MessageVoiceToTextState? getVoiceToTextState(NIMMessage message) {
    final messageId = MessageVoiceToTextHelper.messageIdentity(message);
    final memoryState =
        messageId.isEmpty ? null : _voiceToTextStates[messageId];
    return MessageVoiceToTextHelper.resolveVoiceToTextState(
      message,
      memoryState: memoryState,
    );
  }

  final subscriptions = <StreamSubscription>[];

  @protected
  bool shouldHandleCurrentMessage(NIMMessage message) {
    return message.conversationId == conversationId;
  }

  @protected
  bool shouldHandleMessageRefer(NIMMessageRefer? messageRefer) {
    return messageRefer?.conversationId == conversationId;
  }

  @protected
  Future<void> handleSendMessageResult(
    NIMResult<NIMSendMessageResult> result,
  ) async {
    _handleMessageSendResult(result);
  }

  bool _isFilterMessage(NIMMessage message) {
    if (message.messageType == NIMMessageType.notification &&
        message.attachment is NIMMessageNotificationAttachment) {
      var attachment = message.attachment as NIMMessageNotificationAttachment;
      if (attachment.type == NIMMessageNotificationType.teamUpdateTInfo) {
        // 过滤被邀请人相关通知消息
        // if (attachment.updatedTeamInfo?.agreeMode != null &&
        //     attachment.updatedTeamInfo?.agreeMode != NIMTeamAgreeMode.unknown) {
        //   return true;
        // }
        // // 过滤群信息扩展参数变更通知消息
        // if (attachment.updatedTeamInfo?.serverExtension?.isNotEmpty == true) {
        //   return true;
        // }
      }
    }
    return false;
  }

  void _setNIMMessageListener() {
    if (initListener) return;
    initListener = true;
    _logI('message init listener');
    if (IMKitConfigCenter.enableMessageReaction) {
      subscriptions.add(
        NimCore.instance.messageService.onMessageQuickCommentNotification
            .listen(
          _handleQuickCommentNotification,
        ),
      );
    }
    //new message
    subscriptions.add(
      NimCore.instance.messageService.onReceiveMessages.listen((event) async {
        //非当前视图消息不处理
        if (!event.any(shouldHandleCurrentMessage)) {
          return;
        }
        _logI('receive msg -->> ${event.length}');
        List<NIMMessage> list = event.where((element) {
          return shouldHandleCurrentMessage(element) &&
              element.messageServerId != null &&
              !_isFilterMessage(element);
        }).toList();
        if (list.isNotEmpty) {
          // Cache before filling user data. The current route may be replaced
          // while the asynchronous contact lookup is still running.
          _cacheRoutePendingNewMessages(list);
          var res = await ChatMessageRepo.fillUserInfo(list);
          if (_isDisposed) {
            return;
          }
          if (!_isChatRouteVisible) {
            showNewMessage = false;
          }
          if (!showNewMessage) {
            for (final message in res) {
              _upsertPendingNewMessage(message);
            }
            unawaited(ensureQuickCommentsLoaded(res));
            checkAutoTranslateMessages(res);
            notifyListeners();
            return;
          }
          _removeRoutePendingNewMessages(list);
          //用户数据填充完成后再更新过滤
          //解决非常罕见的在填充数据时，消息状态更新回调，导致消息多一条的问题
          _insertMessages(
            res
                .where((element) => !_updateNimMessage(element.nimMessage))
                .toList(),
            toEnd: false,
          );
          _scrollToEnd?.call();
        }
      }),
    );
    //message status change
    subscriptions.add(
      NimCore.instance.messageService.onSendMessage.listen((msg) {
        //非当前视图消息不处理
        if (!shouldHandleCurrentMessage(msg)) {
          return;
        }
        _logI(
          'onSendMessage ${msg.messageClientId} status change -->> ${msg.sendingState}, ${msg.attachmentUploadState}',
        );
        //多端同步case 处理
        if (!showNewMessage) {
          _insertOrUpdateNewMessage(ChatMessage(msg));
          notifyListeners();
          return;
        }
        if (hasMoreNewerMessages) {
          _messageList.clear();
          _initFetch(scrollToBottom: true);
        } else {
          if (_updateNimMessage(
                    msg,
                    resort:
                        msg.sendingState == NIMMessageSendingState.succeeded,
                  ) ==
                  false &&
              shouldHandleCurrentMessage(msg)) {
            //撤回的本地消息，不插入
            final chatMessage = ChatMessage(msg);
            if (chatMessage.isRevoke) {
              return;
            }
            //如果更新失败则添加
            _insertMessages([ChatMessage(msg)], toEnd: false);
          }
          // 如果是发送中或者发送成功，则滚动到最底部
          if (msg.sendingState == NIMMessageSendingState.sending ||
              msg.sendingState == NIMMessageSendingState.succeeded) {
            _scrollToEnd?.call();
          }
        }
      }),
    );

    subscriptions.add(
      ChatServiceObserverRepo.observeMessageDelete().listen((event) {
        if (event.isNotEmpty) {
          for (var msg in event) {
            if (shouldHandleMessageRefer(msg.messageRefer) &&
                msg.messageRefer?.conversationType == conversationType) {
              _messageList.removeWhere(
                (element) =>
                    element.nimMessage.messageClientId ==
                    msg.messageRefer?.messageClientId,
              );
              _selectedMessages.removeWhere(
                (e) => e.messageClientId == msg.messageRefer?.messageClientId,
              );
              final refer = msg.messageRefer;
              if (refer != null) {
                _removeReactionState(refer);
              }
            }
          }
          if (_messageList.length < _autoFetchMessageSize &&
              hasMoreForwardMessages) {
            fetchMoreMessage(NIMQueryDirection.desc);
          }
          notifyListeners();
        }
      }),
    );

    //昵称更新
    subscriptions.add(
      NIMChatCache.instance.contactInfoNotifier.listen((event) {
        if (conversationType == NIMConversationType.p2p &&
            event.user.accountId == _sessionId) {
          updateContactInfo(event);
          chatTitle = event.getName();
          notifyListeners();
        }
      }),
    );

    if (conversationType == NIMConversationType.team) {
      //team message receipt
      subscriptions.add(
        ChatServiceObserverRepo.observeTeamMessageReceipt().listen((event) {
          _updateTeamReceipts(event);
        }),
      );

      //群信息更新
      subscriptions.add(
        NIMChatCache.instance.teamInfoNotifier.listen((event) {
          if (event.teamId == _sessionId) {
            teamInfo = event;
            chatTitle = event.name;
            mute = (teamInfo?.chatBannedMode ==
                        NIMTeamChatBannedMode.chatBannedModeBannedNormal &&
                    NIMChatCache.instance.myTeamRole() ==
                        NIMTeamMemberRole.memberRoleNormal) ||
                teamInfo?.chatBannedMode ==
                    NIMTeamChatBannedMode.chatBannedModeBannedAll;
            notifyListeners();
          }
        }),
      );

      //群成员更新
      subscriptions.add(
        NIMChatCache.instance.teamMembersNotifier.listen((event) {
          if (event.first.teamInfo.teamId == _sessionId) {
            for (var member in event) {
              if (member.teamInfo.accountId == IMKitClient.account()) {
                mute = (teamInfo?.chatBannedMode ==
                            NIMTeamChatBannedMode.chatBannedModeBannedNormal &&
                        NIMChatCache.instance.myTeamRole() ==
                            NIMTeamMemberRole.memberRoleNormal) ||
                    teamInfo?.chatBannedMode ==
                        NIMTeamChatBannedMode.chatBannedModeBannedAll;
              }
            }
          }
        }),
      );
    } else if (conversationType == NIMConversationType.p2p) {
      //p2p message receipt
      subscriptions.add(
        ChatServiceObserverRepo.observeMessageReceipt().listen((event) {
          updateP2PReceipt(event);
        }),
      );

      subscriptions.add(
        ChatServiceObserverRepo.observeCustomNotification().listen((
          notifications,
        ) {
          notifications.forEach((notification) {
            if (notification.senderId != _sessionId ||
                notification.conversationType != NIMConversationType.p2p) {
              return;
            }
            var content = notification.content;
            if (content?.isNotEmpty == true) {
              Map<String, dynamic> options = jsonDecode(content!);
              if (options[typeState] == 1) {
                isTyping = true;
              } else {
                isTyping = false;
              }
              notifyListeners();
            }
          });
        }),
      );

      subscriptions.add(
        NimCore.instance.subscriptionService.onUserStatusChanged.listen((
          List<NIMUserStatus> userList,
        ) {
          for (final user in userList) {
            if (user.accountId == contactInfo?.user.accountId) {
              contactInfo?.isOnline = (user.statusType == 1);
              notifyListeners();
            }
          }
        }),
      );
    }

    //监听消息修改
    subscriptions.add(
      ChatServiceObserverRepo.observeModifyMessage().listen((msgList) {
        _logI('received modifyMessage notify and save a local message');
        // 将 msgList 转换为 Map<messageId, Message>
        final msgMap = {for (var msg in msgList) msg.messageClientId: msg};
        // 生成新列表：存在则替换，否则保留原元素
        List<ChatMessage> updatedList = messageList.map((msg) {
          if (msgMap.containsKey(msg.nimMessage.messageClientId)) {
            msg.nimMessage = msgMap[msg.nimMessage.messageClientId!]!;
          }
          return msg;
        }).toList();
        _messageList.replaceAll(updatedList);
        //新消息列表，如果有更新则更新
        List<ChatMessage> updatedNewList = newMessages.map((msg) {
          if (msgMap.containsKey(msg.nimMessage.messageClientId)) {
            msg.nimMessage = msgMap[msg.nimMessage.messageClientId!]!;
          }
          return msg;
        }).toList();
        newMessages = updatedNewList;
        notifyListeners();
      }),
    );

    //监听消息撤回
    subscriptions.add(
      ChatServiceObserverRepo.observeRevokeMessage().listen((messages) {
        _logI('received revokeMessage notify and save a local message');
        messages.forEach((e) {
          if (shouldHandleMessageRefer(e.messageRefer)) {
            _onMessageRevokedNotify(e);
          }
        });
      }),
    );

    //监听Pin消息变化
    subscriptions.add(
      NIMChatCache.instance.pinnedMessagesNotifier.listen((event) {
        Alog.d(tag: 'ChatViewModel', content: 'pinnedMessagesNotifier $event');
        event = event as PinMessageEvent;
        if (event.notification?.pinState == NIMMessagePinState.notPinned &&
            event.notification?.pin != null) {
          _updateMessagePin(event.notification!.pin!, delete: true);
        } else if (event.type == PinEventType.init) {
          var resetPin = false;
          for (var message in messageList) {
            if (message.pinOption != null) {
              message.pinOption = null;
              resetPin = true;
            }
          }
          if (resetPin) {
            _messageList.touch();
          }
          for (var pin in event.pinMessages) {
            _updateMessagePin(pin);
          }
        } else if (event.notification?.pin != null) {
          _updateMessagePin(event.notification!.pin!);
        }
      }),
    );
  }

  void _insertOrUpdateNewMessage(ChatMessage message) {
    int indexShowMessages = _messageList.indexWhere(
      (m) => m.nimMessage.messageClientId == message.nimMessage.messageClientId,
    );
    if (indexShowMessages >= 0) {
      _messageList[indexShowMessages] = message;
      unawaited(ensureQuickCommentsLoaded(<ChatMessage>[message]));
      notifyListeners();
      return;
    }

    //本地消息，不添加
    if (message.nimMessage.messageServerId?.isNotEmpty != true) {
      return;
    }

    int index = newMessages.indexWhere(
      (m) => m.nimMessage.messageClientId == message.nimMessage.messageClientId,
    );
    if (index >= 0) {
      newMessages[index] = message;
    } else {
      int indexInsert = newMessages.indexWhere(
        (m) => m.nimMessage.createTime! <= message.nimMessage.createTime!,
      );
      if (indexInsert >= 0) {
        newMessages.insert(indexInsert, message);
      } else {
        newMessages.insert(0, message);
      }
    }
    unawaited(ensureQuickCommentsLoaded(<ChatMessage>[message]));
  }

  void _onMessageRevokedNotify(
    NIMMessageRevokeNotification notification,
  ) async {
    final clientId = notification.messageRefer?.messageClientId;
    if (clientId != null &&
        clientId == revokeMessageId &&
        notification.revokeAccountId == IMKitClient.account()) {
      return;
    }
    final revokedRefer = notification.messageRefer;
    if (revokedRefer != null) {
      _removeReactionState(revokedRefer);
    }
    final localMessage =
        await ChatKitClientRepo.instance.onMessageRevokedNotify(
      notification,
      S.of().chatMessageHaveBeenRevoked,
    );
    NIMMessage? replacementMsg;
    if (localMessage.isSuccess && localMessage.data != null) {
      replacementMsg = localMessage.data!;
    } else if (kIsWeb) {
      // Web 端不支持 insertMessageToLocal，直接在内存中构造撤回提示消息
      final tipsMsgResult = await MessageCreator.createTextMessage(
        S.of().chatMessageHaveBeenRevoked,
      );
      if (tipsMsgResult.isSuccess && tipsMsgResult.data != null) {
        final tipsMsg = tipsMsgResult.data!;
        tipsMsg.localExtension = jsonEncode({
          ChatMessage.keyRevokeMsg: true,
        });
        tipsMsg.isSelf =
            notification.messageRefer?.senderId == IMKitClient.account();
        replacementMsg = tipsMsg;
      }
    }
    if (replacementMsg != null) {
      int pos = _messageList.indexWhere(
        (e) =>
            e.nimMessage.messageClientId ==
            notification.messageRefer?.messageClientId,
      );
      if (pos >= 0) {
        _messageList[pos] = ChatMessage(replacementMsg);
        _selectedMessages.removeWhere(
          (element) =>
              element.messageClientId ==
              notification.messageRefer?.messageClientId,
        );
        notifyListeners();
        return;
      }
      int posNew = newMessages.indexWhere(
        (e) =>
            e.nimMessage.messageClientId ==
            notification.messageRefer?.messageClientId,
      );
      if (posNew >= 0) {
        newMessages[posNew] = ChatMessage(replacementMsg);
        notifyListeners();
      }
    }
  }

  ///将消息插入列表，确保插入后的消息新消息在前，
  ///[toEnd] true:插入到最后，false:插入到最前
  void _insertMessages(List<ChatMessage> messages, {bool toEnd = true}) {
    if (messages.isEmpty) {
      return;
    }
    //如果第一条比最后一条旧，则反转,确保最新的消息在最前
    bool needReverse = messages.first.nimMessage.createTime! <
        messages.last.nimMessage.createTime!;
    if (needReverse) {
      messages = messages.reversed.toList();
    }
    if (_messageList.isEmpty) {
      _messageList.addAll(messages);
    } else {
      //获取第一条，结果为最新的消息
      var lastMsg = messages.first;
      var index = 0;
      if (toEnd) {
        //如果最新消息比消息列表中最后一条消息还要旧，则插入到最后
        if (lastMsg.nimMessage.createTime! <
            _messageList.last.nimMessage.createTime!) {
          index = _messageList.length;
        } else {
          //则从后遍历，插入到比自己新的消息之后的位置
          for (int i = _messageList.length - 1; i >= 0; i--) {
            //找到第一条比最新的消息更新的消息，插入到该消息后面
            if (lastMsg.nimMessage.createTime! <
                _messageList[i].nimMessage.createTime!) {
              index = i + 1;
              break;
            }
          }
        }
      } else if (lastMsg.nimMessage.createTime! <
          _messageList.first.nimMessage.createTime!) {
        //如果消息列表中的第一条消息比最新消息新，则从前遍历，插入到比自己旧的消息之前的位置
        for (int i = 0; i < _messageList.length; i++) {
          //找到第一条比最新的消息旧的消息，插入到该消息前面
          if (lastMsg.nimMessage.createTime! >
              _messageList[i].nimMessage.createTime!) {
            index = i;
            break;
          }
        }
      }

      _logD('insert message at $index to end:$toEnd');
      _messageList.insertAll(index, messages);
      _messageList.sort(
        (a, b) => b.nimMessage.createTime! - a.nimMessage.createTime!,
      );
    }
    if (_isDisposed) return;
    unawaited(ensureQuickCommentsLoaded(messages));
    notifyListeners();
    checkAutoTranslateMessages(messages);
  }

  Future<void> translateMessage(
    ChatMessage message, {
    MessageTranslationSource source = MessageTranslationSource.manual,
  }) async {
    if (!IMKitClient.enableMessageTranslation) {
      return;
    }
    final nimMessage = message.nimMessage;
    final text = nimMessage.text?.trim();
    if (nimMessage.messageType != NIMMessageType.text ||
        text?.isNotEmpty != true) {
      return;
    }
    final translationContent =
        MessageTranslationHelper.buildTextTranslationContent(
      nimMessage.text!,
      serverExtension: nimMessage.serverExtension,
    );
    final translatableParts = translationContent.translatableParts;
    if (translatableParts.isEmpty) {
      return;
    }
    final messageId = MessageTranslationHelper.messageIdentity(nimMessage);
    if (messageId.isEmpty || _translatingMessageIds.contains(messageId)) {
      return;
    }
    final targetLanguage = await ConfigRepo.getMessageTranslateTargetLanguage();
    final existing = MessageTranslationHelper.parseMessageTranslation(
      nimMessage,
    );
    final existingMemoryState = _messageTranslationStates[messageId];
    if (existing != null &&
        existing.text.isNotEmpty &&
        existing.targetLanguage == targetLanguage) {
      if (existing.hidden) {
        await _saveMessageTranslation(
          nimMessage,
          existing.copyWith(hidden: false),
          messageId,
          existing.source,
        );
        if (!_isDisposed) {
          notifyListeners();
        }
      }
      return;
    }
    if (existingMemoryState?.translation?.text.isNotEmpty == true &&
        existingMemoryState?.translation?.targetLanguage == targetLanguage) {
      final memoryTranslation = existingMemoryState!.translation!;
      if (memoryTranslation.hidden) {
        await _saveMessageTranslation(
          nimMessage,
          memoryTranslation.copyWith(hidden: false),
          messageId,
          memoryTranslation.source,
        );
        if (!_isDisposed) {
          notifyListeners();
        }
      }
      return;
    }
    final isManual = source == MessageTranslationSource.manual;
    var manualSerial = _manualTranslationSerial;
    if (isManual) {
      final previousMessageId = _activeManualTranslationMessageId;
      if (previousMessageId?.isNotEmpty == true &&
          previousMessageId != messageId) {
        _translatingMessageIds.remove(previousMessageId);
        _messageTranslationStates.remove(previousMessageId);
      }
      _activeManualTranslationMessageId = messageId;
      manualSerial = ++_manualTranslationSerial;
    }
    if (isManual && manualSerial != _manualTranslationSerial) {
      return;
    }
    if (!await haveConnectivity()) {
      if (isManual && manualSerial == _manualTranslationSerial) {
        _activeManualTranslationMessageId = null;
      }
      return;
    }
    if (isManual && manualSerial != _manualTranslationSerial) {
      return;
    }
    _translatingMessageIds.add(messageId);
    _messageTranslationStates.remove(messageId);
    notifyListeners();
    try {
      final translatedParts = <String>[];
      String? sourceLanguage;
      var resolvedTargetLanguage = targetLanguage;
      for (final part in translatableParts) {
        final result = await NimCore.instance.messageService.translateText(
          params: NIMTextTranslateParams(
            text: part.textToTranslate,
            targetLanguage: targetLanguage,
          ),
          config: NIMTranslatorConfig(strictMode: false),
        );
        if (_isDisposed ||
            (isManual && manualSerial != _manualTranslationSerial)) {
          return;
        }
        final translatedPart = result.data?.translatedText?.trim();
        if (!result.isSuccess || translatedPart?.isNotEmpty != true) {
          _setMessageTranslationFailed(messageId, source);
          return;
        }
        translatedParts.add(translatedPart!);
        sourceLanguage ??= result.data?.sourceLanguage;
        if (result.data?.targetLanguage?.isNotEmpty == true) {
          resolvedTargetLanguage = result.data!.targetLanguage!;
        }
      }
      final translatedText = translationContent.combine(translatedParts).trim();
      if (translatedText.isEmpty) {
        _setMessageTranslationFailed(messageId, source);
        return;
      }
      final info = MessageTranslationInfo(
        targetLanguage: resolvedTargetLanguage,
        sourceLanguage: sourceLanguage,
        text: translatedText,
        translatedAt: DateTime.now().millisecondsSinceEpoch,
        source: source,
      );
      await _saveMessageTranslation(nimMessage, info, messageId, source);
    } catch (e) {
      Alog.e(
        tag: logTag,
        moduleName: 'message translation',
        content: 'translate message failed: $e',
      );
      if (!_isDisposed &&
          (!isManual || manualSerial == _manualTranslationSerial)) {
        _setMessageTranslationFailed(messageId, source);
      }
    } finally {
      if (!_isDisposed) {
        _translatingMessageIds.remove(messageId);
        if (isManual && manualSerial == _manualTranslationSerial) {
          _activeManualTranslationMessageId = null;
        }
        notifyListeners();
      }
    }
  }

  Future<void> voiceToTextMessage(ChatMessage message) async {
    if (!IMKitClient.enableVoiceToText) {
      return;
    }
    final nimMessage = message.nimMessage;
    if (nimMessage.messageType != NIMMessageType.audio) {
      return;
    }
    final messageId = MessageVoiceToTextHelper.messageIdentity(nimMessage);
    if (messageId.isEmpty ||
        _voiceToTextConvertingMessageIds.contains(messageId)) {
      return;
    }
    final existingMemoryState = _voiceToTextStates[messageId];
    if (existingMemoryState?.voiceToText?.isValid == true) {
      return;
    }
    final attachment = nimMessage.attachment;
    if (attachment is! NIMMessageAudioAttachment) {
      ChatUIToast.show(S.of().chatMessageVoiceToTextFailed);
      return;
    }
    final voicePath = attachment.path?.trim();
    final voiceUrl = attachment.url?.trim();
    if (voicePath?.isNotEmpty != true && voiceUrl?.isNotEmpty != true) {
      ChatUIToast.show(S.of().chatMessageVoiceToTextFailed);
      return;
    }
    if (!await haveConnectivity()) {
      return;
    }
    _voiceToTextConvertingMessageIds.add(messageId);
    _voiceToTextStates.remove(messageId);
    notifyListeners();
    try {
      final result = await NimCore.instance.messageService.voiceToText(
        params: NIMVoiceToTextParams(
          voicePath: voicePath?.isNotEmpty == true ? voicePath : null,
          voiceUrl: voiceUrl,
          duration: attachment.duration,
        ),
      );
      if (_isDisposed) {
        return;
      }
      final text = result.data?.trim();
      if (!result.isSuccess || text?.isNotEmpty != true) {
        ChatUIToast.show(S.of().chatMessageVoiceToTextFailed);
        return;
      }
      final info = MessageVoiceToTextInfo(
        text: text!,
        convertedAt: DateTime.now().millisecondsSinceEpoch,
        source: 'manual',
      );
      _saveVoiceToText(info, messageId);
    } catch (e) {
      Alog.e(
        tag: logTag,
        moduleName: 'voice to text',
        content: 'voice to text failed: $e',
      );
      if (!_isDisposed) {
        ChatUIToast.show(S.of().chatMessageVoiceToTextFailed);
      }
    } finally {
      if (!_isDisposed) {
        _voiceToTextConvertingMessageIds.remove(messageId);
        notifyListeners();
      }
    }
  }

  void _saveVoiceToText(
    MessageVoiceToTextInfo info,
    String messageId,
  ) {
    if (_isDisposed) {
      return;
    }
    _voiceToTextStates[messageId] = MessageVoiceToTextState(
      voiceToText: info,
    );
  }

  Future<void> _saveMessageTranslation(
    NIMMessage message,
    MessageTranslationInfo info,
    String messageId,
    MessageTranslationSource source,
  ) async {
    if (_isDisposed) {
      return;
    }
    final localExtension = MessageTranslationHelper.mergeMessageTranslation(
      message.localExtension,
      info,
    );
    if (kIsWeb) {
      _messageTranslationStates[messageId] = MessageTranslationState(
        translation: info,
        source: source,
      );
      return;
    }
    final result =
        await NimCore.instance.messageService.updateMessageLocalExtension(
      message: message,
      localExtension: localExtension,
    );
    if (_isDisposed) {
      return;
    }
    if (!result.isSuccess) {
      _setMessageTranslationFailed(messageId, source);
      return;
    }
    final updatedMessage = result.data ?? message;
    updatedMessage.localExtension = localExtension;
    _messageTranslationStates[messageId] = MessageTranslationState(
      translation: info,
      source: source,
    );
    _replaceMessageById(updatedMessage);
  }

  Future<void> hideMessageTranslation(ChatMessage message) async {
    final nimMessage = message.nimMessage;
    final messageId = MessageTranslationHelper.messageIdentity(nimMessage);
    final info = getMessageTranslationState(nimMessage)?.translation;
    if (messageId.isEmpty || info == null || info.hidden) {
      return;
    }
    final hiddenInfo = info.copyWith(hidden: true);
    if (kIsWeb) {
      _messageTranslationStates[messageId] = MessageTranslationState(
        translation: hiddenInfo,
        source: hiddenInfo.source,
      );
      notifyListeners();
      return;
    }
    final localExtension = MessageTranslationHelper.mergeMessageTranslation(
      nimMessage.localExtension,
      hiddenInfo,
    );
    final result =
        await NimCore.instance.messageService.updateMessageLocalExtension(
      message: nimMessage,
      localExtension: localExtension,
    );
    if (_isDisposed || !result.isSuccess) {
      return;
    }
    final updatedMessage = result.data ?? nimMessage;
    updatedMessage.localExtension = localExtension;
    _messageTranslationStates[messageId] = MessageTranslationState(
      translation: hiddenInfo,
      source: hiddenInfo.source,
    );
    _replaceMessageById(updatedMessage);
    notifyListeners();
  }

  Future<void> forwardTranslatedText(
    String text,
    String conversationId, {
    String? postScript,
  }) async {
    final result = await MessageCreator.createTextMessage(text);
    if (!result.isSuccess || result.data == null) {
      return;
    }
    forwardMessage(
      result.data!,
      conversationId,
      postScript: postScript,
    );
  }

  void _replaceMessageById(NIMMessage message) {
    var changed = false;
    for (var chatMessage in _messageList) {
      if (_isSameNIMMessage(chatMessage.nimMessage, message)) {
        chatMessage.nimMessage = message;
        changed = true;
      }
    }
    for (var chatMessage in newMessages) {
      if (_isSameNIMMessage(chatMessage.nimMessage, message)) {
        chatMessage.nimMessage = message;
      }
    }
    if (changed) {
      _messageList.touch();
    }
  }

  bool _isSameNIMMessage(NIMMessage first, NIMMessage second) {
    final firstServerId = first.messageServerId;
    final secondServerId = second.messageServerId;
    if (firstServerId?.isNotEmpty == true &&
        firstServerId != '-1' &&
        secondServerId?.isNotEmpty == true &&
        secondServerId != '-1') {
      return firstServerId == secondServerId;
    }
    return first.messageClientId == second.messageClientId;
  }

  void _setMessageTranslationFailed(
    String messageId,
    MessageTranslationSource source,
  ) {
    _messageTranslationStates[messageId] = MessageTranslationState(
      failed: true,
      source: source,
    );
  }

  Future<void> checkAutoTranslateMessages([List<ChatMessage>? messages]) async {
    if (!IMKitClient.enableMessageTranslation) {
      return;
    }
    final autoTranslate = await ConfigRepo.getMessageAutoTranslate();
    if (!autoTranslate) {
      return;
    }
    final enabledAt = await ConfigRepo.getMessageAutoTranslateEnabledAt();
    if (enabledAt <= 0) {
      return;
    }
    final candidates = messages ?? _messageList;
    for (final message in candidates) {
      if (!_shouldAutoTranslateMessage(message.nimMessage, enabledAt)) {
        continue;
      }
      await translateMessage(
        message,
        source: MessageTranslationSource.auto,
      );
    }
  }

  bool _shouldAutoTranslateMessage(NIMMessage message, int enabledAt) {
    final text = message.text?.trim();
    final messageId = MessageTranslationHelper.messageIdentity(message);
    return messageId.isNotEmpty &&
        !_translatingMessageIds.contains(messageId) &&
        _messageTranslationStates[messageId]?.failed != true &&
        _messageTranslationStates[messageId]?.translation == null &&
        MessageTranslationHelper.parseMessageTranslation(message) == null &&
        message.messageType == NIMMessageType.text &&
        text?.isNotEmpty == true &&
        ChatKitMenuHelper.isSelf(message) != true &&
        message.createTime != null &&
        message.createTime! > enabledAt &&
        (!ChatMessageHelper.isReceivedMessageFromAi(message) ||
            ChatMessageHelper.isReceivedMessageFromRobot(message));
  }

  void sendInputNotification(bool isTyping) {
    Map<String, dynamic> content = {typeState: isTyping ? 1 : 0};
    var json = jsonEncode(content);
    var params = NIMSendCustomNotificationParams(
      notificationConfig: NIMNotificationConfig(
        unreadEnabled: false,
        offlineEnabled: false,
      ),
      pushConfig: NIMNotificationPushConfig(pushEnabled: false),
    );
    ChatMessageRepo.sendCustomNotification(conversationId, json, params);
  }

  void _initFetch({bool scrollToBottom = false}) async {
    _logI('initFetch -->>');
    clearRoutePendingNewMessages();
    hasMoreForwardMessages = true;
    hasMoreNewerMessages = false;
    _fetchMoreMessage(
      limit: messageLimit,
      anchor: null,
      init: true,
      scrollToBottomAfterFetch: scrollToBottom,
    );
  }

  /// Resolves the full message represented by a message reference.
  Future<NIMResult<NIMMessage>> getMessageByRefer(
    NIMMessageRefer messageRefer,
  ) {
    return ChatMessageRepo.getMessageByRefer(messageRefer);
  }

  void loadMessageWithAnchor(NIMMessage anchor) {
    _logI('initFetch -->> anchor:${anchor.text}');
    // Historical navigation positions the list away from the latest message.
    // Keep later messages in the pending list so the user gets the new-message
    // prompt instead of being scrolled away from the selected message.
    prepareForAnchorLoading(visibleThrough: anchor);
    hasMoreForwardMessages = true;
    hasMoreNewerMessages = true;
    // 历史记录返回原聊天页时，各端都需要触发动态定位。
    findAnchorDate = anchor.createTime?.toInt();
    unawaited(_fetchMessageListBothDirect(anchor));
  }

  /// 为历史阅读位置入口加载目标消息，并返回目标是否可以进入列表。
  ///
  /// 旧的路由锚点调用仍可使用 [loadMessageWithAnchor] 并忽略完成结果。
  Future<bool> loadHistoryReadPositionAnchor(NIMMessage anchor) async {
    if (_messageList.any(
      (message) => message.nimMessage.isSameMessage(anchor),
    )) {
      return true;
    }
    prepareForAnchorLoading();
    hasMoreForwardMessages = true;
    hasMoreNewerMessages = true;
    return _fetchMessageListBothDirect(anchor);
  }

  void loadMessageWithAnchorDate(int date) async {
    _logI('initFetch -->> anchor date:$date');
    prepareForAnchorLoading();
    findAnchorDate = date;
    hasMoreForwardMessages = true;
    hasMoreNewerMessages = true;
    _fetchMessageListBothDirectByAnchorDate(date);
  }

  /// 滚动完成后清除定位锚点，防止 build 循环触发滚动
  void clearFindAnchorDate() {
    if (findAnchorDate != null) {
      findAnchorDate = null;
      notifyListeners();
    }
  }

  Future<bool> _getMessageListStrictMode() async {
    try {
      return await (_messageListConnectivityChecker?.call() ??
          haveConnectivity(showToast: false));
    } catch (error) {
      _logI('check connectivity before fetching messages failed: $error');
      return false;
    }
  }

  void _fetchMessageListBothDirectByAnchorDate(int anchorDate) async {
    _logI('_fetchMessageListBothDirectByAnchorDate');

    isLoading = true;

    bool haveClean = false;

    final optionNewer = NIMMessageListOption(
      conversationId: conversationId,
      limit: (messageLimit / 2).toInt(),
      direction: NIMQueryDirection.asc,
      beginTime: anchorDate,
      strictMode: await _getMessageListStrictMode(),
    );
    final newerMsgs = await ChatMessageRepo.getMessageListEx(
      optionNewer,
      enablePin: IMKitClient.enablePin,
      addUserInfo: true,
    );

    if (newerMsgs.isSuccess) {
      if (!haveClean) {
        _messageList.clear();
        haveClean = true;
      }
      hasMoreNewerMessages =
          (newerMsgs.data?.length ?? 0) >= (messageLimit / 2).toInt();
      if (newerMsgs.data?.isNotEmpty == true) {
        _messageList.addAll(newerMsgs.data!);
      }
    }

    final optionOlder = NIMMessageListOption(
      conversationId: conversationId,
      limit: (messageLimit / 2).toInt(),
      direction: NIMQueryDirection.desc,
      endTime: anchorDate,
      strictMode: await _getMessageListStrictMode(),
    );
    final olderMsgs = await ChatMessageRepo.getMessageListEx(
      optionOlder,
      enablePin: IMKitClient.enablePin,
      addUserInfo: true,
    );
    if (olderMsgs.isSuccess) {
      if (!haveClean) {
        _messageList.clear();
        haveClean = true;
      }
      hasMoreForwardMessages =
          (olderMsgs.data?.length ?? 0) >= (messageLimit / 2).toInt();
      if (olderMsgs.data?.isNotEmpty == true) {
        _messageList.addAll(olderMsgs.data!);
      }
    }

    isLoading = false;
    _messageList.sort(
      (a, b) => (b.nimMessage.createTime ?? 0) - (a.nimMessage.createTime ?? 0),
    );
    if (_messageList.isNotEmpty &&
        _messageList.last.nimMessage.createTime! > anchorDate) {
      this.findAnchorDate = _messageList.last.nimMessage.createTime!;
    }
    if (_startLatestMessageFetchIfRequested()) return;
    unawaited(ensureQuickCommentsLoaded(_messageList));
    notifyListeners();
    checkAutoTranslateMessages();
  }

  Future<bool> _fetchMessageListBothDirect(NIMMessage anchor) async {
    _logI('fetchMessageListBothDirect');

    isLoading = true;

    // Keep the searched message while loading both sides. An empty or failed
    // page request must not remove the only message that can be located.
    _messageList.clear();
    final anchorMessage = ChatMessage(anchor);
    _messageList.add(anchorMessage);

    if (anchor.senderId?.isNotEmpty == true) {
      unawaited(() async {
        try {
          final contact = await getIt<ContactProvider>().getContact(
            anchor.senderId!,
            needFriend: false,
          );
          anchorMessage.fromUser = contact?.user;
          if (!_isDisposed && !isLoading) {
            notifyListeners();
          }
        } catch (_) {}
      }());
    }

    final optionNewer = NIMMessageListOption(
      conversationId: conversationId,
      limit: (messageLimit / 2).toInt(),
      direction: NIMQueryDirection.asc,
      strictMode: await _getMessageListStrictMode(),
      anchorMessage: anchor,
    );
    final newerMsgs = await ChatMessageRepo.getMessageList(
      optionNewer,
      enablePin: IMKitClient.enablePin,
      addUserInfo: true,
    );
    if (_isDisposed) return false;

    if (newerMsgs.isSuccess) {
      hasMoreNewerMessages =
          (newerMsgs.data?.length ?? 0) >= (messageLimit / 2).toInt();
      if (newerMsgs.data?.isNotEmpty == true) {
        _messageList.addAll(
          newerMsgs.data!.where(
            (message) => !message.nimMessage.isSameMessage(anchor),
          ),
        );
      }
    }

    List<NIMMessagePin> pinRes = NIMChatCache.instance.pinnedMessages;
    if (pinRes.isNotEmpty) {
      var pinList = pinRes;
      anchorMessage.pinOption = pinList.firstWhereOrNull(
        (pin) => _isSameMessage(anchorMessage.nimMessage, pin),
      );
    }

    final optionOlder = NIMMessageListOption(
      conversationId: conversationId,
      limit: (messageLimit / 2).toInt(),
      direction: NIMQueryDirection.desc,
      strictMode: await _getMessageListStrictMode(),
      anchorMessage: anchor,
    );
    final olderMsgs = await ChatMessageRepo.getMessageList(
      optionOlder,
      enablePin: IMKitClient.enablePin,
      addUserInfo: true,
    );
    if (_isDisposed) return false;
    if (olderMsgs.isSuccess) {
      hasMoreForwardMessages =
          (olderMsgs.data?.length ?? 0) >= (messageLimit / 2).toInt();
      if (olderMsgs.data?.isNotEmpty == true) {
        _messageList.addAll(
          olderMsgs.data!.where(
            (message) => !message.nimMessage.isSameMessage(anchor),
          ),
        );
      }
    }

    isLoading = false;
    _messageList.sort(
      (a, b) => (b.nimMessage.createTime ?? 0) - (a.nimMessage.createTime ?? 0),
    );

    if (_startLatestMessageFetchIfRequested()) return false;
    unawaited(ensureQuickCommentsLoaded(_messageList));
    notifyListeners();
    checkAutoTranslateMessages();
    return newerMsgs.isSuccess || olderMsgs.isSuccess;
  }

  void fetchMoreMessage(NIMQueryDirection direction) {
    if (isLoading || _isDeletingSelectedMessages) return;
    final pagination = _fetchMoreMessage(
      anchor: getAnchor(direction),
      direction: direction,
      limit: messageLimit,
    );
    _messagePagination = pagination.whenComplete(() {
      _messagePagination = null;
    });
  }

  Future<void> _fetchMoreMessage({
    NIMMessage? anchor,
    required int limit,
    NIMQueryDirection direction = NIMQueryDirection.desc,
    bool init = false,
    bool scrollToBottomAfterFetch = false,
  }) async {
    _logI(
      '_fetchMoreMessage anchor ${anchor?.text}, time = ${anchor?.createTime!}, direction = $direction',
    );

    if (isLoading) {
      return;
    }

    isLoading = true;
    final option = NIMMessageListOption(
      conversationId: conversationId,
      limit: limit,
      strictMode: await _getMessageListStrictMode(),
      direction: direction,
      anchorMessage: anchor,
    );
    await ChatMessageRepo.getMessageList(
      option,
      enablePin: IMKitClient.enablePin,
      addUserInfo: true,
    ).then((value) {
      if (_isDisposed) return;
      if (value.isSuccess && value.data != null) {
        _logI('_fetchMoreMessage success, length = ${value.data?.length}');
        if (init &&
            value.data?.isNotEmpty != true &&
            AIUserManager.instance.isAIUser(_sessionId)) {
          //如果拉取不到消息，并且是数字人，则插入消息
          final welcomeText = AIUserManager.instance.getWelcomeText(
            _sessionId!,
          );
          if (welcomeText?.isNotEmpty == true) {
            ChatMessageRepo.insertLocalTextMessage(
              conversationId,
              welcomeText!,
              senderId: _sessionId,
            );
          }
          isLoading = false;
        } else {
          _onListFetchSuccess(
            value.data!,
            direction,
            limit,
            scrollToBottom: scrollToBottomAfterFetch,
          );
        }

        // }
      } else {
        _logI(
          '_fetchMoreMessage failed, code = ${value.code}, error = ${value.errorDetails}',
        );
        _onListFetchFailed(value.code, value.errorDetails);
      }
    });
    _startLatestMessageFetchIfRequested();
  }

  ///会话对象是否是数字人
  bool isAIUser() {
    if (conversationType != NIMConversationType.p2p) {
      return false;
    }
    return AIUserManager.instance.isAIUser(_sessionId);
  }

  _onListFetchSuccess(
    List<ChatMessage>? list,
    NIMQueryDirection direction,
    int limit, {
    bool scrollToBottom = false,
  }) {
    if (direction == NIMQueryDirection.desc) {
      //先判断是否有更多，在过滤
      hasMoreForwardMessages = (list?.length ?? 0) >= limit;
      _logD(
        'older forward has more:$hasMoreForwardMessages because list length =  ${list?.length}',
      );
      list = _successMessageFilter(list);
      if (list != null) {
        _insertMessages(list, toEnd: true);
      }
    } else {
      hasMoreNewerMessages = (list?.length ?? 0) >= limit;
      // newMessages 同时承担提醒标记。即使同一消息已随分页进入列表，
      // 也要等用户真正滑到最新消息端后再清除提醒。
      list = _successMessageFilter(list);
      _logI('newer load has more:$hasMoreNewerMessages');
      if (list != null) {
        _insertMessages(list, toEnd: false);
        notifyListeners();
      }
    }
    isLoading = false;
    if (scrollToBottom) {
      _scrollToEnd?.call();
    }
  }

  //请求列表成功后过滤掉不需要添加的消息
  List<ChatMessage>? _successMessageFilter(List<ChatMessage>? list) {
    return list
        ?.where(
          (element) =>
              !_isFilterMessage(element.nimMessage) &&
              !_updateNimMessage(element.nimMessage),
        )
        .toList();
  }

  _onListFetchFailed(int code, String? errorMsg) {
    isLoading = false;
    _logI('onListFetchFailed code:$code, msg:$errorMsg');
  }

  void _updateTeamReceipts(List<NIMTeamMessageReadReceipt> receipts) {
    if (receipts.isEmpty) {
      return;
    }
    final receiptByClientId = <String, NIMTeamMessageReadReceipt>{};
    for (final receipt in receipts) {
      final clientId = receipt.messageClientId;
      if (clientId != null) {
        receiptByClientId[clientId] = receipt;
      }
    }
    if (receiptByClientId.isEmpty) {
      return;
    }
    var changed = false;
    for (final message in _messageList) {
      final clientId = message.nimMessage.messageClientId;
      if (clientId == null) {
        continue;
      }
      final receipt = receiptByClientId[clientId];
      if (receipt == null) {
        continue;
      }
      message.unAckCount = receipt.unreadCount;
      message.ackCount = receipt.readCount;
      changed = true;
    }
    if (changed) {
      _messageList.touch();
      notifyListeners();
    }
  }

  void updateP2PReceipt(List<NIMP2PMessageReadReceipt> receipts) {
    var latest = _receiptTime;
    for (final element in receipts) {
      final timestamp = element.timestamp;
      if (timestamp != null && timestamp > latest) {
        latest = timestamp;
      }
    }
    receiptTime = latest;
  }

  ///是否是被选中的消息
  bool isSelectedMessage(NIMMessage message) {
    return _selectedMessages.firstWhereOrNull(
          (element) => element.messageClientId == message.messageClientId,
        ) !=
        null;
  }

  ///添加选中的消息
  void addSelectedMessage(NIMMessage message) {
    if (isSelectedMessage(message)) {
      return;
    }
    _selectedMessages.add(message);
    notifyListeners();
  }

  ///移除选中的消息
  void removeSelectedMessage(NIMMessage message) {
    _selectedMessages.removeWhere(
      (element) => element.messageClientId == message.messageClientId,
    );
    notifyListeners();
  }

  ///移除选中的消息
  void removeSelectedMessages(List<NIMMessage> messages) {
    for (var msg in messages) {
      _selectedMessages.removeWhere(
        (element) => element.messageClientId == msg.messageClientId,
      );
    }
    notifyListeners();
  }

  void _updateMessagePin(NIMMessagePin messagePin, {bool delete = false}) {
    if (newMessages.isNotEmpty) {
      for (int i = 0; i < newMessages.length; i++) {
        if (_isSameMessage(newMessages[i].nimMessage, messagePin)) {
          newMessages[i].pinOption = delete ? null : messagePin;
          break;
        }
      }
    }
    for (int i = 0; i < _messageList.length; i++) {
      if (_isSameMessage(_messageList[i].nimMessage, messagePin)) {
        _messageList[i].pinOption = delete ? null : messagePin;
        _messageList.touch();
        notifyListeners();
        break;
      }
    }
  }

  void sendTextMessage(
    String text, {
    NIMMessage? replyMsg,
    List<String>? pushList,
    AitContactsModel? aitContactsModel,
    String? title,
  }) async {
    var aitMap;

    if (aitContactsModel?.aitBlocks.isNotEmpty == true) {
      aitMap = aitContactsModel?.toMap();
    }

    var customData = ChatMessageHelper.getMultiLineMessageMap(
      title: title,
      content: text,
    );

    var customJson = customData == null ? '' : jsonEncode(customData);

    var pushConfig = null;

    var msgBuildResult = (title?.isNotEmpty == true)
        ? (await MessageCreator.createCustomMessage(title!, customJson))
        : (await MessageCreator.createTextMessage(text));
    if (msgBuildResult.isSuccess && msgBuildResult.data != null) {
      if ((conversationType == NIMConversationType.team ||
              conversationType == NIMConversationType.superTeam) &&
          pushList != null) {
        pushConfig = NIMMessagePushConfig(
          pushContent: title ?? text,
          forcePush: true,
          forcePushContent: title ?? text,
          forcePushAccountIds: pushList,
        );
      } else {
        //兼容单聊@ 数字人的case，此处forcePush 不生效，只用于获取数字人agent
        pushConfig = NIMMessagePushConfig(
          pushContent: title ?? text,
          forcePushAccountIds: pushList,
        );
      }
      if (aitMap != null) {
        msgBuildResult.data!.serverExtension = jsonEncode({
          ChatMessage.keyAitMsg: aitMap,
        });
      }
      sendMessage(
        msgBuildResult.data!,
        replyMsg: replyMsg,
        pushConfig: pushConfig,
      );
    }
  }

  void sendAudioMessage(
    String filePath,
    String? name,
    int duration, {
    NIMMessage? replyMsg,
  }) {
    MessageCreator.createAudioMessage(filePath, name, null, duration).then((
      value,
    ) {
      if (value.isSuccess) {
        value.data?.text = name;
        sendMessage(value.data!, replyMsg: replyMsg);
      }
    });
  }

  void sendImageMessage(
    String filePath,
    String? name,
    int width,
    int height, {
    NIMMessage? replyMsg,
    String? imageType,
    Uint8List? fileBytes,
  }) {
    // Web 端需要构造 html.File 对象传入 imageObj 参数
    html.File? imageObj;
    if (kIsWeb && fileBytes != null) {
      final mimeType = imageType != null ? 'image/$imageType' : 'image/png';
      final blob = html.Blob([fileBytes], mimeType);
      imageObj = html.File([blob], name ?? 'image.$imageType');
    }
    MessageCreator.createImageMessage(
            filePath, name, kIsWeb ? 'nim_default_im' : null, width, height,
            imageObj: imageObj)
        .then(
      (value) {
        if (value.isSuccess) {
          if (imageType?.isNotEmpty == true) {
            value.data!.serverExtension = jsonEncode({
              ChatMessage.keyImageType: imageType,
            });
          }
          value.data?.text = name;
          sendMessage(value.data!, replyMsg: replyMsg);
        }
      },
    );
  }

  //发送位置消息，不能用位置消息回复其他消息
  void sendLocationMessage(LocationInfo location) {
    MessageCreator.createLocationMessage(
      location.latitude,
      location.longitude,
      location.address ?? '',
    ).then((ret) {
      if (ret.isSuccess && ret.data != null) {
        ret.data!.text = location.name;
        sendMessage(ret.data!);
      }
    });
  }

  void sendVideoMessage(
    String videoPath,
    String? name,
    int duration,
    int width,
    int height, {
    NIMMessage? replyMsg,
    Uint8List? fileBytes,
  }) {
    // Web 端需要构造 html.File 对象传入 videoObj 参数
    html.File? videoObj;
    if (kIsWeb && fileBytes != null) {
      final blob = html.Blob([fileBytes], 'video/mp4');
      videoObj = html.File([blob], name ?? 'video.mp4');
    }
    MessageCreator.createVideoMessage(
      videoPath,
      name,
      kIsWeb ? 'nim_default_im' : null,
      duration,
      width,
      height,
      videoObj: videoObj,
    ).then((value) {
      if (value.isSuccess) {
        value.data?.text = name;
        sendMessage(value.data!, replyMsg: replyMsg);
      }
    });
  }

  void sendFileMessage(String filePath, String name,
      {NIMMessage? replyMsg, Uint8List? fileBytes}) {
    // Web 端需要构造 html.File 对象传入 fileObj 参数
    html.File? fileObj;
    if (kIsWeb && fileBytes != null) {
      final blob = html.Blob([fileBytes]);
      fileObj = html.File([blob], name);
    }
    MessageCreator.createFileMessage(
            filePath, name, kIsWeb ? 'nim_default_im' : null,
            fileObj: fileObj)
        .then((value) {
      value.data?.text = name;
      sendMessage(value.data!, replyMsg: replyMsg);
    });
  }

  void resendMessage(ChatMessage message, {NIMMessage? replyMsg}) {}

  ///发送消息最终实现
  ///[message] 消息
  ///[replyMsg] 回复消息
  /// [pushConfig] 推送配置
  /// [aiAgent] 消息发送的AI代理
  void sendMessage(
    NIMMessage message, {
    NIMMessage? replyMsg,
    NIMMessagePushConfig? pushConfig,
  }) async {
    final params = await ChatMessageHelper.getSenderParams(
      message,
      conversationId,
      pushConfig: pushConfig,
    );
    //设置aiAgent
    // 根据forcePushAccountIds 设置
    NIMAIUser? aiAgent;
    if (pushConfig?.forcePushAccountIds?.isNotEmpty == true ||
        message.pushConfig?.forcePushAccountIds?.isNotEmpty == true) {
      final pushList = pushConfig?.forcePushAccountIds?.isNotEmpty == true
          ? pushConfig?.forcePushAccountIds
          : message.pushConfig?.forcePushAccountIds;
      for (var accId in pushList!) {
        if (AIUserManager.instance.getAIUserById(accId!) != null) {
          aiAgent = AIUserManager.instance.getAIUserById(accId);
          break;
        }
      }
    }
    if (aiAgent == null && isAIUser()) {
      //如果是AI用户，设置aiAgent 为单聊对象
      aiAgent = AIUserManager.instance.getAIUserById(_sessionId!);
    }
    //处理重发的case，从消息的 Config 中获取
    if (aiAgent == null && message.aiConfig?.accountId?.isNotEmpty == true) {
      aiAgent = AIUserManager.instance.getAIUserById(
        message.aiConfig!.accountId!,
      );
    }
    //根据回复消息设置上下文
    List<NIMAIModelCallMessage>? aiMessages;
    if (aiAgent != null && replyMsg != null) {
      final textMsg = ChatMessageHelper.getAIContentMsg(replyMsg);
      if (textMsg != null) {
        aiMessages = [
          NIMAIModelCallMessage(
            type: 0,
            msg: textMsg,
            role: NIMAIModelRoleType.user,
          ),
        ];
      }
    }
    NIMMessageAIConfigParams? aiConfigParams;
    if (aiAgent != null) {
      final aiStreamMode = await IMKitClient.enableAIStream;
      // AI 参数处理
      aiConfigParams = NIMMessageAIConfigParams(
        accountId: aiAgent.accountId,
        aiStream: aiStreamMode,
      );
      if (ChatMessageHelper.getAIContentMsg(message)?.isNotEmpty == true) {
        NIMAIModelCallContent content = NIMAIModelCallContent(
          type: 0,
          msg: ChatMessageHelper.getAIContentMsg(message),
        );
        aiConfigParams.content = content;
      }
    }
    //处理与数字人单聊的上下文
    if (aiConfigParams != null) {
      if (aiMessages?.isNotEmpty == true) {
        aiConfigParams.messages = aiMessages;
      } else if (isAIUser()) {
        //如果没有AI上下文，则取最近的30条消息
        aiConfigParams.messages = getAIMessages();
      }
    }

    params.aiConfig = aiConfigParams;

    //处理重发case
    if (replyMsg == null &&
        message.sendingState == NIMMessageSendingState.failed &&
        message.threadReply?.messageClientId?.isNotEmpty == true) {
      replyMsg = (await NimCore.instance.messageService.getMessageListByRefers(
        messageRefers: [message.threadReply!],
      ))
          .data
          ?.first;
    }

    //发送前的对外回调
    if (ChatKitClient.instance.messageAction != null) {
      ChatKitClient.instance.messageAction!(message, conversationId, params);
    }

    if (replyMsg != null) {
      ChatMessageRepo.replyMessage(
        msg: message,
        replyMsg: replyMsg,
        params: params,
      ).then((result) {
        handleSendMessageResult(result);
      });
    } else {
      ChatMessageRepo.sendMessage(
        message: message,
        conversationId: conversationId,
        params: params,
      ).then((result) {
        handleSendMessageResult(result);
      });
    }
  }

  void _handleMessageSendResult(NIMResult<NIMSendMessageResult> result) async {
    //如果是被拉黑，则提示
    if (result.code == ChatMessageRepo.errorInBlackList) {
      _saveBlackListTips();
    }
    //反垃圾命中
    final enableSafetyNotice = await IMKitClient.enableSafetyTips;
    if (enableSafetyNotice && result.data?.antispamResult?.isNotEmpty == true) {
      int labelCode = 0;
      try {
        Map<String, dynamic> jsonMap = jsonDecode(result.data!.antispamResult!);
        AntispamResult antispamResult = AntispamResult.fromJson(jsonMap);
        labelCode = antispamResult.ext?.antispam?.label ?? 0;
      } catch (e) {}
      ;
      if (labelCode == 0) {
        //通过正则表达式获取 到 labelCode
        RegExp regExp = RegExp(r'\\?"label\\?"\s*:\s*(\d+)');

        // 1. 获取第一个匹配项
        Match? match = regExp.firstMatch(result.data!.antispamResult!);
        if (match != null) {
          // group(1) 获取第一个捕获组的内容，即数字部分
          String? labelValue = match.group(1);
          if (labelValue != null) {
            labelCode = int.parse(labelValue);
          }
        }
      }
      if (labelCode != 0) {
        //本地插入消息
        _saveAntispamTips(labelCode);
      }
    }
  }

  void _saveAntispamTips(int code) {
    String reason = '';
    switch (code) {
      case pornography:
        reason = S.of().chatMessageAntispamPornography;
        break;
      case advertising:
        reason = S.of().chatMessageAntispamAdvertising;
        break;
      case adLawViolation:
        reason = S.of().chatMessageAntispamIllegalAdvertising;
        break;
      case violence:
        reason = S.of().chatMessageAntispamViolenceTerrorism;
        break;
      case contraband:
        reason = S.of().chatMessageAntispamContraband;
        break;
      case political:
        reason = S.of().chatMessageAntispamPoliticalSensitivity;
        break;
      case abuse:
        reason = S.of().chatMessageAntispamAbuse;
        break;
      case spam:
        reason = S.of().chatMessageAntispamSpam;
        break;
      case other:
        reason = S.of().chatMessageAntispamOther;
        break;
      case inappropriateValues:
        reason = S.of().chatMessageAntispamInappropriateValues;
        break;
      default:
        reason = S.of().chatMessageAntispamOther;
        break;
    }
    MessageCreator.createTipsMessage(
      S.of().chatMessageAntispamTips(reason),
    ).then((value) {
      if (value.isSuccess && value.data != null) {
        value.data!.pushConfig = NIMMessagePushConfig(pushEnabled: false);
        value.data!.messageConfig = NIMMessageConfig(unreadEnabled: false);
        NimCore.instance.messageService.insertMessageToLocal(
          message: value.data!,
          conversationId: conversationId,
        );
        _messageList.insert(0, ChatMessage(value.data!));
        notifyListeners();
      }
    });
  }

  ///获取AI消息的上下文
  ///仅对数字人单聊
  List<NIMAIModelCallMessage?>? getAIMessages() {
    int size = min(_messageList.length, aiMessageSize);
    List<NIMAIModelCallMessage?>? aiMessages;
    if (isAIUser() && _messageList.isNotEmpty) {
      aiMessages = <NIMAIModelCallMessage?>[];
      //第一条消息不能是数字人消息
      // 标记是否已经设置过第一条消息
      bool firstSet = false;
      for (int index = 0; index < size; index++) {
        final message = _messageList[index];
        bool isFromAI = AIUserManager.instance.isAIUser(
          message.nimMessage.senderId,
        );
        //1 如果第一条是数字人消息，则不再添加
        //2 如果消息已经撤回，则不再添加
        //3 如果消息没有服务器ID，说明不是发出去的消息，则不再添加
        //4 如果没有消息内容，则不再添加
        if ((!firstSet && !isFromAI) ||
            message.isRevoke ||
            message.nimMessage.messageServerId?.isNotEmpty != true ||
            ChatMessageHelper.getAIContentMsg(message.nimMessage)?.isNotEmpty !=
                true) {
          continue;
        }
        firstSet = true;
        aiMessages.add(
          NIMAIModelCallMessage(
            type: 0,
            msg: ChatMessageHelper.getAIContentMsg(message.nimMessage),
            role: isFromAI
                ? NIMAIModelRoleType.assistant
                : NIMAIModelRoleType.user,
          ),
        );
      }
    }
    return aiMessages;
  }

  void translateInputText(String sourceText, String language) {
    NIMProxyAIModelCallParams request = NIMProxyAIModelCallParams();
    request.accountId = AIUserManager.instance.getAITranslateUser()?.accountId;

    translationLanguageRequestId = Uuid().v4().toUpperCase();
    request.requestId = translationLanguageRequestId;

    NIMAIModelCallContent content = NIMAIModelCallContent(type: 0);
    content.msg = sourceText;
    request.content = content;

    NIMAIModelConfigParams configParams = NIMAIModelConfigParams();
    configParams.temperature = translateTemperature;
    request.modelConfigParams = configParams;

    String promptKey = translatePromptKey;
    final Map<String, dynamic> promptVariables = {};
    promptVariables[promptKey] = language;
    request.promptVariables = jsonEncode(promptVariables);

    NimCore.instance.aiService.proxyAIModelCall(request);
  }

  void _saveBlackListTips() {
    MessageCreator.createTipsMessage(
      S.of().chatMessageSendFailedByBlackList,
    ).then((value) {
      if (value.isSuccess && value.data != null) {
        // value.data!.config =
        //     NIMCustomMessageConfig(enablePush: false, enableUnreadCount: false);
        value.data!.pushConfig = NIMMessagePushConfig(pushEnabled: false);
        value.data!.messageConfig = NIMMessageConfig(unreadEnabled: false);
        NimCore.instance.messageService.insertMessageToLocal(
          message: value.data!,
          conversationId: conversationId,
        );
        _messageList.insert(0, ChatMessage(value.data!));
        notifyListeners();
      }
    });
  }

  bool _updateNimMessage(NIMMessage nimMessage, {bool resort = false}) {
    int pos = _messageList.indexWhere(
      (element) =>
          nimMessage.messageClientId == element.nimMessage.messageClientId,
    );
    if (pos >= 0) {
      _logI('update nim message at $pos');
      //如果列表中的附件已经是完成状态，而更新的文件是传输状态，则不更新
      if (!(_messageList[pos].nimMessage.attachmentUploadState ==
              NIMMessageAttachmentUploadState.succeed &&
          nimMessage.attachmentUploadState ==
              NIMMessageAttachmentUploadState.uploading)) {
        _messageList[pos].nimMessage = nimMessage;
      }
      _messageList.touch();
      if (resort) {
        _messageList.sort(
          (a, b) => b.nimMessage.createTime! - a.nimMessage.createTime!,
        );
      }
      unawaited(
        ensureQuickCommentsLoaded(<ChatMessage>[_messageList[pos]]),
      );
      notifyListeners();
      return true;
    }
    return false;
  }

  ///合并转发
  ///[exitMultiMode] 是否退出多选模式
  ///[postScript] 转发后的附言
  ///[conversationId] 转发的目标会话id
  ///[errorToast] 转发失败的提示
  void mergedMessageForward(
    String conversationId, {
    String? postScript,
    String? errorToast,
    bool exitMultiMode = true,
  }) async {
    if (await haveConnectivity()) {
      _selectedMessages.removeWhere(
        (element) =>
            element.sendingState == NIMMessageSendingState.failed ||
            element.sendingState == NIMMessageSendingState.sending,
      );
      _selectedMessages.sort((a, b) => a.createTime! - b.createTime!);
      MergeMessageHelper.createMergedMessage(selectedMessages).then((
        value,
      ) async {
        if (value.isSuccess && value.data != null) {
          forwardMessage(value.data!, conversationId, postScript: postScript);
        } else {
          _logI(
            'createMergedMessage failed, code = ${value.code}, error = ${value.errorDetails}',
          );
          if (errorToast?.isNotEmpty == true) {
            ChatUIToast.show(errorToast!);
          }
        }
        if (exitMultiMode) {
          isMultiSelected = false;
        }
        notifyListeners();
      });
    }
  }

  bool filterForwardMessage(bool Function(NIMMessage) filter) {
    var oldLength = _selectedMessages.length;
    _selectedMessages.removeWhere((element) => filter(element));
    notifyListeners();
    return oldLength > _selectedMessages.length;
  }

  ///逐条转发
  ///[exitMultiMode] 是否退出多选模式
  ///[postScript] 转发后的附言
  ///[conversationId] 转发的目标会话id
  void forwardMessageOneByOne(
    String conversationId, {
    String? postScript,
    bool exitMultiMode = true,
  }) async {
    if (!await haveConnectivity()) {
      return;
    }
    _selectedMessages.removeWhere(
      (element) =>
          element.sendingState == NIMMessageSendingState.failed ||
          element.sendingState == NIMMessageSendingState.sending,
    );
    for (var element in _selectedMessages) {
      forwardMessage(element, conversationId);
    }
    if (postScript?.isNotEmpty == true) {
      ChatMessageRepo.sendTextMessageWithMessageAck(
        conversationId: conversationId,
        text: postScript!,
      ).then((msgSend) {
        if (msgSend.code == ChatMessageRepo.errorInBlackList) {
          ChatMessageRepo.saveTipsMessage(
            conversationId,
            S.of().chatMessageSendFailedByBlackList,
          );
        }
      });
    }
    if (exitMultiMode) {
      isMultiSelected = false;
    }
    notifyListeners();
  }

  /// Deletes the selected messages, preserving the history viewport if needed.
  void deleteMessageOneByOne() async {
    if (_isDeletingSelectedMessages || _selectedMessages.isEmpty) return;
    final selected = List<NIMMessage>.of(_selectedMessages);
    _isDeletingSelectedMessages = true;
    try {
      final onDeleted = captureSelectedMessagesDeleteViewport?.call();
      if (!await haveConnectivity() || _isDisposed) return;

      final deleted = <NIMMessage>[];
      // 远端删除每批最多 99 条，串行调用避免频控。
      for (var start = 0; start < selected.length; start += 99) {
        final batch = selected.sublist(start, min(start + 99, selected.length));
        deleted.addAll(await _deleteMsgList(batch));
        if (_isDisposed) return;
      }

      // 先等已有分页结束，再从列表移除消息，避免分页结果重新插入已删除项。
      if (deleted.isNotEmpty) {
        await _messagePagination;
        if (_isDisposed) return;
        _removeDeletedMessages(deleted);
      }
      isMultiSelected = false;
      if (deleted.isNotEmpty) onDeleted?.call(deleted);
    } finally {
      _isDeletingSelectedMessages = false;
    }
    if (!_isDisposed &&
        _messageList.length < _autoFetchMessageSize &&
        hasMoreForwardMessages) {
      fetchMoreMessage(NIMQueryDirection.desc);
    }
  }

  Future<List<NIMMessage>> _deleteMsgList(List<NIMMessage> messages) async {
    final localMessages = <NIMMessage>[];
    final remoteMessages = <NIMMessage>[];
    for (final message in messages) {
      final isLocal = message.sendingState == NIMMessageSendingState.failed ||
          message.messageServerId == '0';
      (isLocal ? localMessages : remoteMessages).add(message);
    }

    final deleted = <NIMMessage>[];
    if (localMessages.isNotEmpty) {
      await ChatMessageRepo.deleteLocalMessageList(localMessages);
      deleted.addAll(localMessages);
    }
    if (!_isDisposed && remoteMessages.isNotEmpty) {
      final result = await ChatMessageRepo.deleteMessageList(remoteMessages);
      if (result.isSuccess) {
        deleted.addAll(remoteMessages);
      }
    }
    return deleted;
  }

  void _removeDeletedMessages(List<NIMMessage> messages) {
    final clientIds = messages
        .map((message) => message.messageClientId)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();
    bool wasDeleted(ChatMessage message) =>
        clientIds.contains(message.nimMessage.messageClientId);
    _messageList.removeWhere(wasDeleted);
    newMessages.removeWhere(wasDeleted);
    _removeRoutePendingNewMessages(messages);
  }

  void forwardMessage(
    NIMMessage message,
    String conversationId, {
    String? postScript,
  }) async {
    if (await haveConnectivity()) {
      NIMMessageAIConfigParams? aiConfigParams;

      if ((await ConversationIdUtil().conversationType(conversationId)).data ==
          NIMConversationType.p2p) {
        NIMAIUser? aiAgent = AIUserManager.instance.getAIUserById(
          ChatKitUtils.getConversationTargetId(conversationId),
        );
        if (aiAgent != null) {
          final aiStreamMode = await IMKitClient.enableAIStream;
          // AI 参数处理
          aiConfigParams = NIMMessageAIConfigParams(
            accountId: aiAgent.accountId,
            aiStream: aiStreamMode,
          );
          if (ChatMessageHelper.getAIContentMsg(message)?.isNotEmpty == true) {
            NIMAIModelCallContent content = NIMAIModelCallContent(
              type: 0,
              msg: ChatMessageHelper.getAIContentMsg(message),
            );
            aiConfigParams.content = content;
          }
        }
      }

      final params = await ChatMessageHelper.getSenderParams(
        message,
        conversationId,
      );
      params.aiConfig = aiConfigParams;
      ChatMessageRepo.forwardMessage(
        message,
        conversationId,
        params: params,
      ).then((value) async {
        if (value.code == ChatMessageRepo.errorInBlackList) {
          ChatMessageRepo.saveTipsMessage(
            conversationId,
            S.of().chatMessageSendFailedByBlackList,
          );
        }
        if (postScript?.isNotEmpty == true) {
          //处理AI Config
          NIMMessageAIConfigParams? aiConfigParams;

          if ((await ConversationIdUtil().conversationType(
                conversationId,
              ))
                  .data ==
              NIMConversationType.p2p) {
            NIMAIUser? aiAgent = AIUserManager.instance.getAIUserById(
              ChatKitUtils.getConversationTargetId(conversationId),
            );
            if (aiAgent != null) {
              final aiStreamMode = await IMKitClient.enableAIStream;
              // AI 参数处理
              aiConfigParams = NIMMessageAIConfigParams(
                accountId: aiAgent.accountId,
                aiStream: aiStreamMode,
              );
              NIMAIModelCallContent content = NIMAIModelCallContent(
                type: 0,
                msg: postScript,
              );
              aiConfigParams.content = content;
            }
          }
          ChatMessageRepo.sendTextMessageWithMessageAck(
            conversationId: conversationId,
            text: postScript!,
            aiConfigParams: aiConfigParams,
          ).then((msgSend) {
            if (msgSend.code == ChatMessageRepo.errorInBlackList) {
              ChatMessageRepo.saveTipsMessage(
                conversationId,
                S.of().chatMessageSendFailedByBlackList,
              );
            }
          });
        }
        notifyListeners();
      });
    }
  }

  Future<NIMResult<void>> addMessagePin(
    NIMMessage message, {
    String? ext,
  }) async {
    if (!await haveConnectivity()) {
      return NIMResult.failure();
    }
    return ChatMessageRepo.addMessagePin(message, ext: ext).then((value) {
      if (value.isSuccess) {
        _updateMessagePin(
          NIMMessagePin(
            messageRefer: NIMMessageRefer(
              senderId: message.senderId,
              receiverId: message.receiverId,
              messageClientId: message.messageClientId,
              messageServerId: message.messageServerId,
              conversationId: message.conversationId,
              conversationType: message.conversationType,
              createTime: message.createTime,
            ),
          ),
        );
      }
      return value;
    });
  }

  void removeMessagePin(NIMMessage message, {String? ext}) async {
    if (!await haveConnectivity()) {
      return;
    }
    ChatMessageRepo.removeMessagePin(message, ext: ext).then((value) {
      if (value.isSuccess) {
        _updateMessagePin(
          NIMMessagePin(
            messageRefer: NIMMessageRefer(
              senderId: message.senderId,
              receiverId: message.receiverId,
              messageClientId: message.messageClientId,
              messageServerId: message.messageServerId,
              conversationId: message.conversationId,
              conversationType: message.conversationType,
              createTime: message.createTime,
            ),
          ),
          delete: true,
        );
      }
    });
  }

  void collectMessage(ChatMessage message) async {
    if (!await haveConnectivity()) {
      return;
    }
    String senderName = message.getNickName();
    // 收藏列表头像占位只取发送者用户名或个人 id，不取好友备注和群昵称
    String senderAvatarName = message.getNickName();
    String? avatar = message.fromUser?.avatar;
    if (ChatMessageHelper.isReceivedMessageFromAi(message.nimMessage)) {
      final aiUser = AIUserManager.instance.getAIUserById(
        message.nimMessage.aiConfig!.accountId!,
      );
      senderName = aiUser?.name ?? aiUser?.accountId ?? '';
      senderAvatarName = senderName.isNotEmpty
          ? senderName
          : message.nimMessage.senderId ?? '';
      avatar = aiUser?.avatar;
    } else if (message.nimMessage.conversationType == NIMConversationType.p2p) {
      if (message.nimMessage.isSelf != true && contactInfo != null) {
        senderName = contactInfo!.getName();
        senderAvatarName = contactInfo!.getName(needAlias: false);
        avatar = contactInfo?.user.avatar;
      } else {
        final selfInfo = IMKitClient.getUserInfo();
        if (message.nimMessage.isSelf == true &&
            selfInfo?.name?.isNotEmpty == true) {
          senderName = selfInfo!.name!;
          senderAvatarName = senderName;
        }
        if (message.nimMessage.isSelf == true) {
          avatar = selfInfo?.avatar;
        }
      }
    } else {
      final teamMemberInfo = await getUserAvatarInfoInTeam(
        sessionId,
        message.nimMessage.senderId!,
      );
      senderName = teamMemberInfo.name;
      final memberAvatarName = teamMemberInfo.avatarName;
      senderAvatarName =
          (memberAvatarName != null && memberAvatarName.isNotEmpty)
              ? memberAvatarName
              : message.nimMessage.senderId ?? senderAvatarName;
      avatar = teamMemberInfo.avatar;
    }
    ChatMessageRepo.addCollectMessage(
      message.nimMessage,
      senderName: senderName,
      senderAvatarName: senderAvatarName,
      avatar: avatar,
      conversationName: chatTitle,
    ).then((v) {
      if (v.isSuccess) {
        ChatUIToast.show(S.of().chatMessageCollectSuccess);
      } else if (v.code == ChatMessage.CollectionMessageLimit) {
        ChatUIToast.show(S.of().chatMessageCollectedLimit);
      }
    });
  }

  ///delete message
  void deleteMessage(ChatMessage message) async {
    if (!await haveConnectivity()) {
      return;
    }

    ///删除消息,如果失败则调用本地删除
    ChatMessageRepo.deleteMessage(message.nimMessage).then((value) {
      if (value.isSuccess) {
        _onMessageDeleted(message);
      } else {
        ChatMessageRepo.deleteLocalMessage(message.nimMessage).then((value) {
          _onMessageDeleted(message);
        });
      }
    });
  }

  void _onMessageDeleted(ChatMessage message) {
    _messageList.remove(message);
    _removeReactionState(message.nimMessage);
    notifyListeners();
  }

  ///撤回消息
  Future<NIMResult<void>> revokeMessage(ChatMessage message) {
    revokeMessageId = message.nimMessage.messageClientId;
    return ChatKitClientRepo.instance.revokeMessage(
      message,
      S.of().chatMessageHaveBeenRevoked,
      onPlaceholder: (result) => _onMessageRevoked(message, result),
    );
  }

  void _onMessageRevoked(
    ChatMessage revokedMsg,
    NIMResult<NIMMessage> localMessage,
  ) async {
    _removeReactionState(revokedMsg.nimMessage);
    if (localMessage.isSuccess && localMessage.data != null) {
      _replaceRevokedMessageInList(revokedMsg, localMessage.data!);
    } else if (kIsWeb) {
      // Web 端不支持 insertMessageToLocal，直接在内存中构造撤回提示消息
      final tipsMsgResult = await MessageCreator.createTextMessage(
        S.of().chatMessageHaveBeenRevoked,
      );
      if (tipsMsgResult.isSuccess && tipsMsgResult.data != null) {
        final tipsMsg = tipsMsgResult.data!;
        tipsMsg.localExtension = jsonEncode({
          ChatMessage.keyRevokeMsg: true,
        });
        tipsMsg.isSelf =
            revokedMsg.nimMessage.senderId == IMKitClient.account();
        _replaceRevokedMessageInList(revokedMsg, tipsMsg);
      }
    }
  }

  void _replaceRevokedMessageInList(
      ChatMessage revokedMsg, NIMMessage replacementMsg) {
    int pos = _messageList.indexOf(revokedMsg);
    if (pos >= 0) {
      _removeReactionState(revokedMsg.nimMessage);
      _messageList[pos] = ChatMessage(replacementMsg);
      _selectedMessages.removeWhere(
        (element) =>
            element.messageClientId == revokedMsg.nimMessage.messageClientId,
      );
      notifyListeners();
    }
  }

  //发送已读回执，只有当前的消息比之前发的新的时候才发
  void sendMessageP2PReceipt(NIMMessage message) {
    if ((message.createTime ?? 0) > markP2PMessageReadReceiptTime) {
      ChatMessageRepo.markP2PMessageRead(message: message).then((result) {
        if (result.isSuccess) {
          markP2PMessageReadReceiptTime = message.createTime!;
        }
      });
    }
  }

  void sendTeamMessageReceipt(ChatMessage message) {
    ChatMessageRepo.markTeamMessageRead([message.nimMessage]).then((result) {
      //do nothing
    });
  }

  bool _isSameMessage(NIMMessage nimMessage, NIMMessagePin messagePin) {
    if (nimMessage.messageServerId != null &&
        nimMessage.messageServerId != '-1' &&
        messagePin.messageRefer?.messageServerId != null &&
        messagePin.messageRefer?.messageServerId != '-1') {
      return nimMessage.messageServerId ==
          messagePin.messageRefer?.messageServerId;
    } else {
      return nimMessage.messageClientId ==
          messagePin.messageRefer?.messageClientId;
    }
  }

  void _logI(String content) {
    Alog.i(tag: 'ChatKit', moduleName: '$logTag $_sessionId', content: content);
  }

  void _logD(String content) {
    Alog.d(tag: 'ChatKit', moduleName: '$logTag $_sessionId', content: content);
  }

  bool _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    _reactionLifecycleVersion++;
    _messageReactionStates.clear();
    for (final completers in _reactionOperationCompleters.values) {
      for (final completer in completers) {
        if (!completer.isCompleted) {
          completer.complete(
            NIMResult<void>.failure(message: 'chat page disposed'),
          );
        }
      }
    }
    _reactionOperationCompleters.clear();
    _runningReactionOperations.clear();
    _reactionConfirmedSelections.clear();
    _reactionConfirmedCreateTimes.clear();
    _reactionDesiredSelections.clear();
    _reactionOverrides.clear();
    _historyReadPositionLifecycleVersion++;
    for (var sub in subscriptions) {
      sub.cancel();
    }
    if (_runtimeInitialized) {
      ChatAudioPlayer.instance.release();
    }
    super.dispose();
  }
}

/// 带 revision 的消息列表：任何原地变更都会推进 revision，
/// 便于列表层只订阅“结构/内容变化”，而不是整个 ViewModel 的每次通知。
class _VersionedChatMessageList extends ListBase<ChatMessage> {
  final List<ChatMessage> _items = <ChatMessage>[];

  int revision = 0;

  void replaceAll(Iterable<ChatMessage> items) {
    _items
      ..clear()
      ..addAll(items);
    revision++;
  }

  /// 元素内容被原地更新时调用，通知列表层重新取快照。
  void touch() {
    revision++;
  }

  @override
  int get length => _items.length;

  @override
  set length(int newLength) {
    if (newLength == _items.length) return;
    _items.length = newLength;
    revision++;
  }

  @override
  ChatMessage operator [](int index) => _items[index];

  @override
  void operator []=(int index, ChatMessage value) {
    _items[index] = value;
    revision++;
  }

  @override
  void add(ChatMessage element) {
    _items.add(element);
    revision++;
  }

  @override
  void addAll(Iterable<ChatMessage> iterable) {
    _items.addAll(iterable);
    revision++;
  }

  @override
  void insert(int index, ChatMessage element) {
    _items.insert(index, element);
    revision++;
  }

  @override
  void insertAll(int index, Iterable<ChatMessage> iterable) {
    _items.insertAll(index, iterable);
    revision++;
  }

  @override
  bool remove(Object? element) {
    final removed = _items.remove(element);
    if (removed) revision++;
    return removed;
  }

  @override
  ChatMessage removeAt(int index) {
    final element = _items.removeAt(index);
    revision++;
    return element;
  }

  @override
  void removeWhere(bool Function(ChatMessage element) test) {
    final before = _items.length;
    _items.removeWhere(test);
    if (_items.length != before) revision++;
  }

  @override
  void sort([int Function(ChatMessage a, ChatMessage b)? compare]) {
    _items.sort(compare);
    revision++;
  }

  @override
  void clear() {
    if (_items.isEmpty) return;
    _items.clear();
    revision++;
  }
}
