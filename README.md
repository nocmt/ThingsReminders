# ThingsReminders

原生 macOS 任务管理应用，使用 SwiftUI + AppKit 构建，以 Apple 提醒事项和日历为数据底座。当前版本重构了任务工作区、任务详情、侧栏导航、日期与时间段选择、检查事项和 Markdown 编辑体验，同时保持 EventKit 双向同步与 Markdown 可移植性。

![ThingsReminders 任务工作区](docs/screenshots/workspace.png)

> README 截图使用演示数据生成，不包含真实提醒事项。

## 功能亮点

- **原生 macOS 体验**：三栏任务工作区、侧栏、菜单栏命令、右键菜单、原生窗口与深浅色外观。
- **任务详情**：日期与时间段、重复与截止日期、优先级、标签、子任务、检查事项、置顶、副本、放弃、Markdown 导出与打印。
- **清单与分组**：清单、子清单、分组进度、拖动排序、跨清单移动、合并与归档。
- **多种视图**：所有、今天、最近 7 天、计划、随时、日历、四象限、已完成、已放弃和垃圾桶。
- **快速录入**：新建任务时识别日期和时间，支持全局悬浮快速录入。
- **搜索与筛选**：`⌘F` 快速查找任务、标签和清单，并组合筛选排期、优先级和标签。
- **番茄专注**：支持番茄计时与正计时，可关联任务，记录今日和累计专注统计。
- **AI 创建待办**：设置中配置 DeepSeek API，AI 助手通过 `create_tasks` 工具生成任务和子任务，确认预览后写入提醒事项。
- **按周导出 Markdown**：按完成日归周、按清单和分组整理，支持半年、季度快照与可更新的年报。
- **iCloud 友好**：任务和日历继续由 Apple EventKit 管理，应用偏好和导出文件可放在 `Documents/ThingsReminders` 中随 iCloud 同步。

## 界面预览

<table>
  <tr>
    <td width="50%" align="center"><img src="docs/screenshots/date-range.png" alt="日期与时间段"><br><b>日期与时间段</b><br>开始、结束日期与时间，支持全天和持续时间摘要</td>
    <td width="50%" align="center"><img src="docs/screenshots/markdown.png" alt="Markdown 编辑与大纲"><br><b>Markdown 编辑与大纲</b><br>格式工具栏、快捷键与可折叠标题大纲</td>
  </tr>
  <tr>
    <td width="50%" align="center"><img src="docs/screenshots/matrix.png" alt="四象限"><br><b>四象限</b><br>按优先级分组展示，支持拖动调整象限</td>
    <td width="50%" align="center"><img src="docs/screenshots/export.png" alt="按周导出 Markdown"><br><b>按周导出 Markdown</b><br>预览、复制、另存为和更新已有年报</td>
  </tr>
</table>

## 任务与详情

- 任务行右键提供今天、明天、七天后、自定义和清除日期。
- 自定义日期使用大尺寸月历，支持月份切换和回到今天。
- 时间段支持单日与跨天安排，可设置开始/结束日期和时间，或切换为全天。
- 日期与时间字段使用自绘圆角控件和自绘选择器，不依赖系统日期选择面板。
- 检查事项支持回车连续添加、点击标题编辑、拖动排序和 Backspace 删除。
- 任务正文提供 Markdown 工具栏，支持一至三级标题、粗体、斜体和 `==高亮==`。
- 快捷键：`⌘B` 粗体、`⌘I` 斜体、`⌘⇧H` 高亮、`⌘⌥1/2/3` 标题级别、`⌘⌥O` 标题大纲。
- 包含 `#` 标题时，可在大纲中折叠查看章节内容。正文仍以 Markdown 原文保存到提醒事项备注。
- 支持附件：粘贴截图会复制到应用目录，选择文件会保存快捷引用，点击附件即可快速打开。
- 支持子任务、检查项、标签、优先级、置顶、创建副本、放弃、重新开始和撤销重做。

![自定义日期选择器](docs/screenshots/date-picker.png)

## 侧栏与视图

- 侧栏依次展示智能列表、清单与分组、标签、已完成、已放弃和垃圾桶。进入某个主清单或其子清单时，会自动展开当前主清单并收起其他主清单。「所有」位于「今天」上方，包含全部活跃任务与逾期任务。
- 「已完成」按实际完成日分组，显示星期与任务数量，可按天折叠并分页加载。
- 「已放弃」是独立页面，显示放弃任务数量，可直接重新开始任务。
- 「垃圾桶」保留本应用删除的任务，支持还原或确认后彻底删除。
- 日历视图可切换月/周布局，叠加显示系统日历事件和任务。
- 四象限使用高、中、低、无优先级映射重要紧急矩阵，支持拖动任务调整优先级。

