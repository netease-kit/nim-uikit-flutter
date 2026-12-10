// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/svg.dart';
import 'package:netease_common_ui/ui/avatar.dart';
import 'package:netease_common_ui/ui/dialog.dart';
import 'package:netease_common_ui/utils/color_utils.dart';
import 'package:netease_common_ui/utils/search_highlight.dart';
import 'package:netease_common_ui/widgets/search_page.dart';
import 'package:nim_chatkit/model/contact_info.dart';
import 'package:nim_chatkit/router/imkit_router_factory.dart';
import 'package:nim_core_v2/nim_core.dart';
import 'package:nim_chatkit/model/friend_search_info.dart';
import 'package:nim_chatkit/model/hit_type.dart';
import 'package:nim_chatkit/model/search_info.dart';
import 'package:nim_chatkit/model/team_search_info.dart';
import 'package:nim_chatkit/repo/search_repo.dart';
import 'package:nim_chatkit/repo/text_search.dart';

import '../l10n/S.dart';
import '../search_kit_client.dart';

class SearchKitGlobalSearchPage extends StatefulWidget {
  const SearchKitGlobalSearchPage({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _SearchKitGlobalState();
}

class _SearchKitGlobalState extends State<SearchKitGlobalSearchPage> {
  Timer? _searchDebounce;
  String _currentKeyword = '';
  Future<List<SearchInfo>>? _searchFuture;
  int _searchGeneration = 0;

  @override
  initState() {
    super.initState();
  }

  @override
  dispose() {
    _searchDebounce?.cancel();
    _searchGeneration++;
    super.dispose();
  }

  Future<List<SearchInfo>> _search(String text) async {
    final results = await Future.wait([
      SearchRepo.instance.searchFriend(text),
      SearchRepo.instance.searchTeam(text),
    ]);
    return [...results[0], ...results[1]];
  }

  Future<List<SearchInfo>> _searchWithDebounce(String keyword) {
    if (keyword != _currentKeyword) {
      _currentKeyword = keyword;
      _searchDebounce?.cancel();
      final generation = ++_searchGeneration;
      final completer = Completer<List<SearchInfo>>();
      _searchFuture = completer.future;
      _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
        try {
          final result = await _search(keyword);
          if (!completer.isCompleted &&
              generation == _searchGeneration &&
              mounted) {
            completer.complete(result);
          }
        } catch (error, stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        }
      });
    }
    return _searchFuture ?? Future.value(const <SearchInfo>[]);
  }

