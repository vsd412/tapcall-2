# 手机 IMU 离线回放与评测

[拿取与起身验证 / 拿取與起身驗證 / Handling and rising](PHASE.md) · [Android 采集指南 / Android 採集指南 / Android recording guide](recorder/Guide.txt) · [实机评测 / 實機評測 / Evaluate ZIPs](Validate.command)

手机和 USB 实时演示都运行 v2。Mac 回放另显示复核 B，复核 C 仅在离线评测运行。

手機和 USB 即時示範都執行 v2。Mac 回放另顯示複核 B，複核 C 僅供離線評測。

Phones and USB Live use v2. Mac replay also shows review B. Review C runs only in the offline evaluation.

## 简体中文

在 Mac 上双击 [Open.command](Open.command)。终端显示本机网址并打开浏览器，按 Control-C 退出。应用只监听 127.0.0.1，无需手机、ADB 或摄像头，不会发起电话、短信或 SOS。首次编译可能联网获取 Gradle 依赖。下载公开数据需显式使用下方命令。

先按来源和采样条件选择一组记录。选择“拿手机通话”和“FP 误报”可查看 v2 出错的例子。点击曲线定位，使用播放、变速、循环、前后单帧或最高分按钮检查窗口。虚线表示阈值，竖线及圆点表示两种算法经冷却后的触发。蓝色区域是已知标注，红色区域是采样中断。模型分数来自最近的完整窗口。手机图形仅示意瞬时加速度方向，不能还原航向、运动轨迹或人体姿势。

下表自动统计筛选范围，包含 A（加速度）与 A+G（另有陀螺仪）的分组。两种算法只用 A。下载链接导出整个样本库。选择 FP 或 FN 后的结果只适合查错，恢复“全部”再看总体指标。参阅 [基线与审查](BASELINE.md)。

## 繁體中文

在 Mac 上雙擊 [Open.command](Open.command)，用 Control-C 結束。瀏覽器只連接本機，無需手機，不會撥號、傳簡訊或啟動 SOS。首次編譯可能下載 Gradle 相依套件。公開資料需以以下指令另行下載。

選擇來源、取樣條件及動作，以「拿手機通話」和「FP 誤報」查看錯誤。點擊曲線定位，可變速、循環、逐幀或跳到最高分。虛線是閾值，直線與圓點是冷卻後的觸發，藍色為已知標註，紅色為取樣中斷。手機圖示僅示意瞬時加速度方向，無法還原航向、軌跡或人體姿勢。表格統計篩選結果，下載檔案涵蓋全部記錄。A+G 含陀螺儀，兩種演算法都只用加速度。查看整體指標時請清除結果篩選。

## English

Double-click [Open.command](Open.command) on macOS. Stop with Control-C. The local server needs no phone and cannot place calls, send texts or start SOS. The first build may fetch Gradle dependencies. Download public data explicitly with the commands below.

Select a dataset, sampling profile and activity. Filter “Making a call” by FP to review errors. Click a chart to seek, change speed, loop, step or jump to the maximum score. Dashed lines show the threshold, vertical lines and dots show alerts after cooldown, blue indicates annotations and red marks gaps. The phone shows instantaneous acceleration direction only. Yaw, trajectory and body pose are unknown. Tables follow the selection. Downloads cover the full library. A+G includes gyro for display. Both algorithms use acceleration only. Clear outcome filters before comparing overall performance.

## 运行 / 執行 / Run

Python 3.11+ · JDK 17+ · Gradle wrapper · pyarrow 21.0.0（仅 IPqM 解码 / 僅 IPqM 解碼 / only for IPqM preparation）· Flutter Dart SDK（仅测试 / 僅測試 / tests only）

```sh
cd tools/phone_fall
./Open.command
./Open.command --fetch --batch
./Open.command --batch
/opt/anaconda3/bin/python3 test_lab.py -v
```

| 入口 | 简体中文 | 繁體中文 | English |
|---|---|---|---|
| `Open.command` | 编译当前 Kotlin，复用本地结果，首次生成合成库 | 編譯目前 Kotlin，重用本機結果，首次產生合成庫 | Build current Kotlin, reuse results, seed simulations on first start |
| `--fetch --batch` | 下载或校验两份归档，重建样本及报告后退出 | 下載或驗證兩份封存檔，重建樣本與報告後結束 | Fetch or verify both archives, rebuild inputs and reports, exit |
| `--batch` | 重新生成合成库并重跑本地全部记录 | 重新產生合成庫並重跑本機全部記錄 | Regenerate simulations and rescore local library |
| `--no-open --port 8793` | 只启动服务，指定端口 | 只啟動服務，指定連接埠 | Serve on a fixed port without opening the browser |
| `test_lab.py` | 独立临时目录测试，含 Dart 逐窗对照 | 獨立暫存目錄測試，含 Dart 逐窗比對 | Isolated tests including Dart parity |

## Mac 演示包 / Mac 示範套件 / Mac demo

1.3 · [三语讲解指南 / 三語示範指南 / Trilingual guide](demo/Guide.txt) · [误报实验 / 誤報實驗 / False alarm analysis](REVIEW.md)

默认展示 8 → 8 → 1 神经网络。点输入看定义，点隐藏节点看贡献。P 定位峰值帧，N 切换动作对比。安装了 Node.js 时，打包会逐窗核对演示与 Kotlin 的输出。

預設顯示 8 → 8 → 1 神經網路。點輸入看定義，點隱藏節點看貢獻。P 定位峰值幀，N 切換動作比較。安裝 Node.js 後，建置時會逐窗核對示範及 Kotlin 的輸出。

The 8 → 8 → 1 diagram opens by default. Select an input for its definition or a hidden node for its contribution. P jumps to peak and N switches views. When Node.js is installed the build verifies all replay windows against Kotlin.

