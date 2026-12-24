//
//  USGSApp.swift
//  USGS
//
//  Created by Jonathan Melitski on 5/26/25.
//

import SwiftUI
import BackgroundTasks
import WidgetKit
import FirebaseCore
import USGSShared


class AppDelegate: NSObject, UIApplicationDelegate {
  func application(_ application: UIApplication,
                   didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
    FirebaseApp.configure()
      SharedViewModel.shared.loadAllLocationsFromFirebase()

    return true
  }
}

@main
struct YourApp: App {
  // register app delegate for Firebase setup
  @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
  @Environment(\.scenePhase) private var scenePhase


  var body: some Scene {
    WindowGroup {
        ContentView()
    }
    .onChange(of: scenePhase) {
        if scenePhase == .background {
            BackgroundRefresh.schedule()
        }
    }
    .backgroundTask(.appRefresh(BackgroundRefresh.taskID)) {
        BackgroundRefresh.schedule()
        await SharedViewModel.shared.refreshData()
        await MainActor.run { SharedViewModel.shared.saveProfile() }
        WidgetCenter.shared.reloadTimelines(ofKind: "USGS_Widget")
    }
  }
}

private enum BackgroundRefresh {
  static let taskID = "com.jmelitski.USGS.refresh"

  /// iOS decides when this actually runs, based on how often the app is used.
  static func schedule() {
    let request = BGAppRefreshTaskRequest(identifier: taskID)
    request.earliestBeginDate = .now.addingTimeInterval(30 * 60)
    try? BGTaskScheduler.shared.submit(request)
  }
}
