# SkyDriver Test Demo

[English](README.md) | [简体中文](README.zh-CN.md)

**[SkyPro](https://github.com/tu95/skydriver) 配套原生 macOS 测试靶子应用**（Apple Silicon / macOS 13+）。

用于独立验证 macOS 两条底层系统边界：

1. **窗口防截屏边界（`NSWindow.sharingType`）**：默认以 `sharingType = .none` 启动，模拟受保护窗口；支持一键切换 `sharingType` 及自带截图对比，直观验证 SkyPro 窗口镜像效果。
2. **输入事件来源检测（`CGEvent`）**：监听窗口收到的全部鼠标 / 键盘 / 拖拽（含中键拖拽）/ 滚轮（含横向滚动）/ `SystemDefined` 事件，读取 `f41`（来源 PID）、`f87`（IOHID 设备 ID）、`f42`（userData）、`f45`（stateID），按通用规则实时判定并同步写入日志，供 SkyPro 端到端测试套件校验。

---

## 目录结构

```text
├── src/
│   ├── main.swift                  # 应用入口
│   ├── ProcessResolver.swift       # libproc / NSRunningApplication 进程名解析
│   ├── EventModels.swift           # 类型化 CGEvent 字段、判定模型与纯函数分类器
│   ├── EventLogWriter.swift        # POSIX O_APPEND 追加 + 原地 O_TRUNC 截断日志器
│   ├── ClickTargetView.swift       # 交互式点击坐标靶区（多色命中点标记）
│   └── MainWindowController.swift  # 主窗口 UI、事件监听器、控件与截图预览
├── resources/
│   └── Info.plist
├── tests/
│   └── test_classifier.swift       # 分类器、PID 解析与日志器单元测试
├── build.sh
└── Makefile
```

---

## 判定规则（通用）

| 条件 | 判定 | 说明 |
|---|---|---|
| `f41 == 0 && f87 != 0 && f42 == 0` | `✅硬件/放行` | 真实硬件或内核级虚拟 HID 事件 |
| `f41 != 0` | `🚨合成/告警` | 用户态进程合成注入（同时覆盖异常负 PID） |
| `f41 == 0 && f87 == 0`（点击 / 按键） | `⚠️异常/无f87` | 缺少 IOHID 硬件设备 ID |
| `f41 == 0 && f87 != 0 && f42 != 0` | `⚠️带f42标记` | 携带非零 `userData` 标记（十六进制展示） |
| 无前置 `CGEvent` 的控件/文本变更 | `⚡无事件/AX` | 疑似通过 `AXUIElement` 直接触发 |

---

## 构建、测试与运行

```bash
# 运行单元测试（分类器 + POSIX 日志器）
make test

# 构建 SkyDriverTestDemo.app（默认 ad-hoc 签名）
./build.sh

# 构建并安装到 /Applications
./build.sh --install
open /Applications/SkyDriverTestDemo.app
```

如需指定本机签名证书：

```bash
CODESIGN_ID="<identity>" ./build.sh
```

---

## 与 SkyPro 联调

1. 启动 `SkyDriverTestDemo.app`。
2. 启动 [SkyPro](https://github.com/tu95/skydriver)，确保三项强制前置条件全部绿灯（屏幕录制、辅助功能、内核虚拟 HID）。
3. 在 SkyPro 仓库运行端到端测试：

```bash
python3 tests/run_e2e_suite.py
```

事件日志默认写入 `/tmp/skydriver_testdemo_events.log`（支持通过 `SKYPRO_E2E_TARGET_LOG` 或 `SKYDRIVER_E2E_TARGET_LOG` 环境变量自定义路径）。

---

## License

[MIT](LICENSE)
