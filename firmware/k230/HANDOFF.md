# TapCall 视觉检测交接

当前工作在 `experimental/k230-urfd-evaluation`，从 `main` 的 `2d461af` 开始。
本阶段用于离线演示和验证。桌面回放工具不会向手机或底座发警报。
新加的复核判断只用于诊断。不要把复核信号接到自动求助流程。

## 接手后先做什么

1. 使用自己的账号取得仓库访问权限，检出实验分支。先看
   [回放说明](VIDEO_REVIEW.md)、[早期评测记录](URFD.md) 和 [设备说明](README.md)。
2. 已安装工具的本机用户可以双击 `~/Applications/TapCall 摔倒检测.app`。
   切换系统用户后，请按[独立环境安装步骤](VIDEO_REVIEW.md#set-up-another-workstation)
   建立自己的环境。不要共享账号、密钥或整个会话目录。
3. 选择“示例视频”或拖入 MP4。优先试“摔倒 03”“画面边缘 18”
   和“日常活动 33”。本次桌面结果分别为 6.391 秒出现持续低位、
   1.534 秒出现下缘运动、没有标记。广角样本在 1.344 秒出现追踪中断后的运动。
   这些时间来自视频时间轴。换解码器、模型或取景后可能有变化。
4. 需要验证板载模型时，点击事件定位，再导出板端复测片段。
   在 IDE 中打开生成的脚本，确认 `TEST_ONLY = True` 和 `UART OFF`。
   不写启动文件。上一版曾在设备上逐帧校验 122 帧。本轮运行新版回放时
   USB 连接中断，重试握手超时。下一步优先用 18 号样本复测，再测广角样本。
5. 继续优化前先读[评测口径和后续方向](VIDEO_REVIEW.md#measured-behavior)。
   公开样本已经用于调试。应另留未参与调参的录像，记录俯卧撑等误报场景，
   并分开统计规则确认和疑似事件。

## 开发约定

- 简体中文沟通。代码、界面、日志和文档不使用表情符号。用户文案保持品牌中立。
- 一次只处理一个实验分支。明确列出要暂存的文件，保留未跟踪内容。
  不修改或删除 `lib/splash.dart`，不改动底座 PIR 或云端计费设置。
- 手机界面保持高对比大按钮。文本输入使用防抖保存或局部更新。
  保留本地求助确认和既有通话返回流程。
- 视频、训练参数、姿态缓存、带图像的脚本及设备日志保留在仓库外。
  工作目录通常为仓库同级的 `k230-eval`。安装版只依赖自己的本地运行环境。
- 运行视觉测试时使用 `python3 -B -m unittest discover -s firmware/k230` 和
  `python3 -B firmware/k230/sim_test.py --html /tmp/tapcall-sim.html`。
  完整视频测试需要安装桌面依赖。涉及手机端时运行 `flutter analyze`、
  `flutter test` 和 `(cd android && ./gradlew :app:testDebugUnitTest)`。

## 新对话可用的开场白

> 继续开发 TapCall 的视觉摔倒检测。在 experimental/k230-urfd-evaluation 分支，
> 请先读 firmware/k230/HANDOFF.md 和 VIDEO_REVIEW.md。优先复测关闭 UART
> 的板端回放，检查 18 号及广角样本，保留原有开发规范。用简体中文沟通。
