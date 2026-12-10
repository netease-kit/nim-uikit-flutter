// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';
import 'package:netease_common_ui/widgets/duo_scaffold.dart';
import 'package:flutter_svg/svg.dart';
import 'package:netease_common_ui/base/base_state.dart';
import 'package:netease_common_ui/ui/avatar.dart';
import 'package:netease_common_ui/utils/color_utils.dart';
import 'package:nim_chatkit/chatkit_utils.dart';
import 'package:nim_chatkit/im_kit_client.dart';
import 'package:nim_chatkit/im_kit_config_center.dart';
import 'package:nim_chatkit/model/system_notify_info.dart';
import 'package:nim_chatkit/repo/contact_repo.dart';
import 'package:nim_chatkit/repo/team_repo.dart';
import 'package:nim_contactkit_ui/contact_kit_client.dart';
import 'package:nim_contactkit_ui/page/viewmodel/validation_application_viewmodel.dart';
import 'package:nim_core_v2/nim_core.dart';
import 'package:provider/provider.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';

import '../l10n/S.dart';

class ContactKitSystemNotifyMessagePage extends StatefulWidget {
  const ContactKitSystemNotifyMessagePage({Key? key, this.listConfig})
      : super(key: key);

  final ContactListConfig? listConfig;

  @override
  State<StatefulWidget> createState() => _SystemNotifyPageState();
}

