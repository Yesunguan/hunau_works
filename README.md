# 湘农作业（hunau_works）

<p align="center">
  <img src="docs/images/app_icon.png" width="120" alt="湘农作业 App Icon" />
</p>

<p align="center">
  <strong>专为 macOS 26（Tahoe）打造的原生液态玻璃桌面作业提醒应用</strong><br/>
  基于 Swift 6 + SwiftUI + AppKit（<code>NSGlassEffectView</code> / <code>GlassEffectContainer</code> / <code>.glassEffect()</code>）构建
</p>

---

## 预览截图

| 标准桌面看板（440×580） | 宽屏双栏工作台（790×580） |
| :---: | :---: |
| <img src="docs/images/preview_standard.png" width="380" alt="标准桌面看板" /> | <img src="docs/images/preview_wide.png" width="460" alt="宽屏双栏工作台" /> |

| 迷你贴纸模式（310×390） | 全局悬浮快记栏（`⌥ + Shift + H`） |
| :---: | :---: |
| <img src="docs/images/preview_compact.png" width="280" alt="迷你贴纸模式" /> | <img src="docs/images/preview_quick_capture.png" width="420" alt="全局悬浮快记栏" /> |

<p align="center">
  <strong>可拆卸独立液态玻璃课表窗口（点击顶栏课表按钮弹出/关闭，可自由拖拽与缩放并记忆独立位置，支持湖南农大作息、单双周与 .ics 导入）</strong><br/>
  <img src="docs/images/preview_schedule.png" width="760" alt="可拆卸独立液态玻璃课表窗口" />
</p>

---

## 核心特性

- **macOS 26 原生液态玻璃（Liquid Glass）**
  - 外层窗口基于 AppKit `NSGlassEffectView` 实时折射桌面壁纸与高光边缘，支持切换 **清透折射（`.clear`）** 与 **标准液态（`.regular`）**、6 种色相微染、圆角调节与浅色/深色外观。
  - 顶部控制条与筛选胶囊使用 SwiftUI `GlassEffectContainer` 与 `.glassEffect()`，呈现自然流畅的玻璃融合与交互动效。
- **桌面常驻贴纸 & 一键置顶切换**
  - 默认停靠在壁纸与桌面图标上方（跨所有桌面空间显示，不遮挡正常办公窗口）。
  - 点击右上角图钉可随时切换 **桌面贴纸 ⇄ 始终置顶（Floating）**，并驻留顶部菜单栏实时显示未完成与逾期数量。
- **自由缩放三段式响应式布局**
  - **迷你贴纸（宽度 `< 350pt`）**：高密度紧凑卡片与倒计时。
  - **标准看板（`350pt – 659pt`）**：分组待办清单、科目胶囊筛选、底部快捷录入条与弹窗详情。
  - **宽屏工作台（`≥ 660pt`）**：左侧清单 + 右侧实时编辑面板（备注、子任务进度、提交链接与本地文件附件）。
- **视觉预警 + 系统通知双重提醒**
  - 实时倒计时与 4 级紧急色标（**已逾期 / 24h 内 / 3 天内 / 时间充裕**）。
  - 基于 `UNUserNotificationCenter` 的截止前本地通知（默认提前 1 天与 2 小时提醒，可自定义节点与免打扰静音）。
- **全键盘秒记 & 本地持久化备份**
  - 任意应用下按下 `⌥ + Shift + H`（无需辅助功能权限）呼出悬浮快记条，回车即存。
  - 数据本地保存于 `~/Library/Application Support/hunau_works/store.json`，支持设置内 JSON 导入导出备份与用户级 `LaunchAgent` 开机自启。
- **DeepSeek AI 智能安排与课表调度**
  - 在设置 →「DeepSeek AI」填入并验证 API Key（安全存于 macOS 钥匙串）后，主面板底部会自动解锁「✨ 告诉 AI 你的安排」输入框（迷你模式与课表窗口也会提供快捷入口）。
  - 支持用自然语言一次性**新增、修改、标为完成或删除**多项作业（含科目匹配、截止推迟、优先级调整、子任务增删改）与每周课程安排（自动映射到农大 6 大节作息、单双周与起止周，或更换教室/时间）。
  - 本地自动校验逾期、重复待办、课程时间冲突、模糊定位与删除/批量改写：无任何 ⚠ 提醒时直接生效并保留变更前完整快照支持一键「撤销」；存在 ⚠ 时弹出独立液态玻璃预览面板展示「改前 → 改后」对比确认。
  - 默认采用 `deepseek-flash` 并关闭深度思考（可在设置中按需开启深度思考或切换 `deepseek-v4-pro`），单次解析成本约 1 分钱。

- **可拆卸独立液态玻璃课表窗口**
  - 平时关闭保持主面板极简，点击顶栏「课表」按钮或菜单栏即可随时打开/关闭独立液态玻璃课表窗口；支持任意位置拖拽与自由缩放，自动记忆独立窗口坐标与尺寸，不随主窗口移动或隐藏而联动。
  - 预置湖南农业大学作息时间（6 大节联排 / 12 小节，支持大课/小课视图一键切换，默认大课模式与周一–周日 7 天显示），支持开学周次自动计算、单双周识别与「隐藏 / 半透明显示」非本周课程。
  - 顶部实时提示今日「正在上课 / 下节课及教室」，点击空格子快速排课，支持 WakeUp / 教务处 `.ics` 日历导入，课程卡片支持一键「为这门课记一条作业」联动，并可选开启课前提醒。

---

## 环境要求与构建安装

- **系统要求**：macOS 26.0 或更高版本（支持 Apple Silicon）
- **开发工具**：Swift 6.0+（仅需 Xcode Command Line Tools，无需完整 Xcode）

### 1. 运行核心单元测试

```bash
arch -arm64 swift run HunauWorksTestRunner
```

### 2. 编译打包并安装至 `/Applications/湘农作业.app`

```bash
./scripts/build_app.sh
```

脚本会自动编译 Apple Silicon Release 二进制、生成 `AppIcon.icns`、组装 `.app` Bundle、执行本地签名并安装到 `/Applications/湘农作业.app`。

---

## 目录结构

```text
hunau_works/
├── Package.swift                              # SwiftPM 工程定义（macOS 26+）
├── Sources/
│   ├── HunauWorksCore/                        # 数据模型、紧迫度、课表与 .ics、DeepSeek AI 解析/校验、持久化
│   └── HunauWorksApp/
│       ├── Resources/                         # 校徽图标资源 AppBadge.png
│       ├── HunauWorksAppMain.swift            # 应用入口与协调器
│       ├── Services/                          # 系统通知、全局快捷键、开机自启、钥匙串与 AI 协调器
│       ├── Window/                            # 桌面窗口、独立课表窗口、AI 预览窗口、快记面板、菜单栏
│       └── Views/                             # 三段式液态玻璃界面、AI 输入条、课表视图与设置面板
├── Tests/HunauWorksCoreTests/                 # 原生自动化测试执行器
├── scripts/
│   ├── generate_icon.swift                    # 圆形校徽 AppIcon.icns 生成器
│   └── build_app.sh                           # Release 构建与 .app 打包安装脚本
└── docs/
    ├── ROADMAP.md                             # 未来多端与功能扩展构想（iPhone / EventKit / Windows）
    └── images/                                # 实机渲染预览截图
```

---

## 未来规划（已记录待定）

关于对接苹果「提醒事项（EventKit）」实现 iPhone 无痛联动、iOS 26（WidgetKit）移植以及 Windows 端方案的技术评估与构想，已整理在 [docs/ROADMAP.md](docs/ROADMAP.md)。