## 番茄专注

- 左侧导航栏提供「番茄专注」入口。
- 任务右键菜单和详情菜单可直接开始番茄专注或正计时。
- 番茄计时默认 25 分钟，点击表盘时间可在 1–180 分钟内调整并持久保存；正计时从 12 点位置逐秒累加，并保留 12 个由新到旧逐渐变淡的刻度，暂停后手动结束并保存。两种模式不足 5 分钟结束时均不记录，并在首次发生时提示一次。
- 专注记录保存在 `~/Documents/ThingsReminders/focus-sessions.json`，右侧显示今日番茄、今日专注时长、总番茄和总专注时长。

## 快速录入与搜索

- 新建任务时可识别「明天下午三点半开会」「下周一 09:00 交周报」「12月25日聚餐」「30分钟后取快递」等表达。
- 识别结果可在提交前预览、取消或手动改期，已有时刻会由 Apple 提醒事项触发通知。
- 默认全局快速录入快捷键为 `⌃⌥ Space`，无需辅助功能或输入监控权限。
- `⌘F` 搜索任务、标签和清单，支持排期、优先级、标签和关键词组合筛选。

## AI 助手

- 左侧导航栏「搜索」下方提供「AI 助手」入口。
- 在 `ThingsReminders → 设置…` 中配置 DeepSeek API Key、Base URL 和模型，默认模型为 `deepseek-chat`。API Key 保存在 macOS 钥匙串。
- 对话框支持自然语言输入和多轮修改，AI 通过 `create_tasks` 工具返回结构化任务、日期、优先级、标签和子任务。
- 生成结果先显示预览，可选择目标清单，确认后才创建提醒事项，并支持撤销。
- AI 只负责创建待办，不参与周报和年报内容生成。

## 按周导出 Markdown

从「文件 → 按周导出 Markdown…」或左侧栏的导出按钮打开。

- 每周从周一开始，已完成任务按实际完成日归周，未完成任务按排期归周。
- 默认输出完成项，可按清单、分组、完成时间和备注整理。
- 支持复制、另存为 UTF-8 文件，以及半年、季度和全年范围。
- 全年导出生成可更新的年报。「更新已有年报」只替换自动标记区，保留区域外的手写总结。

## 数据与同步

- 任务、清单、标签、日期、重复规则和完成状态保存在 Apple 提醒事项中。
- 日历视图直接读取系统日历，不复制或接管日历事件。
- 偏好文件位于 `~/Documents/ThingsReminders/preferences.json`，附件索引与粘贴截图位于 `~/Documents/ThingsReminders/attachments.json` 和 `attachments/`，专注历史位于 `focus-sessions.json`，开启 iCloud 云盘的「桌面与文稿」后可跨设备同步。
- 检查项、子任务关联、标签和截止日期以可读的 Markdown/元数据保存在提醒事项备注中。
- 垃圾桶会把任务标为已完成并写入还原标记，共享提醒事项的其他成员可以看到该变更。

## 安装使用

1. 前往 [Releases](https://github.com/nocmt/ThingsReminders/releases) 下载最新的 `ThingsReminders-<版本>.dmg`。如果当前尚未发布安装包，可按下方步骤在本地构建。
2. 打开 DMG 并将 `ThingsReminders.app` 拖入「应用程序」文件夹。
3. 首次启动若因 ad-hoc 签名触发 Gatekeeper 提示，请右键点击应用并选择「打开」。
4. 按提示授予「提醒事项」和可选的「日历」访问权限。

## 本地开发

### 环境要求

- macOS 14.0+
- Swift 5.10+ / Command Line Tools

### 常用命令

```bash
# 运行全部测试（Swift Testing）
./scripts/test.sh

# 构建 Release 应用包，并自动推进 VERSION 补丁版本
./scripts/build-app.sh

# 保持当前版本构建
./scripts/build-app.sh --no-bump

# 打包 DMG
./scripts/package-dmg.sh
```

如重新构建后提醒事项权限反复重置，可在钥匙串中创建自签名代码签名证书，并通过 `--sign-identity <id>` 传入 `scripts/build-app.sh`。

## 许可证

本项目基于 [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)（`LicenseRef-MITNC-1.0`）发布。

项目最初来自 [wudanyang6/ThingsReminders](https://github.com/wudanyang6/ThingsReminders)，本项目在其基础上继续扩展任务工作区与 macOS 原生交互。
