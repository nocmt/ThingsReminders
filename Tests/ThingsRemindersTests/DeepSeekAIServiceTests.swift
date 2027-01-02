import Foundation
import Testing
@testable import ThingsRemindersCore

struct DeepSeekAIServiceTests {
    @Test func parsesToolCallIntoTaskPlan() throws {
        let arguments = """
        {"tasks":[{"title":"发布产品","notes":"准备发布材料","due_date":"2027-01-05 15:30","priority":"high","tags":["发布","工作"],"subtasks":["整理需求","准备发布说明"]}]}
        """
        let response: [String: Any] = [
            "choices": [[
                "message": [
                    "content": "已整理为一项发布任务。",
                    "tool_calls": [[
                        "type": "function",
                        "function": ["name": "create_tasks", "arguments": arguments]
                    ]]
                ]
            ]]
        ]
        let data = try JSONSerialization.data(withJSONObject: response)
        let result = try DeepSeekAIService.parseResponse(data)
        #expect(result.assistantMessage == "已整理为一项发布任务。")
        let task = try #require(result.tasks.first)
        #expect(task.title == "发布产品")
        #expect(task.notes == "准备发布材料")
        #expect(task.priority == .high)
        #expect(task.tags == ["发布", "工作"])
        #expect(task.subtasks == ["整理需求", "准备发布说明"])
        #expect(task.dueDate != nil)
        #expect(task.hasDueTime)
    }

    @Test func fallsBackToPlainTextLinesWhenNoToolCallExists() throws {
        let response: [String: Any] = [
            "choices": [["message": ["content": "- 准备周报\n- 预约体检"]]]
        ]
        let data = try JSONSerialization.data(withJSONObject: response)
        let result = try DeepSeekAIService.parseResponse(data)
        #expect(result.tasks.map(\.title) == ["准备周报", "预约体检"])
    }
}

@MainActor
struct AITaskCreationTests {
    @Test func createsTasksAndSubtasksAndCanUndo() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "work", title: "工作")]
        let state = AppState(store: store)
        await state.bootstrap()
        let plan = [
            AIPlannedTask(title: "发布产品", notes: "发布说明", tags: ["工作"], subtasks: ["整理需求", "准备发布说明"]),
            AIPlannedTask(title: "预约体检")
        ]
        let count = await state.createTasksFromAIPlan(plan, targetListID: "work")
        #expect(count == 2)
        #expect(store.reminders.map(\.title) == ["发布产品", "整理需求", "准备发布说明", "预约体检"])
        let parent = store.reminders[0]
        #expect(store.reminders.dropFirst().prefix(2).allSatisfy { $0.parentReminderID == parent.stableLinkID })
        await state.undo()
        #expect(store.reminders.isEmpty)
    }
}

@Test func deepSeekFlashDefaultsAndLegacySettings() {
    let url = AIConfiguration.defaultBaseURL
    #expect(AIConfiguration().model == "deepseek-flash")
    #expect(AIConfiguration.storedModel(nil, baseURL: url) == "deepseek-flash")
    #expect(AIConfiguration.storedModel("deepseek-chat", baseURL: url + "/v1/") == "deepseek-flash")
    #expect(AIConfiguration.storedModel("deepseek-v4-pro", baseURL: url) == "deepseek-v4-pro")
    #expect(AIConfiguration.storedModel("deepseek-chat", baseURL: "https://gateway.example") == "deepseek-chat")
}
