import Foundation

extension ReminderItem {
    public func detailMarkdown(list: ReminderList?, children: [ReminderItem]) -> String {
        var lines = ["# \(title.isEmpty ? "无标题" : title)", ""]
        if let list { lines.append("清单：\(list.qualifiedDisplayTitle)") }
        lines.append("状态：" + (isCanceled ? "已放弃" : isCompleted ? "已完成" : "待办"))
        if let date = effectiveScheduleDate {
            lines.append("日期：" + date.formatted(date: .numeric, time: hasDueTime ? .shortened : .omitted))
        }
        if let date = deadlineDate { lines.append("截止：" + date.formatted(date: .numeric, time: .omitted)) }
        if let rule = recurrenceRule { lines.append("重复：" + rule.displayDescription) }
        if priority != .none { lines.append("优先级：" + priority.displayName) }
        if !displayTags.isEmpty { lines.append(displayTags.map { "#" + $0 }.joined(separator: " ")) }
        if let url { lines.append("<\(url.absoluteString)>") }
        if !notesBody.isEmpty { lines += ["", notesBody] }
        if !checklist.isEmpty {
            lines += ["", "## 检查项", ""] + checklist.map { "- [\($0.isCompleted ? "x" : " ")] \($0.title)" }
        }
        if !children.isEmpty {
            lines += ["", "## 子任务", ""] + children.map { "- [\($0.isCompleted ? "x" : " ")] \($0.title)" }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
