// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'package:azlistview_plus/azlistview_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/svg.dart';
import 'package:lpinyin/lpinyin.dart';
import 'package:netease_common_ui/duo/duo_drawer_navigation.dart';
import 'package:netease_common_ui/ui/avatar.dart';
import 'package:netease_common_ui/utils/color_utils.dart';
import 'package:netease_common_ui/widgets/radio_button.dart';
import 'package:nim_chatkit/chatkit_utils.dart';
import 'package:nim_chatkit/im_kit_config_center.dart';
import 'package:nim_chatkit/model/contact_info.dart';
import 'package:nim_chatkit/router/imkit_router_factory.dart';
import 'package:nim_contactkit_ui/widgets/az_lsit_view_container.dart';

import '../contact_kit_client.dart';
import '../l10n/S.dart';
import '../page/contact_kit_detail_page.dart';

class ContactListView extends StatefulWidget {
  final List<ContactInfo> contactList;
  final bool isCanSelectMemberItem;

  /// 通讯录及好友选择界面都使用了该组件，这里config不再读取全局配置，
  /// 自定义配置请以入参形式传入。
  final ContactUIConfig? config;

  final List<ContactInfo>? selectedUser;

  /// 选择回调
  final ContactItemSelect? onSelectedMemberItemChange;

  /// 顶部列表
  final List<TopListItem>? topList;

  /// 顶部列表项构造器
  final TopListItemBuilder? topListItemBuilder;

  final IsSelectable? isSelectable;

  const ContactListView({
    Key? key,
    required this.contactList,
    this.config,
    this.isCanSelectMemberItem = false,
    this.onSelectedMemberItemChange,
    this.topList,
    this.topListItemBuilder,
    this.selectedUser,
    this.isSelectable,
  }) : super(key: key);

  @override
  State<StatefulWidget> createState() => ContactListViewState();
}

class ContactListViewState extends State<ContactListView> {
  static final RegExp _azPattern = RegExp('[A-Z]');

  List<ContactInfo>? _susCacheSource;
  int? _susCacheSignature;
  List<ISuspensionBeanImpl>? _susCache;
  ContactListConfig? get listConfig => widget.config?.contactListConfig;

  /// 桌面端当前 hover 的联系人 accountId
  String? _hoveredAccountId;

