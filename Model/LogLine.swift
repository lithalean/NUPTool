//
//  LogLine.swift
//  NUPTool
//
//  One line of a job's log, and how long a job has run.
//

import Foundation

struct LogLine: Identifiable {
    enum Kind { case info, error, stage, success, warning }
    let id = UUID()
    let text: String
    let kind: Kind

    static func duration(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute, .second]
        formatter.unitsStyle = .abbreviated
        formatter.zeroFormattingBehavior = .dropLeading
        return formatter.string(from: max(seconds, 0)) ?? "\(Int(seconds))s"
    }
}
