# DayPulse

纯离线、零敏感权限的个人作息与日程记录 Android 应用（Flutter）。

> **DayPulse** is a lightweight, offline-first personal daily schedule and time-log Android app built with Flutter. It requests zero sensitive permissions, disables cloud backup (`android:allowBackup="false"`), keeps all calculation and export logic as pure Dart functions, and ships with full JSON backup/rollback and formula-safe CSV/Markdown exports.

**[下载最新 APK（GitHub Releases）](https://github.com/wuyehaixww-hub/DayPulse/releases/latest)** · [架构与契约文档](docs/DESIGN.md) · [变更记录](CHANGELOG.md)

| 今日打卡（浅色） | 统计与导出（浅色） | 统计与导出（深色） |
| :---: | :---: | :---: |
| ![今日打卡](docs/images/today-light.png) | ![统计与导出浅色](docs/images/stats-light.png) | ![统计与导出深色](docs/images/stats-dark.png) |

## 下载与安装

- **直接安装（推荐）**：前往 [GitHub Releases](https://github.com/wuyehaixww-hub/DayPulse/releases/latest) 下载 `DayPulse-v0.2.0-release.apk`（Android），校验 SHA256 后直接安装即可，**无需任何编译环境**。
- **数据备份提醒**：本应用开启 `android:allowBackup="false"` 且数据仅存本机，**卸载或清除数据会永久丢失记录**。换机或重装前，请先在「统计 → 更多导出与备份」中复制/分享 **JSON 备份**，新装后通过「从剪贴板恢复」导入。同包名（`io.github.wuyehaixww.daypulse`）同签名后续版本可直接覆盖升级。

## 核心亮点

- **零敏感权限 & 纯离线**：Manifest 零危险权限、`android:allowBackup="false"`，无账号、无联网、无遥测；运行时仅依赖 `shared_preferences`、`path_provider`、`share_plus` 三个基础包。
- **单手秒级打卡 & 防串日设计**：支持出门 / 到岗 / 午休 / 离岗 / 到家记录、撤销与自学计时；文本框防抖绑定发起日期，切日、退后台与改设置前强制落盘。
- **独立 `Timer` 悬浮提示胶囊**：绕开 Material `SnackBar` 在系统无障碍模式（`accessibleNavigation == true`）下忽略 `duration` 常驻遮挡主按钮的问题，固定锚定摘要行下方并自动消退。
- **纯函数计算与统计聚合**：净工时、标准午休重叠扣除、跨午夜 `+1`、加班统计、自然周切片与阈值预警全部解耦在 `lib/logic/calc.dart`，与 UI 完全分离。
- **多格式导出与安全备份**：
  - **JSON 备份 / 恢复 / 回退**：严格校验字段，恢复前保存 `preRestoreSnapshot` 支持一键回退。
  - **Markdown 导出**：周报汇总、月度汇总与每日明细表（自动转义 `|` 与换行）。
  - **CSV 导出**：UTF-8 BOM + CRLF + RFC 4180 转义 + 公式注入防护，兼容 Excel 直接打开。
- **可调作息参数**：支持 9 项作息与阈值配置及未完成日期小红点提醒。

## 工程结构

```text
lib/
  models/     # 不可变数据模型与校验（day_record.dart、settings.dart）
  data/       # 本地持久化抽象与存储键（records_v1 / settings_v1 / meta_v1）
  logic/      # 纯函数计算（calc.dart）、导出与备份校验（export.dart）、状态协调（today_controller.dart）
  theme/      # 浅/深色主题与独立 Timer 悬浮胶囊（app_theme.dart、day_pulse_widgets.dart）
  pages/      # 今日页、统计页、设置面板、备份/导出操作
test/         # 56 项自动化单元与 Widget 冒烟测试
scripts/      # 参数化真机辅助脚本（PowerShell 7+ / adb）
docs/         # 架构与契约文档（DESIGN.md）、演示截图（images/）
```

## 自动化测试

最近一次实跑（Flutter 3.47.1 / Dart 3.13.1）通过 `test/` 下 5 个测试文件共 **56** 项用例，覆盖日期/时间校验、跨午夜与午休重叠、加班与自然周聚合、CSV BOM 与公式注入防护、JSON 校验与恢复回退、防串日防抖以及无障碍模式下提示胶囊自动消退。

```bash
flutter pub get
flutter analyze
flutter test
```

<details>
<summary><strong>从源码构建（仅开发者 / 二次编译需要）</strong></summary>

- **环境**：Flutter 3.47.1+ / Dart 3.13.1+、JDK 17、Android SDK（API 36）。
- **包名与版本**：`io.github.wuyehaixww.daypulse`，见 [`VERSION`](VERSION) / [`pubspec.yaml`](pubspec.yaml)。
- **正式签名**：`release` 构建缺少签名时会直接报错阻断（禁止回退 debug 签名）。将 [`android/key.properties.example`](android/key.properties.example) 复制为 `android/key.properties` 填入本地 keystore 信息（或改用 `DAYPULSE_*` 环境变量，详见模板注释），然后执行：

```bash
flutter build apk --release
```

产出位于 `build/app/outputs/flutter-apk/app-release.apk`。更多设计与契约见 [`docs/DESIGN.md`](docs/DESIGN.md)。

</details>

## License

[MIT License](LICENSE) © 2026 wuyehaixww-hub
