//
//  AppWidgetsBundle.swift
//  AppWidgets
//
//  Created by whoami on 12/13/26.
//

import WidgetKit
import SwiftUI

@main
struct AppWidgetsBundle: WidgetBundle {
    var body: some Widget {
        AppWidgets()
        AppWidgetsControl()
        AppWidgetsLiveActivity()
    }
}
