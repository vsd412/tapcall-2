# 手机跌倒误报复核 / 手機跌倒誤報複核 / Reviewing phone fall alerts

2026-12-14 · [基线 / 基準 / Baseline](BASELINE.md) · [Kotlin](Review.kt) · [Mac 演示 / 示範 / Demo](demo/Guide.txt)

## 结果 / 結果 / Results

**实验只在离线回放运行。** 原有网络权重、初筛、0.80 默认阈值和手机求助流程保持不变。以下各行按记录计分，箭头从原模型指向实验复核。不同来源分开报告，动作子集已包含在各自的全组中。

| 数据 / 資料 / Set | 检出 / 檢出 / TP | 漏报 / 漏報 / FN | 误报 / 誤報 / FP | 正确排除 / 正確排除 / TN | F1 |
|---|---:|---:|---:|---:|---:|
| UMAFall · 原始时间 / 原始時間 / Recorded | 203 → 203 | 5 → 5 | 38 → 25 | 500 → 513 | 90.42% → 93.12% |
| IPqM · 50 Hz | 329 → 329 | 10 → 10 | 13 → 1 | 483 → 495 | 96.62% → 98.36% |
| UMAFall · 通话 / 通話 / Taking a call | — | — | 33 → 23 | 13 → 23 | — |
| IPqM · 跳跃 / 跳躍 / Jumping | — | — | 12 → 0 | 33 → 45 | — |
| 合成 / 合成 / Synthetic · 50 Hz | 60 → 60 | 20 → 20 | 28 → 0 | 92 → 120 | 71.43% → 85.71% |

### 如何解读

- **代价**。在两组主时间轴上逐条比对，没有用新命中抵消旧漏报。UMAFall 有 9 段已检出的跌倒推迟，最多 542 ms。IPqM 有 2 段推迟，最多 1,320 ms。时间差按首次回调计算，不是触地延迟。UMAFall 改成均匀时钟会比同条件原模型多漏 1 段。0.65 时 UMAFall 原时钟多漏 1 段，0.90 时 IPqM 多漏 1 段。
- **边界**。UMAFall 的通话误报仍有 23/46。IPqM 还留有一次坐下误报。合成慢滑、跪倒仍全部漏检，合成高噪声组仍有 17 次误报。合成掉落由同一生成器产生，不代表真实跌落。主数据是受试者模拟动作。不能从这些结果推断长者自然跌倒检出率。
- **分组**。按每个来源的受试者编号能否被 3 整除固定分组，整除者为 held，其余为 dev。所有时钟与硬件变体跟随同一人或种子。选择初版规则时只分析 dev 的候选窗口。查看过第一版的分组结果后才设计第二版，因此 held 是复查组，不能称为第二版的独立盲测。UMAFall 与原模型训练来源重叠。没有重新训练网络。
- **复查组**。UMAFall 6 人、357 段的误报 24 → 18，命中 82/85 不变，其中通话误报 21 → 17。IPqM 5 人、266 段的误报 4 → 0，命中 107/110 不变。数量小，特别是日常误报集中在少数人和少数动作。

### 做了哪些实验

用原 Android 分类器逐个处理 150 点窗口。模型得分达到设定阈值后，复核只用当前窗口的加速度。被拦截的窗口不消耗冷却，下一窗口仍可触发。两个检测器分别按 60 秒冷却。复核没有访问动作标签、受试者、片段名称、陀螺仪、通话状态或未来帧。以下数字是这次探索设定的参数，未经过临床验证。

1. 在 25 至 100 号点找首个最大合加速度 p。若此前 25 点有至少 6 点低于 0.18 g，标记为低重力。它可能出现在手机掉落、跳跃或人体跌倒中。
2. 峰值超过 4 g，且开头均值模长小于 0.4 g 或前后夹角小于 25° 时，结合末段方差大于 0.1 g² 或低重力至少 3 点，标记为疑似弹跳。均值接近零时方向不可靠。
3. 峰值至少 2 g 且峰区 29 次相邻三轴向量差的模长均值低于 0.50 g 时检查拿取特征。前后夹角超过 110°、前段能量超过 0.10 g²、峰值前后共 41 点的合加速度偏离 1 g 的绝对值均值低于 0.25 g，任一满足即拦下。该标签只说明触发了哪条规则。
4. 第 1 版使用手机长轴接近竖直等条件。正常轴向下 UMAFall 和 IPqM 误报下降到 11 和 0。改用 X 或 Z 轴作同一判断，UMAFall 检出降到 195 或 190，IPqM 降到 327 或 326。放弃这一版。保留 axisX、axisY、axisZ 三列作敏感性分析。第 2 版 review 的判断基于模长、夹角和总方差，避免依赖特定轴。换轴测试不涵盖口袋松动或传感器饱和。
5. 开发集还试过更严格的低加速度和三轴离散程度判据。部分组合减少了通话误报，也削弱了后摔或侧摔检出，因此没有采用。继续优化需要新的拿取、起身、手机落地及低冲击跌倒记录，按人留出新测试集，并在静默模式测量连续误报和延迟。

### 额外的连续日常记录

