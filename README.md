# DayPulse

纯离线、零敏感权限的个人作息与日程记录 Android 应用（Flutter）。

> **DayPulse** is a lightweight, offline-first personal daily schedule and time-log Android app built with Flutter. It requests zero sensitive permissions, disables cloud backup (`android:allowBackup="false"`), keeps all calculation and export logic as pure Dart functions, and ships with full JSON backup/rollback and formula-safe CSV/Markdown exports.

| 今日打卡（浅色） | 统计与导出（浅色） | 统计与导出（深色） |
| :---: | :---: | :---: |
| ![今日打卡](docs/images/today-light.png) | ![统计与导出浅色](docs/images/stats-light.png) | ![统计与导出深色](docs/images/stats-dark.png) |

## 核心特性

- **零敏感权限 & 纯离线**：Manifest 声明零危险权限，且显式设置 `android:allowBackup="false"`，所有记录仅存本地，无需账号、无云端同步、无遥测。
- **极简依赖**：运行时仅依赖 `shared_preferences`、`path_provider` 与 `share_plus` 三个基础包（外加 Flutter SDK 内置 `flutter_localizations`）。
- **单手秒级打卡与防串日设计**：支持出门 / 到岗 / 午休 / 离岗 / 到家节点记录、撤销与自学计时；文本框防抖绑定发起日期，切日、退后台与改设置前强制落盘，杜绝跨日写串。
- **独立 `Timer` 悬浮提示胶囊**：绕开 Material `SnackBar` 在开启系统无障碍服务（`accessibleNavigation == true`）时忽略 `duration` 常驻遮挡主按钮的问题，固定锚定在摘要行下方且自动消退。
- **纯函数计算与统计聚合**：作息净工时、标准午休重叠扣除、跨午夜 `+1` 处理、加班统计、自然周切片与阈值预警全部沉淀在 `lib/logic/calc.dart`，与 UI 完全解耦。
- **多格式导出与安全备份**：
  - **JSON 备份 / 恢复 / 回退**：严格校验 `app`、`schemaVersion`、`exportedAt` 与记录字段，恢复前自动保存 `preRestoreSnapshot` 支持一键回退。
  - **Markdown 导出**：周报汇总、月度汇总与每日明细表（自动转义表格分隔符与换行）。
  - **CSV 导出**：UTF-8 BOM（`\uFEFF`）+ CRLF（`\r\n`）+ RFC 4180 转义 + 前置 `'` 防电子表格公式注入，兼容 Windows Excel 直接打开。
- **可调作息参数**：支持 9 项作息与阈值配置（起始日期、上下班与午休时段、半天结束时间、晚走阈值与提醒天数等）。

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
docs/         # 架构与契约文档（DESIGN.md）、README 截图目录（images/）
```

更完整的数据 schema、计算口径与导出契约见 [`docs/DESIGN.md`](docs/DESIGN.md)。

## 自动化测试

最近一次在 Flutter 3.47.1 / Dart 3.13.1 实跑覆盖 `test/` 下 5 个测试文件（共 **56** 项测试用例），涵盖日期/时间校验、跨午夜与午休重叠、加班统计、自然周切片、CSV BOM 与公式注入防护、JSON 校验与恢复回退、防串日防抖以及无障碍模式下提示胶囊自动消退。

```bash
flutter pub get
flutter analyze
flutter test
```

## 本地构建与 Release 签名

- **环境要求**：Flutter 3.47.1+ / Dart 3.13.1+、JDK 17、Android SDK（API 36）。
- **包名**：`io.github.wuyehaixww.daypulse`
- **版本**：见 [`VERSION`](VERSION) 与 [`pubspec.yaml`](pubspec.yaml)（当前 `0.2.0+4`）。

> 本仓库的 `release` 构建**禁止静默回退为 debug 签名**；缺少签名配置时 Gradle 会直接报错阻断。

1. 将 [`android/key.properties.example`](android/key.properties.example) 复制为 `android/key.properties` 并填入你的 keystore 信息（`android/key.properties` 与 `*.jks` / `*.keystore` 已被 `.gitignore` 忽略，**切勿提交**）：
   ```properties
   storePassword=YOUR_STORE_PASSWORD
   keyPassword=YOUR_KEY_PASSWORD
   keyAlias=YOUR_KEY_ALIAS
   storeFile=upload-keystore.jks
   ```
   也可以不建该文件，改用环境变量：`DAYPULSE_STORE_FILE`、`DAYPULSE_STORE_PASSWORD`、`DAYPULSE_KEY_ALIAS`、`DAYPULSE_KEY_PASSWORD`。
2. 构建 Release APK：
   ```bash
   flutter build apk --release
   ```
   产出位于 `build/app/outputs/flutter-apk/app-release.apk`。

## 数据备份与升级提示

- 本应用开启 `android:allowBackup="false"` 且数据仅存本机，**卸载应用或清除数据会永久丢失记录**。
- 换机、重装、或从旧包名迁移至 `io.github.wuyehaixww.daypulse` 前，请先在应用「统计 → 更多导出与备份」中复制/分享 **JSON 备份**，安装新版本后再通过「恢复备份」导入。
- 同签名同包名覆盖安装不会丢失本地数据。

## License

[MIT License](LICENSE) © 2026 wuyehaixww-hub
