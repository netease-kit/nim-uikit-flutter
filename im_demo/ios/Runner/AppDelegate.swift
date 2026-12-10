// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        LocalServerManager.instance.startServer()
        UNUserNotificationCenter.current().delegate = self
        // 注册远程通知 - 只需要这一步！
        application.registerForRemoteNotifications()
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    /// UIScene 生命周期下，插件的注册由 Flutter 在隐式引擎初始化完成后回调。
    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    }
    
    override func applicationWillEnterForeground(_ application: UIApplication) {
        UIApplication.shared.applicationIconBadgeNumber = 0
        super.applicationWillEnterForeground(application)
    }

   override func application(
       _ application: UIApplication,
       didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
   ) {
       super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
   }
    
    override func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
//        NELog.infoLog("app delegate : ", desc: error.localizedDescription)
        super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
    }
}