固定第 2 版后另测 [UCI HAPT](https://doi.org/10.24432/C54G7M)。30 人、61 段腰部手机实验，无计划跌倒动作。取 RawData 原始三轴 g 值，按 50 Hz 构造时间轴，每段单独开始。按整段无跌倒假设计入未标注的空隙和首尾。完整窗口数除以 50 得到 22,273.66 秒有效观察时间。0.80 下原模型和 review 均有 3 次触发，约 0.485 次/小时，纯阈值 1 次。两段触发窗口与从躺姿起身的标签有重叠，另一段处于未标注的末尾，不能确定具体动作。该协议没有取出手机通话的专门测试，不能估计居家误报率。没有用这组结果再调整规则。

## 繁體中文

這是離線實驗，手機仍使用原始模型。預設閾值 0.80 下，兩個主要資料集的檢出數不變，通話仍誤報 23/46。UMAFall 有 9 段、IPqM 有 2 段觸發較晚，最多晚 1.32 秒。更換時間軸或閾值可能增加漏報。先測的長軸方向規則在改變軸向後增加漏報，已放棄。示範採用第 2 版，檢查低重力、疑似彈跳與平滑拿取特徵，只使用當前 3 秒加速度。被攔下的視窗不進入冷卻。

受試者編號可被 3 整除者為複查組。設計第 2 版前已看過第 1 版結果，因此不能視為獨立盲測。UMAFall 與訓練來源重疊。規則固定後另測 UCI HAPT 腰部手機日常記錄，30 人共約 6.19 小時，兩版均觸發 3 次，兩次視窗含躺下後起身的標註，另一次位於未標註的結尾。這些資料無法證明長者居家使用效果。HAPT 僅供此處非商業研究，不納入示範套件。

## English

This offline experiment keeps the original model on the phone. The table compares recording-level counts at 0.80. No prior true positives were lost on the two primary clocks, but 9 UMAFall and 2 IPqM detections arrived later, up to 1.32 seconds. Other thresholds and the alternative UMAFall clock can introduce misses. Calls still trigger 23/46 times. The first rule relied on phone-axis alignment and lost detections under axis changes. The demo uses the second rule. It checks low g, rebound and smooth handling using only the current three seconds. Rejected windows do not consume cooldown.

Within each source, subject numbers divisible by three formed the review group. First-round results had been seen before designing round two. This is an exploratory recheck, and UMAFall overlaps the network’s training data. After freezing the second rule, a separate 30-person waist-phone ADL check on UCI HAPT yielded three alerts for both versions in 6.19 monitored hours. Two windows overlapped lie-to-stand labels and one fell in an unlabelled tail. Counts assume no falls throughout the scripted sessions. The data cannot establish home alarm rates or detection of natural falls in older adults. HAPT was used only for noncommercial research and is excluded from the demo.

## 复现 / 重現 / Reproduction

[准备数据 / 準備資料 / Prepare data](README.md) · `./Open.command --fetch --batch`

```sh
cd tools/phone_fall
/opt/anaconda3/bin/python3 test_lab.py -v
/opt/anaconda3/bin/python3 review.py
/opt/anaconda3/bin/python3 review.py --hapt
/opt/anaconda3/bin/python3 demo/build.py
```

- `$PHONE_FALL_HOME/review/` · `summary.csv` 默认阈值 / 預設閾值 / default threshold · `metrics.csv` 各动作和阈值 / 各動作及閾值 / per activity and threshold · `trials.csv` 逐段 / 逐段 / per recording · `hapt.csv`、`hapt-events.csv` 连续日常 / 連續日常 / continuous ADL.
- `--hapt` 单独下载，仅用于非商业研究。單獨下載，僅供非商業研究。Separate optional download for noncommercial research. [UCI](https://archive.ics.uci.edu/dataset/341/smartphone+based+recognition+of+human+activities+and+postural+transitions) lists CC BY 4.0. The archive README also prohibits commercial use. Resolve the discrepancy with the authors before any commercial reuse.

## 研究依据 / 研究依據 / Research context

| 文献 / 文獻 / Source | 对实验的影响 / 設計依據 / Implication |
|---|---|
| [Bagalà et al., Evaluation of Accelerometer-Based Fall Detection Algorithms on Real-World Falls, PLOS ONE, 2012](https://doi.org/10.1371/journal.pone.0037062) | 对照冲击前后并检查真实使用局限 / 比較衝擊前後及真實使用限制 / Evaluate phases around impact and distinguish staged from real falls. |
| [Vermeulen et al., Validity of a Smartphone-Based Fall Detection Application on Different Phones Worn on a Belt or in a Trouser Pocket, Assistive Technology, 2015](https://pubmed.ncbi.nlm.nih.gov/26132221/) | 单独检查携带位置 / 分開檢查佩戴位置 / Check placement sensitivity separately. |
| [Reyes-Ortiz, Oneto, Samà, Parra & Anguita, Transition-Aware Human Activity Recognition Using Smartphones, Neurocomputing, 2016](https://www.sciencedirect.com/science/article/pii/S0925231215010930) · [HAPT data, 2015](https://doi.org/10.24432/C54G7M) | 检查起身等过渡动作 / 檢查起身等過渡動作 / Test postural transitions on a separate smartphone protocol. |