class _SystemNotifyPageState
    extends BaseState<ContactKitSystemNotifyMessagePage>
    with SingleTickerProviderStateMixin {
  int offset = 0;

  late TabController _tabController;

  /// 验证消息的用户/群资料只查一次，避免列表重建时重复发起 Future。
  final Map<String, Future<NotifyExtension>> _notifyExtCache = {};

  Widget _buildFriendItem(
    BuildContext context,
    ValidationFriendMessageMerged messageMerged,
  ) {
    var message = messageMerged.lastMsg;
    var count = messageMerged.messageUnreadCount();
    bool unread = messageMerged.unread;
    String getHeadMessageText(String userName) {
      if (message.applicantAccountId == IMKitClient.account()) {
        if (message.status ==
            NIMFriendAddApplicationStatus.nimFriendAddApplicationStatusAgreed) {
          return S.of(context).contactSomeAcceptYourApply(userName);
        }

        if (message.status ==
            NIMFriendAddApplicationStatus
                .nimFriendAddApplicationStatusRejected) {
          return S.of(context).contactSomeRejectYourApply(userName);
        }
      }
      return S.of(context).contactApplyFrom(userName);
    }

    String getStatueText() {
      switch (message.status) {
        case NIMFriendAddApplicationStatus.nimFriendAddApplicationStatusAgreed:
          return message.operatorAccountId == IMKitClient.account()
              ? S.of(context).contactAccepted
              : '';
        case NIMFriendAddApplicationStatus
              .nimFriendAddApplicationStatusRejected:
          return message.operatorAccountId == IMKitClient.account()
              ? S.of(context).contactRejected
              : '';
        case NIMFriendAddApplicationStatus.nimFriendAddApplicationStatusExpired:
          return S.of(context).contactExpired;
        default:
          return '';
      }
    }

    Widget _getAvatar(NIMUserInfo? user) {
      String? avatar = user?.avatar;
      String? name = user?.name?.isNotEmpty == true
          ? user?.name
          : message.applicantAccountId;
      ;
      String? avatarColorContent = message.applicantAccountId;

      return Avatar(
        width: 36,
        height: 36,
        avatar: avatar,
        name: name,
        bgCode: AvatarColor.avatarColor(content: avatarColorContent),
        radius: widget.listConfig?.avatarCornerRadius,
      );
    }

    var nameTextStyle = TextStyle(
      fontSize: widget.listConfig?.nameTextSize ?? 14,
      color: widget.listConfig?.nameTextColor ?? CommonColors.color_333333,
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
      decoration: unread ? BoxDecoration(color: '#ededef'.toColor()) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: FutureBuilder<NotifyExtension>(
              future: _notifyExtCache.putIfAbsent(
                'friend_${message.applicantAccountId}',
                message.getNotifyExt,
              ),
              builder: (context, snapShot) {
                if (snapShot.data != null) {
                  messageMerged.user = snapShot.data?.fromUser;
                  messageMerged.alias = snapShot.data?.alias;
                }
                var user = messageMerged.user;
                // 好友备注优先，避免给好友设置备注后验证消息仍展示昵称。
                final displayName = resolveValidationDisplayName(
                  alias: snapShot.data?.alias ?? messageMerged.alias,
                  name: user?.name,
                  accountId: message.applicantAccountId,
                );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Stack(
                      alignment: Alignment.topRight,
                      children: [
                        _getAvatar(user),
                        if (count > 1 && unread)
                          Container(
                            padding: EdgeInsets.all(4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              count > 99 ? '99+' : count.toString(),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.white,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Expanded(
                      child: Container(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(left: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              style: nameTextStyle,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                            Text(
                              getHeadMessageText(''),
                              style: nameTextStyle,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (message.status ==
              NIMFriendAddApplicationStatus.nimFriendAddApplicationStatusInit)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                InkWell(
                  onTap: () {
                    context
                        .read<ValidationMessageViewModel>()
                        .rejectAddApplication(messageMerged, context);
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                    decoration: BoxDecoration(
                      border: Border.all(color: '#D9D9D9'.toColor(), width: 1),
                      borderRadius: const BorderRadius.all(Radius.circular(4)),
                    ),
                    child: Text(
                      S.of(context).contactReject,
                      style: TextStyle(
                        fontSize: 14,
                        color: '#333333'.toColor(),
                      ),
                    ),
                  ),
                ),
                Container(width: 16),
                InkWell(
                  onTap: () {
                    context
                        .read<ValidationMessageViewModel>()
                        .agreeUserApplication(messageMerged, context);
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                    decoration: BoxDecoration(
                      border: Border.all(color: '#337EFF'.toColor(), width: 1),
                      borderRadius: const BorderRadius.all(Radius.circular(4)),
                    ),
                    child: Text(
                      S.of(context).contactAccept,
                      style: TextStyle(
                        fontSize: 14,
                        color: '#337EFF'.toColor(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          if (message.operatorAccountId == IMKitClient.account() &&
              (message.status ==
                      NIMFriendAddApplicationStatus
                          .nimFriendAddApplicationStatusRejected ||
                  message.status ==
                      NIMFriendAddApplicationStatus
                          .nimFriendAddApplicationStatusAgreed))
            Row(
              children: [
                if (message.status ==
                    NIMFriendAddApplicationStatus
                        .nimFriendAddApplicationStatusAgreed)
                  SvgPicture.asset(
                    'images/ic_agree.svg',
                    package: kPackage,
                    height: 16,
                    width: 16,
                  ),
                if (message.status ==
                    NIMFriendAddApplicationStatus
                        .nimFriendAddApplicationStatusRejected)
                  SvgPicture.asset(
                    'images/ic_reject.svg',
                    package: kPackage,
                    height: 16,
                    width: 16,
                  ),
                Padding(
                  padding: EdgeInsets.only(left: 5),
                  child: Text(
                    getStatueText(),
                    style: TextStyle(fontSize: 14, color: '#B3B7BC'.toColor()),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildTeamItem(
    BuildContext context,
    ValidationTeamMessageMerged messageMerged,
  ) {
    var message = messageMerged.lastMsg;
    var count = messageMerged.messageUnreadCount();
    bool unread = messageMerged.unread;

    String getHeadMessageText(NotifyExtension? notify) {
      switch (message.actionType) {
        case NIMTeamJoinActionType.joinActionTypeApplication:
          return S.of(context).teamJoinApply(notify?.team?.name ?? '');
        case NIMTeamJoinActionType.joinActionTypeInvitation:
          return S.of(context).teamJoinInvitation(notify?.team?.name ?? '');
        case NIMTeamJoinActionType.joinActionTypeRejectApplication:
          return S.of(context).teamJoinApplyReject(notify?.team?.name ?? '');
        case NIMTeamJoinActionType.joinActionTypeRejectInvitation:
          return S
              .of(context)
              .teamJoinInvitationReject(notify?.team?.name ?? '');
      }
    }

    bool showOptButton(NIMTeamJoinActionInfo msg) {
      if (msg.actionType ==
              NIMTeamJoinActionType.joinActionTypeRejectInvitation ||
          msg.actionType ==
              NIMTeamJoinActionType.joinActionTypeRejectApplication) {
        return false;
      }
      return true;
    }

    String getTeamActionStatueText() {
      switch (message.actionStatus) {
        case NIMTeamJoinActionStatus.joinActionStatusAgreed:
          return S.of(context).contactAccepted;
        case NIMTeamJoinActionStatus.joinActionStatusRejected:
          return S.of(context).contactRejected;
        case NIMTeamJoinActionStatus.joinActionStatusExpired:
          return S.of(context).contactExpired;
        default:
          return '';
      }
    }

    Widget _getAvatar(NIMUserInfo? user) {
      String? avatar = user?.avatar;
      String? name = user?.name?.isNotEmpty == true
          ? user?.name
          : message.operatorAccountId;
      ;
      String? avatarColorContent = message.operatorAccountId;

      return Avatar(
        width: 36,
        height: 36,
        avatar: avatar,
        name: name,
        bgCode: AvatarColor.avatarColor(content: avatarColorContent),
        radius: widget.listConfig?.avatarCornerRadius,
      );
    }

    var nameTextStyle = TextStyle(
      fontSize: widget.listConfig?.nameTextSize ?? 14,
      color: widget.listConfig?.nameTextColor ?? CommonColors.color_333333,
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
      decoration: unread ? BoxDecoration(color: '#ededef'.toColor()) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: FutureBuilder<NotifyExtension>(
              future: _notifyExtCache.putIfAbsent(
                'team_${message.teamId}_${message.operatorAccountId}',
                message.getNotifyExt,
              ),
              builder: (context, snapShot) {
                if (snapShot.data != null) {
                  messageMerged.user = snapShot.data?.fromUser;
                  messageMerged.team = snapShot.data?.team;
                  messageMerged.alias = snapShot.data?.alias;
                }
                var user = messageMerged.user;
                // 好友备注优先：好友发起的入群邀请、进群申请展示备注。
                final displayName = resolveValidationDisplayName(
                  alias: snapShot.data?.alias ?? messageMerged.alias,
                  name: user?.name,
                  accountId: message.operatorAccountId,
                );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Stack(
                      alignment: Alignment.topRight,
                      children: [
                        _getAvatar(user),
                        if (count > 1 && unread)
                          Container(
                            padding: EdgeInsets.all(4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              count > 99 ? '99+' : count.toString(),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.white,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Expanded(
                      child: Container(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(left: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              style: nameTextStyle,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                            Text(
                              getHeadMessageText(snapShot.data),
                              style: nameTextStyle,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (showOptButton(message) &&
              message.actionStatus ==
                  NIMTeamJoinActionStatus.joinActionStatusInit)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                InkWell(
                  onTap: () {
                    // 拒绝
                    context.read<ValidationMessageViewModel>().rejectTeamAction(
                          messageMerged,
                          context,
                        );
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                    decoration: BoxDecoration(
                      border: Border.all(color: '#D9D9D9'.toColor(), width: 1),
                      borderRadius: const BorderRadius.all(Radius.circular(4)),
                    ),
                    child: Text(
                      S.of(context).contactReject,
                      style: TextStyle(
                        fontSize: 14,
                        color: '#333333'.toColor(),
                      ),
                    ),
                  ),
                ),
                Container(width: 16),
                InkWell(
                  onTap: () {
                    //接受
                    context.read<ValidationMessageViewModel>().agreeTeamActions(
                          messageMerged,
                          context,
                        );
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                    decoration: BoxDecoration(
                      border: Border.all(color: '#337EFF'.toColor(), width: 1),
                      borderRadius: const BorderRadius.all(Radius.circular(4)),
                    ),
                    child: Text(
                      S.of(context).contactAccept,
                      style: TextStyle(
                        fontSize: 14,
                        color: '#337EFF'.toColor(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          if (showOptButton(message) &&
              (message.actionStatus !=
                  NIMTeamJoinActionStatus.joinActionStatusInit))
            Row(
              children: [
                if (message.actionStatus ==
                    NIMTeamJoinActionStatus.joinActionStatusAgreed)
                  SvgPicture.asset(
                    'images/ic_agree.svg',
                    package: kPackage,
                    height: 16,
                    width: 16,
                  ),
                if (message.actionStatus ==
                        NIMTeamJoinActionStatus.joinActionStatusRejected ||
                    message.actionStatus ==
                        NIMTeamJoinActionStatus.joinActionStatusExpired)
                  SvgPicture.asset(
                    'images/ic_reject.svg',
                    package: kPackage,
                    height: 16,
                    width: 16,
                  ),
                Padding(
                  padding: EdgeInsets.only(left: 5),
                  child: Text(
                    getTeamActionStatueText(),
                    style: TextStyle(fontSize: 14, color: '#B3B7BC'.toColor()),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  void onAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      //退后台清除未读数
      TeamRepo.setTeamActionInfosRead();
      ContactRepo.setAddApplicationRead();
    }
    super.onAppLifecycleState(state);
  }

  RefreshController _refreshFriendController = RefreshController(
    initialRefresh: false,
  );

  void _onFriendLoading(ValidationMessageViewModel viewModel) {
    if (viewModel.haveMore) {
      offset = offset + 100;

      viewModel.queryNIMFriendAddApplication(offset: offset).then((value) {
        if (value) {
          _refreshFriendController.loadComplete();
        } else {
          _onFriendLoading(viewModel);
        }
      });
    } else {
      _refreshFriendController.loadComplete();
      setState(() {});
    }
  }

  Widget getUserVerifyMessage(
    BuildContext context,
    ValidationMessageViewModel viewModel,
    List<ValidationFriendMessageMerged> friendMessages,
  ) {
    final enablePullUp = viewModel.haveMore;
    return SmartRefresher(
      controller: _refreshFriendController,
      enablePullDown: false,
      enablePullUp: enablePullUp,
      footer: enablePullUp
          ? const ClassicFooter()
          : CustomFooter(
              builder: (context, mode) => const SizedBox.shrink(),
            ),
      onLoading: () {
        _onFriendLoading(viewModel);
      },
      child: friendMessages.isNotEmpty
          ? ListView.separated(
              itemBuilder: (context, index) {
                return _buildFriendItem(context, friendMessages[index]);
              },
              separatorBuilder: (BuildContext context, int index) =>
                  Divider(height: 1, color: '#F5F8FC'.toColor()),
              itemCount: friendMessages.length,
            )
          : Column(
              children: [
                SizedBox(height: 170),
                SvgPicture.asset(
                  'images/ic_search_empty.svg',
                  package: kPackage,
                ),
                Container(
                  margin: EdgeInsets.only(top: 8),
                  child: Text(
                    S.of(context).systemVerifyMessageEmpty,
                    style: TextStyle(fontSize: 14, color: '#B3B7BC'.toColor()),
                  ),
                ),
                Expanded(child: Container(), flex: 1),
              ],
            ),
    );
  }

  @override
  void initState() {
    _tabController = TabController(length: 2, vsync: this);
    // 桌面/Web 端：标记验证消息页面已打开，新消息不累加外部未读角标
    // 移动端通过 Navigator.push 返回时的 .then() 清理未读，无需此标志
    if (ChatKitUtils.isDesktopOrWeb) {
      ContactRepo.isVerifyPageOpen = true;
    }
    super.initState();
  }

  @override
  void dispose() {
    // 桌面/Web 端：标记验证消息页面已关闭，恢复正常未读计数
    if (ChatKitUtils.isDesktopOrWeb) {
      ContactRepo.isVerifyPageOpen = false;
    }
    //清理未读数
    TeamRepo.setTeamActionInfosRead();
    ContactRepo.setAddApplicationRead();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) {
        var viewModel = ValidationMessageViewModel();
        viewModel.init();
        return viewModel;
      },
      builder: (context, child) {
        final viewModel = context.watch<ValidationMessageViewModel>();
        List<ValidationFriendMessageMerged> friendMessages =
            viewModel.friendAddApplications;

        List<ValidationTeamMessageMerged> teamMessages =
            viewModel.teamApplications;
        return DefaultTabController(
          length: 2,
          initialIndex: 0,
          child: DuoScaffold(
            backgroundColor: Colors.white,
            appBar: AppBar(
              automaticallyImplyLeading: !ChatKitUtils.isDesktopOrWeb,
              leading: ChatKitUtils.isDesktopOrWeb
                  ? const SizedBox.shrink()
                  : IconButton(
                      icon: const Icon(Icons.arrow_back_ios_rounded),
                      onPressed: () {
                        Navigator.pop(context);
                      },
                    ),
              leadingWidth: ChatKitUtils.isDesktopOrWeb ? 0 : null,
              title: Text(
                S.of(context).contactVerifyMessage,
                style: TextStyle(fontSize: 16, color: '#333333'.toColor()),
              ),
              centerTitle: true,
              elevation: 0.5,
              shadowColor: '#F5F8FC'.toColor(),
              actions: [
                // 右侧间距必须放在 InkWell 外层：Duo 右侧工具栏会把 actions
                // 包进 45×45 的圆形按钮，并剥离外层 Padding 后居中内容。
                // 若把 padding 放在 InkWell 内层，圆形按钮里的文字会被挤偏。
                Padding(
                  padding: const EdgeInsets.only(right: 20),
                  child: InkWell(
                    onTap: () {
                      if (_tabController.index == 0) {
                        context
                            .read<ValidationMessageViewModel>()
                            .cleanUserApplicationMessage();
                      } else {
                        context
                            .read<ValidationMessageViewModel>()
                            .cleanTeamActionsMessage();
                      }
                    },
                    child: Container(
                      alignment: Alignment.center,
                      child: Text(
                        S.of(context).contactClean,
                        style: TextStyle(
                          fontSize: 14,
                          color: '#666666'.toColor(),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              bottom: IMKitConfigCenter.enableTeam
                  ? TabBar(
                      controller: _tabController,
                      unselectedLabelColor: '#333333'.toColor(),
                      labelColor: '#337EFF'.toColor(),
                      tabs: [
                        Text(S.of(context).friend),
                        Text(S.of(context).team),
                      ],
                    )
                  : null,
            ),
            body: IMKitConfigCenter.enableTeam
                ? TabBarView(
                    controller: _tabController,
                    children: [
                      getUserVerifyMessage(context, viewModel, friendMessages),
                      teamMessages.isNotEmpty
                          ? ListView.separated(
                              itemBuilder: (context, index) {
                                return _buildTeamItem(
                                  context,
                                  teamMessages[index],
                                );
                              },
                              separatorBuilder:
                                  (BuildContext context, int index) => Divider(
                                height: 1,
                                color: '#F5F8FC'.toColor(),
                              ),
                              itemCount: teamMessages.length,
                            )
                          : Column(
                              children: [
                                SizedBox(height: 170),
                                SvgPicture.asset(
                                  'images/ic_search_empty.svg',
                                  package: kPackage,
                                ),
                                Container(
                                  margin: EdgeInsets.only(top: 8),
                                  child: Text(
                                    S.of(context).systemVerifyMessageEmpty,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: '#B3B7BC'.toColor(),
                                    ),
                                  ),
                                ),
                                Expanded(child: Container(), flex: 1),
                              ],
                            ),
                    ],
                  )
                : getUserVerifyMessage(context, viewModel, friendMessages),
          ),
        );
      },
    );
  }
}