解压 `Motion-Replay-Mac.zip`，双击 `Motion Replay.app`。本地签名版本未经 Apple 公证。若系统限制打开，可用 `Replay.html` 离线回放。按播放和 F 可全屏轮播八段，每轮约 68 秒。

解壓縮後雙擊 `Motion Replay.app`。本機簽署版本未經 Apple 公證。若系統限制開啟，可用 `Replay.html` 離線回放。按播放與 F 即可全螢幕輪播八段，每輪約 68 秒。

Unzip and open `Motion Replay.app`. The ad hoc build is not notarized. If macOS blocks it, open `Replay.html` for offline playback. Click Play and press F to loop eight clips full screen in about 68 seconds.

在 Mac 上安装 ADB，按指南给一部已授权 USB 调试的手机安装 `Motion-Live.apk`。点击「USB 实时」。演示应用 `live/` 直接编译原版分类器，仅在前台连接期间发送数据。静默测试默认开启。教学试算不参与判断。不会保存或上传数据，亦无呼救功能。无需安装采集工具。

在 Mac 上安裝 ADB，按指南為一部已授權 USB 偵錯的手機安裝 `Motion-Live.apk`。點選「USB 即時」。示範應用程式 `live/` 直接編譯原版分類器，僅在前景連線期間傳送資料。靜默測試預設開啟。教學試算不參與判斷。不會儲存或上傳資料，亦無求救功能。無需安裝採集工具。

Install ADB on the Mac and use the guide to install `Motion-Live.apk` on one USB-authorized phone. Select USB Live. The companion in `live/` compiles the original classifier and streams only while connected in the foreground. Silent test starts on. Preview never affects decisions. The demo has no recording, upload or SOS functions. No recorder is needed.

仅构建时需要 / 僅建置時需要 / Build only · macOS + Xcode Command Line Tools + Android SDK 36 + 上述依赖 / 上述相依套件 / dependencies above

```sh
cd tools/phone_fall
./Open.command --fetch --batch
/opt/anaconda3/bin/python3 demo/build.py
```

输出 / 輸出 / Output · `$PHONE_FALL_HOME/demo/Motion-Replay-Mac.zip` · 默认 / 預設 / default `../phone-fall-eval/demo/` relative to the repository root.

只打包六段实测模拟动作与两段合成信号。构建时用原始 Kotlin 分类器计算分数，并按三档阈值核对两个算法的首次触发。分类器版本变动后须重新检查片段和说明。

只封裝六段實測模擬動作與兩段合成訊號。建置時以原始 Kotlin 分類器計算分數，並按三組閾值核對兩個演算法的首次觸發。分類器版本變動後須重新檢查片段及說明。

The build embeds six recorded exercises and two synthetic signals. It computes scores with the original Kotlin classifier and checks first alerts for both models at all three thresholds. Review the clips and captions when the classifier changes.

## 导入 / 匯入 / Import

```csv
time_ms,ax,ay,az
0,0,0,1
20,0,0,1
```

```json
[{"time_ms":0,"ax":0,"ay":0,"az":1},{"time_ms":20,"ax":0,"ay":0,"az":1}]
```

- 每个文件一条记录。选 g 或 m/s²，必须含重力。可改用整数 `time_ns`，可加 `gx,gy,gz`（rad/s）及同一时钟的整数 `callback_ms`。以上仅为格式片段，至少需连续约 3 秒才有得分。上限 20 MiB、180,000 行、1 小时。只用匿名编号。仅当整段连续且无跌倒时勾选“连续日常监测”。
- 每檔一筆，選 g 或 m/s²，須含重力。可用整數 `time_ns`，可加 `gx,gy,gz`（rad/s）和同時鐘整數 `callback_ms`。範例僅展示格式，評分需約 3 秒連續資料。上限 20 MiB、180,000 筆、1 小時。使用匿名編號。僅在全段連續且無跌倒時勾選連續監測。
- One recording per file. Include gravity, select g or m/s². Integer `time_ns` may replace `time_ms`. Optional `gx,gy,gz` in rad/s and integer `callback_ms` on the same clock. The snippets illustrate format only. Scoring needs about 3 continuous seconds. Limit 20 MiB, 180,000 samples, one hour. Use anonymous IDs. Mark continuous ADL only for uninterrupted fall-free monitoring.

## 本机文件 / 本機檔案 / Local files

默认在仓库旁的 `phone-fall-eval/`。預設儲存於儲存庫旁的同名目錄。Override with `PHONE_FALL_HOME` outside the repository.

| 文件 | 简体中文 | 繁體中文 | English |
|---|---|---|---|
| `raw/` · `library/` | 原始归档与标准化样本 | 原始封存檔及標準化樣本 | Originals and normalized inputs |
| `reports/metrics.csv` | 各组、各动作、各编号 | 各組、各動作、各編號 | Group, activity and subject metrics |
| `reports/trials.csv` | 逐条结果及采样质量 | 逐筆結果及取樣品質 | Per-trial decisions and quality |
| `reports/results.json` | 代码及输入摘要、触发时间对 | 程式及輸入摘要、觸發時間對 | Code and sample hashes, event pairs [sample ms, callback ms] |
| `reports/delta.csv` | 本次减去 v2。样本不符时留空 | 本次減去 v2。樣本不符時留空 | Current minus v2, blank on cohort mismatch |

修改分类器后重启即可重编译。更改导入器后用 `--fetch --batch`。修改分類器後重新啟動，修改匯入器後重跑 `--fetch --batch`。Restart after classifier changes. Use `--fetch --batch` after changing dataset preparation. Keep [baseline.csv](baseline.csv) fixed.
