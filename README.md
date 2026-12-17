# SkyDriver Test Demo

**SkyDriver 配套测试靶子应用**（Apple Silicon / macOS 13+）。

这是一个独立的原生 macOS 测试窗口，用于验证 [SkyDriver](https://github.com/tu95/skydriver) 的两项能力：

- **窗口镜像**：默认把窗口 `sharingType` 设为 `.none`，模拟被保护窗口（系统截屏拿不到像素）；可一键切换 `sharingType` 并用内置截图验证 SkyDriver 镜像后能否截到真实内容。
- **输入事件来源检测**：监听窗口收到的鼠标 / 键盘 / 滚轮 / SystemDefined 事件，读取 `f41`（来源 PID）、`f87`（设备 ID）、`f42`（userData）、`f45`（stateID）等字段，按通用规则判定事件来源并同步写入日志，供 SkyDriver 端到端测试套件校验。

应用对所有调用方一视同仁，不针对任何特定应用。

## 界面与功能

- 顶部显示当前 `sharingType` 状态（none / readOnly / readWrite），可点击按钮切换。
- 三个可点击测试按钮、一个点击靶区、一个文本输入框（支持点击聚焦、打字、Cmd+V 粘贴、回车或点发送）。
- 实时事件日志与判定横幅：每条事件记录来源 PID、设备 ID、状态、userData 和判定结果。
- 内置截图按钮：临时切到 `readOnly` 并调用系统截图，用于对比镜像前后效果。

## 判定规则（通用）

| 条件 | 判定 |
|---|---|
| `f41 == 0 && f87 != 0 && f42 == 0` | 硬件事件 / 放行 |
| `f41 > 0` | 合成事件（来源进程 PID 非 0） |
| `f41 == 0 && f87 == 0`（点击 / 按键） | 异常：缺少硬件设备 ID |
| `f41 == 0 && f87 != 0 && f42 != 0` | 带 userData 标记 |

事件日志默认写入 `/tmp/skydriver_testdemo_events.log`。

## 构建与运行

```bash
./build.sh            # 构建 SkyDriverTestDemo.app（ad-hoc 签名）
./build.sh --install  # 构建并安装到 /Applications
open /Applications/SkyDriverTestDemo.app
```

如需指定本机签名证书：`CODESIGN_ID="<identity>" ./build.sh`。

## 与 SkyDriver 联调

1. 启动 `SkyDriverTestDemo.app`。
2. 启动 SkyDriver 并授予辅助功能与屏幕录制权限。
3. 在 SkyDriver 仓库运行：

```bash
python3 tests/run_e2e_suite.py
```

测试套件默认查找进程 `SkyDriverTestDemo` 与日志 `/tmp/skydriver_testdemo_events.log`，会自动激活本应用窗口并执行 32 项双模式端到端用例。

## License

[MIT](LICENSE)