  Widget _buildItem(
    BuildContext context,
    SearchInfo currentItem,
    SearchInfo? lastItem,
  ) {
    RecordHitInfo record = currentItem.hitInfo!;
    TextStyle normalStyle = TextStyle(fontSize: 16, color: '#333333'.toColor());
    TextStyle highStyle = TextStyle(fontSize: 16, color: '#337EFF'.toColor());

    String _getTitle() {
      switch (currentItem.getType()) {
        case SearchType.contact:
          return S.of(context).searchSearchFriend;
        case SearchType.normalTeam:
          return S.of(context).searchSearchNormalTeam;
        case SearchType.advancedTeam:
          return S.of(context).searchSearchAdvanceTeam;
      }
    }

    Widget _getContactWidget() {
      final contactInfo = currentItem as FriendSearchInfo;
      ContactInfo contact = contactInfo.contact;

      String? _getHitName() {
        switch (currentItem.hitType) {
          case HitType.alias:
            return contact.friend?.alias;
          case HitType.userName:
            return contact.user.name;
          case HitType.account:
            return contact.user.accountId;
          default:
            return contact.getName();
        }
      }

      String _hitName = _getHitName()!;
      Widget _hitWidget(TextStyle textStyle, TextStyle hitStyle) {
        final ranges = contactInfo.hitInfos.isNotEmpty
            ? contactInfo.hitInfos
            : <RecordHitInfo>[record];
        return SearchHighlightText(
          text: _hitName,
          ranges: ranges
              .map((range) => SearchHighlightRange(range.start, range.end))
              .toList(),
          style: textStyle,
          highlightStyle: hitStyle,
          maxLines: 1,
        );
      }

      return InkWell(
        onTap: () {
          goToP2pChat(context, contact.user.accountId!);
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Avatar(
              avatar: contact.user.avatar,
              name: contact.getName(needAlias: false),
              width: 36,
              height: 36,
              bgCode: AvatarColor.avatarColor(content: contact.user.accountId),
            ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(left: 12),
                child: _hitName != contact.getName()
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            contact.getName(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: normalStyle,
                          ),
                          SizedBox(height: 4),
                          _hitWidget(
                            TextStyle(fontSize: 12, color: '#333333'.toColor()),
                            TextStyle(fontSize: 12, color: '#337EFF'.toColor()),
                          ),
                        ],
                      )
                    : _hitWidget(normalStyle, highStyle),
              ),
            ),
          ],
        ),
      );
    }

    Widget _getTeamWidget() {
      NIMTeam team = (currentItem as TeamSearchInfo).team;
      return InkWell(
        onTap: () {
          NimCore.instance.teamService
              .getTeamInfo(team.teamId, NIMTeamType.typeNormal)
              .then((value) {
            if (value.isSuccess &&
                value.data != null &&
                value.data!.isValidTeam == true) {
              goToTeamChat(context, team.teamId);
            } else {
              showCommonDialog(
                context: context,
                title: S.of(context).searchTeamLeave,
                content: S.of(context).searchTeamDismissOrLeave,
              );
            }
          });
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Avatar(
              avatar: team.avatar,
              name: team.name,
              width: 32,
              height: 32,
              bgCode: AvatarColor.avatarColor(content: team.teamId),
            ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(left: 12),
                child: RichText(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  text: TextSpan(
                    children: [
                      if (record.start > 0)
                        TextSpan(
                          text: team.name.substring(0, record.start),
                          style: normalStyle,
                        ),
                      TextSpan(
                        text: team.name.substring(record.start, record.end),
                        style: highStyle,
                      ),
                      if (record.end <= team.name.length - 1)
                        TextSpan(
                          text: team.name.substring(record.end),
                          style: normalStyle,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    TextStyle titleStyle = TextStyle(fontSize: 14, color: '#B3B7BC'.toColor());

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (lastItem == null ||
              lastItem.getType() != currentItem.getType()) ...[
            Text(_getTitle(), style: titleStyle),
            Container(
              height: 1,
              color: '#DBE0E8'.toColor(),
              margin: const EdgeInsets.only(bottom: 8, top: 8),
            ),
          ],
          if (currentItem.getType() == SearchType.contact) _getContactWidget(),
          if (currentItem.getType() == SearchType.normalTeam ||
              currentItem.getType() == SearchType.advancedTeam)
            _getTeamWidget(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: SearchPage(
        key: widget.key,
        title: S.of(context).searchSearch,
        searchHint: S.of(context).searchSearchHit,
        builder: (context, keyword) {
          if (keyword.isEmpty) {
            _searchDebounce?.cancel();
            _searchDebounce = null;
            _searchGeneration++;
            _currentKeyword = '';
            _searchFuture = null;
            return Container();
          } else {
            return FutureBuilder<List<SearchInfo>>(
              future: _searchWithDebounce(keyword),
              builder: (context, snapShot) {
                List<SearchInfo> searchList = snapShot.data ?? List.empty();
                if (searchList.isEmpty) {
                  return Column(
                    children: [
                      const SizedBox(height: 68),
                      SvgPicture.asset(
                        'images/ic_search_empty.svg',
                        package: kPackage,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        S.of(context).searchEmptyTips,
                        style:
                            TextStyle(color: Color(0xffb3b7bc), fontSize: 14),
                      ),
                    ],
                  );
                } else {
                  return ListView.builder(
                    itemCount: searchList.length,
                    itemBuilder: (context, index) {
                      SearchInfo currentItem = searchList[index];
                      var lastItem = index > 0 ? searchList[index - 1] : null;
                      return _buildItem(context, currentItem, lastItem);
                    },
                  );
                }
              },
            );
          }
        },
      ),
    );
  }
}
