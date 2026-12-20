# DayPulse 设计与契约说明

本文档面向开发者与开源用户，概括 DayPulse（`v0.2.0`）的架构分层、存储 schema、核心计算规则与导出契约。

## 1. 架构分层

```text
pages/  ──▶  logic/today_controller.dart  ──▶  data/store.dart (AppStore)
  │                     │
  ▼                     ▼
theme/          logic/calc.dart + logic/export.dart  (纯函数，无 IO/UI 依赖)
                        │
                        ▼
                     models/
```

- **单向数据流**：页面通过 `TodayController` 发起打卡、撤销、编辑与设置更新；状态变更经防抖绑定日期后写入 `AppStore`。
- **零 IO 纯函数层**：`calc.dart` 与 `export.dart` 仅依赖 Dart 标准库与 `models/`，便于进行确定性单元测试。
- **可测存储抽象**：`AppStore` 使用 `abstract interface class` 定义读写契约，默认实现基于 `shared_preferences`，单测可直接注入内存实现。

## 2. 本地存储 Schema（`v1`）

| 存储键 | 内容 | 说明 |
|---|---|---|
| `records_v1` | `Map<String, DayRecord>` | 以 `YYYY-MM-DD` 为键，跳过空记录并按键排序序列化；加载时严格校验键与 `record.date` 一致 |
| `settings_v1` | `Settings` | 包含 `startDate`、`workStart`、`lunchStart`、`lunchEnd`、`workEnd`、`halfDayEnd`、`lateThreshold`、`halfDayLateThreshold`、`lateAlertDays` 共 9 项参数 |
| `meta_v1` | `AppMeta` | 包含 `lastBackupAt`、`studyTimer`（持久化自学计时状态，支持强杀恢复）、`preRestoreSnapshot`（恢复前快照，支持回退） |

## 3. 核心计算口径（`lib/logic/calc.dart`）

- **跨午夜处理**：支持跨午夜的离岗/到家节点在时间 `< 05:00` 时自动加 `1440` 分钟，并在界面显示 `+1` 标记。
- **午休重叠扣除**：按实际在岗区间与标准午休时段的 `overlap` 计算扣除分钟数，避免写死固定午休时长导致半天班或迟到算错。
- **加班时长**：独立纯函数 `calcOvertimeMinutes`：休息日/请假日的在岗净工时全部计为加班；工作日/半天班仅统计超过 `workEnd` / `halfDayEnd` 且扣除午休重叠后的时长。
- **日类型**：`DayType` 支持 `work`（工作日）、`halfDay`（半天）、`rest`（休息）、`leave`（请假），按星期默认并允许单日手动覆盖。
- **防串日防抖**：编辑备注、关键词或自学分钟数时，防抖回调绑定发起时的 `dateKey`，切日、进后台或修改设置前立即执行 flush。

## 4. 导出与备份契约（`lib/logic/export.dart`）

- **JSON 备份**：文件名格式 `daypulse_backup_YYYYMMDD_HHmm.json`，顶层固定包含 `app: "DayPulse"`、`schemaVersion: 1`、`exportedAt`、`settings`、`records`。恢复前校验全部字段，失败抛出 `BackupValidationException` 且不覆盖既有数据。
- **Markdown 导出**：提供周报汇总、月度汇总与每日明细表；单元格转义 `|` 与换行符，防止破坏表格结构。
- **CSV 导出**：
  - 前置 UTF-8 BOM（`\uFEFF`），行尾固定 `\r\n`；
  - 字段遵循 RFC 4180 转义；
  - 对易触发电子表格公式执行的文本前置单引号 `'`（公式注入防护）。

## 5. 隐私、权限与无障碍设计

- **零敏感权限**：Android Manifest 不声明网络、存储、定位、通讯录等危险权限；`android:allowBackup="false"` 禁止系统云端备份。
- **无障碍友好提示**：统一使用 `FloatingNoticeController` + `FloatingNoticeCapsule`（`lib/theme/day_pulse_widgets.dart`）配合独立 `Timer` 定时消退，规避 Material `SnackBar` 在开启无障碍导航时忽略超时并常驻遮挡底部按钮的问题。
- **真机辅助脚本**：`scripts/` 下的 PowerShell 7+ 脚本已完全参数化，可通过 `-Serial` 与环境变量 `ADB_PATH` / `ANDROID_HOME` / `ANDROID_SDK_ROOT` / `DAYPULSE_PACKAGE_ID` 指定设备、SDK 与包名。
