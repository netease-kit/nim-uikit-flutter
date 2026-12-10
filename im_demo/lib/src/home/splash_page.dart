// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:im_demo/src/config.dart';
import 'package:im_demo/src/home/home_page.dart';
import 'package:im_demo/src/home/welcome_page.dart';
import 'package:im_demo/src/permission/startup_notification_permission.dart';
import 'package:nim_chatkit/im_kit_client.dart';
import 'package:nim_chatkit/utils/toast_utils.dart';
import 'package:nim_chatkit_callkit/nim_chatkit_callkit.dart';
import 'package:nim_core_v2/nim_core.dart';
import 'package:provider/provider.dart';

import '../../l10n/S.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _SplashState();
}

class _SplashState extends State<SplashPage> {
  bool toLogin = false;

  bool haveLogin = false;

  @override
  Widget build(BuildContext context) {
    if(haveLogin){
      return const HomePage();
    }else{
      return Scaffold(
        body: Center(
          child: Text("will go to homePage after login...",style: TextStyle(fontSize: 16),),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    // iOS 通知权限需要在登录前申请，放到首帧之后保证系统弹框能正常展示。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      StartupNotificationPermission.requestBeforeLogin();
    });
    //init IM SDK
    _doInit(IMDemoConfig.AppKey);
  }

  /// init depends package for app
  void _doInit(String appKey) async {

    var options =
        await NIMSDKOptionsConfig.getSDKOptions(appKey);

    IMKitClient.init(appKey, options).then((success) {
      if (success) {
        startLogin();
      } else {
        Alog.d(content: "im init failed");
      }
    }).catchError((e) {
      Alog.d(content: 'im init failed with error ${e.toString()}');
    });
  }

  void startLogin(){
    //fixme 将您的云信IM账号(accid)和Token设置在这里即可
    String account = "your account";
    String token = "your token";
    IMKitClient.loginIMWithResult(
         account,
        token,
        option: NIMLoginOption(
        syncLevel: NIMDataSyncLevel.dataSyncLevelBasic))
        .then((value) {
      if(value.isSuccess){
        //登录成功之后，初始化CallKit
        ChatKitCall.instance.init(
            appKey: IMDemoConfig.AppKey,
            accountId: account);
        setState((){
          haveLogin = true;
        });
      }
    });
  }
}
