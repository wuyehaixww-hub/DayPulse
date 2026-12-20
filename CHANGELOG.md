# Changelog

All notable changes to DayPulse are documented in this file.

## [0.2.0] - 2026-11-30

### Added
- 自然周切片、周期翻页与统计聚合纯函数（`lib/logic/calc.dart`）。
- 统计页渐进式披露 UI（`lib/pages/stats_page.dart`）与 9 项作息/阈值设置面板（`lib/pages/settings_sheet.dart`）。
- 周报、月度汇总、Markdown 明细表与 UTF-8 BOM / CRLF / RFC 4180 / 防公式注入 CSV 导出（`lib/logic/export.dart`）。
- 未完成日期小红点提醒与一键跳转补录。
- 共享非位移、独立 `Timer` 悬浮提示胶囊（`lib/theme/day_pulse_widgets.dart`），规避无障碍模式下 `SnackBar` 常驻遮挡问题。
- 公开版工程规范：包名调整为 `io.github.wuyehaixww.daypulse`，接入强制校验的 Release 签名配置（缺少签名时阻断构建，禁止回退 debug 签名）。

### Verified
- 自动化测试扩充至 56 项，覆盖数据模型、计算口径、导出契约、防串日与无障碍提示自动消退。

## [0.1.0] - 2026-11-30

### Added
- Android Flutter 工程骨架与极简依赖（`shared_preferences`、`path_provider`、`share_plus`）。
- 固定 schema 本地存储（`records_v1` / `settings_v1` / `meta_v1`）与带校验/回退快照的 JSON 备份恢复。
- 今日打卡页、防抖绑日机制、跨午夜 `+1` 处理与零敏感权限配置（`allowBackup="false"`）。