  Widget _buildItem(BuildContext context, ContactInfo contact, bool select) {
    List<Widget> item = [];
    if (widget.config != null && widget.config!.contactItemBuilder != null) {
      item.add(widget.config!.contactItemBuilder!(contact));
    } else {
      item.addAll([
        Stack(
          children: [
            Avatar(
              avatar: contact.user.avatar,
              name: contact.getName(needAlias: false),
              width: select ? 42 : 36,
              height: select ? 42 : 36,
              bgCode: AvatarColor.avatarColor(content: contact.user.accountId),
              radius: listConfig?.avatarCornerRadius,
            ),
            if (IMKitConfigCenter.enableOnlineStatus &&
                !widget.isCanSelectMemberItem)
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: contact.isOnline
                        ? '#84ED85'.toColor()
                        : "#D4D9DA".toColor(),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
              ),
          ],
        ),
        Expanded(
          child: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              contact.getName(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: listConfig?.nameTextSize ?? 16,
                color: listConfig?.nameTextColor ?? CommonColors.color_333333,
              ),
            ),
          ),
        ),
      ]);
    }
    return Container(
      padding: const EdgeInsets.only(left: 20, top: 16),
      child: Row(
        children: [
          if (listConfig?.showSelector ?? widget.isCanSelectMemberItem)
            Container(
              margin: const EdgeInsets.only(right: 10),
              // 选择框
              child: CheckBoxButton(
                isChecked: widget.selectedUser?.contains(contact) == true,
                clickable: false,
              ),
            ),
          ...item,
        ],
      ),
    );
  }

  Widget _buildTop(BuildContext context, TopListItem top, int index) {
    return Container(
      padding: const EdgeInsets.only(left: 20, top: 16, right: 20),
      child: InkWell(
        onTap: () {
          bool handle = false;
          if (widget.config?.topEntranceClick != null) {
            handle = widget.config!.topEntranceClick!(index, top);
          }
          if (top.onTap != null && !handle) {
            top.onTap!();
          }
        },
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            top.icon,
            Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                top.name,
                style: TextStyle(
                  fontSize: listConfig?.nameTextSize ?? 14,
                  color: listConfig?.nameTextColor ?? CommonColors.color_333333,
                ),
              ),
            ),
            Expanded(child: Container()),
            if (top.tips != null)
              Container(
                padding: EdgeInsets.all(4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  top.tips!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10, color: Colors.white),
                ),
              ),
            SvgPicture.asset(
              'images/ic_right_arrow.svg',
              package: kPackage,
              height: 16,
              width: 16,
            ),
          ],
        ),
      ),
    );
  }

  int _susSignature(List<ContactInfo> contactList) {
    var hash = contactList.length;
    for (final contact in contactList) {
      hash = Object.hash(hash, contact.user.accountId, contact.getName());
    }
    return hash;
  }

  List<ISuspensionBeanImpl> _getSusList(List<ContactInfo> contactList) {
    final signature = _susSignature(contactList);
    if (identical(_susCacheSource, contactList) &&
        _susCacheSignature == signature &&
        _susCache != null) {
      return _susCache!
          .map((bean) => ISuspensionBeanImpl(
                tagIndex: bean.tagIndex,
                contactInfo: bean.contactInfo,
              ))
          .toList();
    }

    final susList = <ISuspensionBeanImpl>[];
    for (final contact in contactList) {
      final name = contact.getName();
      String tag = PinyinHelper.getPinyinE(name).substring(0, 1).toUpperCase();
      if (_azPattern.hasMatch(tag)) {
        susList.add(ISuspensionBeanImpl(tagIndex: tag, contactInfo: contact));
      } else {
        susList.add(ISuspensionBeanImpl(tagIndex: '#', contactInfo: contact));
      }
    }
    SuspensionUtil.sortListBySuspensionTag(susList);
    _susCacheSource = contactList;
    _susCacheSignature = signature;
    _susCache = susList;
    return susList
        .map((bean) => ISuspensionBeanImpl(
              tagIndex: bean.tagIndex,
              contactInfo: bean.contactInfo,
            ))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final items = _getSusList(widget.contactList);
    final hasNoFriend = items.isEmpty;
    final topList = widget.topList ?? widget.config?.headerData;
    if (widget.config?.showHeader == true && topList?.isNotEmpty == true) {
      final topItems = topList!
          .map((e) => ISuspensionBeanImpl(tagIndex: '@', contactInfo: e))
          .toList();
      items.insertAll(0, topItems);
    }
    final topListItemBuilder =
        widget.topListItemBuilder ?? widget.config?.topListItemBuilder;

    if (hasNoFriend) {
      final emptyImpl = ISuspensionBeanImpl(tagIndex: '@', contactInfo: null);
      items.add(emptyImpl);
    }

    final selectable = listConfig?.showSelector ?? widget.isCanSelectMemberItem;

    final onSelectedMemberItemChange =
        widget.onSelectedMemberItemChange ?? widget.config?.contactItemSelect;

    return AZListViewContainer(
      memberList: items,
      isShowIndexBar: listConfig?.showIndexBar ?? true,
      divideLineColor: listConfig?.divideLineColor,
      textSize: listConfig?.indexTextSize,
      textColor: listConfig?.indexTextColor ?? '#B3B7BC'.toColor(),
      itemBuilder: (context, index) {
        final showItem = items[index].contactInfo;
        if (showItem is TopListItem) {
          if (topListItemBuilder != null) {
            final customTop = topListItemBuilder(showItem);
            if (customTop != null) {
              return customTop;
            }
          }
          return Column(
            children: [
              _buildTop(context, showItem, index),
              if (index < topList!.length - 1)
                Container(height: 1, color: '#F5F8FC'.toColor()),
              if (index == topList.length - 1)
                Container(
                  margin: const EdgeInsets.only(top: 16),
                  height: 6,
                  color: '#EFF1F4'.toColor(),
                ),
            ],
          );
        } else {
          if (hasNoFriend && showItem == null) {
            return Column(
              children: [
                SizedBox(height: 170),
                SvgPicture.asset(
                  'images/ic_search_empty.svg',
                  package: kPackage,
                ),
                const SizedBox(height: 18),
                Text(
                  S.of(context).contactFriendEmpty,
                  style: TextStyle(color: Color(0xffb3b7bc), fontSize: 14),
                ),
              ],
            );
          }
          final bool isDesktop = ChatKitUtils.isDesktopOrWeb;
          final contactInfo = showItem as ContactInfo;
          final itemWidget = isDesktop
              ? _buildDesktopContactItem(
                  context,
                  contactInfo,
                  selectable,
                  onSelectedMemberItemChange,
                  index,
                )
              : InkWell(
                  onTap: () {
                    _handleContactTap(
                      context,
                      contactInfo,
                      selectable,
                      onSelectedMemberItemChange,
                      index,
                    );
                  },
                  child: _buildItem(context, contactInfo, selectable),
                );
          return itemWidget;
        }
      },
    );
  }

  /// 处理联系人点击（桌面/移动端共享逻辑）
  void _handleContactTap(
    BuildContext context,
    ContactInfo contactInfo,
    bool selectable,
    ContactItemSelect? onSelectedMemberItemChange,
    int index,
  ) {
    if (selectable) {
      final selectedId = contactInfo.user.accountId;
      final isChecked = widget.selectedUser?.contains(contactInfo) != true;
      if (isChecked &&
          widget.selectedUser != null &&
          widget.isSelectable?.call(selectedId!) == false) {
        return;
      }
      if (onSelectedMemberItemChange != null) {
        onSelectedMemberItemChange(isChecked, contactInfo);
      }
      setState(() {});
      return;
    }
    bool handle = false;
    if (widget.config?.contactItemClick != null) {
      handle = widget.config!.contactItemClick!(index, contactInfo);
    }
    if (!handle) {
      if (ChatKitUtils.isDesktopOrWeb) {
        _showDesktopContactDetail(context, contactInfo.user.accountId!);
      } else {
        pushDuoDrawerPage(
          context,
          (context) {
            return ContactKitDetailPage(
              accId: contactInfo.user.accountId!,
            );
          },
          routeKey: 'contact.detail.${contactInfo.user.accountId}',
        );
      }
    }
  }

  /// 桌面端联系人列表项（带 hover 效果）
  Widget _buildDesktopContactItem(
    BuildContext context,
    ContactInfo contactInfo,
    bool selectable,
    ContactItemSelect? onSelectedMemberItemChange,
    int index,
  ) {
    final accountId = contactInfo.user.accountId;
    final isHovered = _hoveredAccountId == accountId;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hoveredAccountId = accountId),
      onExit: (_) => setState(() {
        if (_hoveredAccountId == accountId) _hoveredAccountId = null;
      }),
      child: GestureDetector(
        onTap: () => _handleContactTap(
          context,
          contactInfo,
          selectable,
          onSelectedMemberItemChange,
          index,
        ),
        child: Container(
          color: isHovered ? const Color(0xFFF2F3F5) : Colors.transparent,
          child: _buildItem(context, contactInfo, selectable),
        ),
      ),
    );
  }

  /// 桌面端以 Dialog 方式展示联系人详情
  /// 委托给 [goToContactDetail]，逻辑已收敛到 imkit_router_factory.dart
  void _showDesktopContactDetail(BuildContext context, String accId) {
    goToContactDetail(context, accId);
  }
}

class TopListItem {
  final String name;
  final Widget icon;
  final Function()? onTap;
  final String? tips;

  TopListItem({required this.name, required this.icon, this.onTap, this.tips});
}

typedef IsSelectable = bool Function(String account);
