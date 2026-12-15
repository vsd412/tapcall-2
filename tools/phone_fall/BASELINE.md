# 手机惯性传感器基线 · 手機慣性感應器基準 · Phone IMU baseline

2026-12-14 · `171a6bf` · [运行说明 / 使用說明 / Run](README.md) · [78 组冻结结果 / 固定基準 / Frozen results](baseline.csv)

## 结果 / 結果 / Results

按记录计数，每段重新启动静默检测。每段獨立啟動靜默偵測。One fresh shadow run per recording. Threshold ≥ 0.80.

| 来源 / 來源 / Source | Model | TP | FN | FP | TN | Recall | Precision | Specificity | F1 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| UMAFall · recorded | Neural network | 203 | 5 | 38 | 500 | 97.60% | 84.23% | 92.94% | 90.42% |
| UMAFall · recorded | Rule | 152 | 56 | 66 | 472 | 73.08% | 69.72% | 87.73% | 71.36% |
| IPqM · 50 Hz | Neural network | 329 | 10 | 13 | 483 | 97.05% | 96.20% | 97.38% | 96.62% |
| IPqM · 50 Hz | Rule | 322 | 17 | 155 | 341 | 94.99% | 67.51% | 68.75% | 78.92% |
| Synthetic · 50 Hz | Neural network | 60 | 20 | 28 | 92 | 75.00% | 68.18% | 76.67% | 71.43% |
| Synthetic · 50 Hz | Rule | 52 | 28 | 22 | 98 | 65.00% | 70.27% | 81.67% | 67.53% |

**公开记录是受试者模拟动作时采集的手机信号。没有自然发生的长者跌倒、连续居家误报率或临床验证。** 两套公开数据共 1,581 条不同记录。加上 UMAFall 的 746 次替代时间轴重放和 2,000 次合成压力测试，共 4,327 次回放、2,095,856 个完整窗口。不同时间轴、硬件变体及同一人重复试验不能当作独立人群合并。精确率受样本中跌倒占比影响。

### 最值得复查的错误

- **裤袋及拿起手机。** UMAFall 的 46 段 MakingACall 中神经网络误报 33 段，纯阈值误报 20 段。其余 5 段神经网络误报来自坐下或起身 2 段、跳跃 2 段、躺床 1 段。在首次触发窗口，通话误报的峰值、前后夹角和后段方差中位数为 2.51 g、125.3°、0.056 g²，跌倒命中为 2.84 g、101.1°、0.288 g²。手机转动后保持安静也会满足现有证据。仅要求事后更静止可能保留这些误报。
- **胸袋和跳跃。** IPqM 的 45 段跳跃中误报 12 段，另有 1 段坐下误报。跳跃误报首次触发窗口的后段方差中位数为 2.616 g²，跌倒命中为 0.102 g²。10 段漏报均曾通过初筛，其中 8 段是前摔后俯卧。同样的分数可能来自不同运动过程。两个数据集还存在受试者、硬件及动作差异，不能把全部差异归因于位置。
- **漏报排查。** UMAFall 的 `uma-221-recorded` 从未通过初筛。其余漏报 `435 / 437 / 673 / 688` 的最高分分别为 0.690、0.747、0.721、0.770。第 437 条还出现一次窗口重置。降低阈值无法恢复初筛丢失的动作。
- **阈值取舍。** 神经网络从 0.80 调到 0.65 时，UMAFall 多检出 4 段、多误报 10 段，IPqM 多检出 5 段、多误报 5 段。调到 0.90 时两组分别多漏报 1、5 段，少误报 5、2 段。这里保留默认值。
- **合成压力测试。** 每种动作 10 个固定种子。在 50 Hz 下，慢滑和跪倒各漏 10 段，手机掉到床上、沙发上各误报 10 段，硬地掉落误报 3 段，放到桌面误报 5 段。其余 6 类合成跌倒均触发。变体使用同一动作参数，仅用于回归测试。没有用这些数据训练或调整模型。

## 计分与时间

1. [回放器](Replay.kt)直接编译 [Android 分类器](../../android/app/src/main/kotlin/com/tapcall/FallClassifier.kt)。输入为含重力的加速度，先按传感器 Float 精度转换，再除以 9.80665。按照 [服务](../../android/app/src/main/kotlin/com/tapcall/FallMonitorService.kt) 的逻辑，丢弃时间未递增的读数，线性插值到 20 ms 网格，超过 250 ms 重建窗口。实际 Android 进程、系统调度、通知和待处理 SOS 未运行。对每个模型、每档阈值独立按回调时钟冷却 60 秒，中断不取消冷却。静默事件代表模拟触发，不能证明有人跌倒。
2. 窗口未满 150 点或无标签的整段记录列入 excluded。其他记录均计分，包括从未通过初筛的记录。日常活动只要出现一次事件就记该段为 FP。连续日常记录另按冷却后事件总数除以有效监测小时数，监测秒数为完整窗口数除以 50。公共片段和合成信号的每小时误报留空。
3. UMAFall 只有整段标签，任一触发算命中，无法估计触地延迟，也可能把同段无关动作计为命中。校正版 746 条均来自右裤袋手机通道，19 位受试者中 13 位有跌倒记录。原始 2,235,541 点中忽略 397,908 点，重置 9 次。把同一记录首尾间隔均分到所有样本后，神经网络为 205 TP、3 FN、38 FP、500 TN。日常误报总数相同，但 8 段判定发生变化。均匀时钟只作敏感性分析。
4. IPqM 取 15 位受试者 835 条无额外器材的 ADL 和 FALL 记录。按来源的半开索引逐段切分，仅用胸袋手机，原作者已插值至 50 Hz。使用人工动作区间，匹配到区间最后一点后 2.5 秒，覆盖峰值在窗口最早允许位置时的 2.48 秒等待。按窗口结束时间匹配，区间外触发单列 unmatched，无匹配则为 FN。合成测试从设定冲击点起使用相同宽限。延迟取匹配事件的回调时刻减标注起点。IPqM 的 339 段跌倒有 245 段从第 0 点即已标注，198 次神经网络命中就在第一个完整窗口。中位数 2.98 秒明显受启动影响，不能解释为触地后的等待时间。
5. 合成条件含 25/50/100 Hz、±6 ms 抖动、独立 20% 丢样、冲击附近约 360 ms 中断、0.11 g 噪声、每轴 ±2 g 截断、500 ms 批量回调及同步陀螺仪。冲击处中断使该组 80 段全部漏检。每轴限幅使纯阈值从 52 次命中降至 1 次。批量回调不改变采样时间轴，神经网络命中延迟中位数从 939 ms 变为 1,080.5 ms。加速度通道相同的陀螺仪组得分不变。模拟器不能重现实机休眠、锁屏调度、耗电或硬件滤波。

## 算法与训练审查

- 加速度模长在 25–100 号样本间取最早最大值 p。八项输入为 p 前 25 个间隔内的卸载深度、峰值、峰值周围 11 点能量、最大相邻模长差、首 25 点与末 40 点均值夹角、末段三轴方差和、首段模长能量、沿初始均值方向的投影变化。步差未除时间，角度是加速度均值变化，强运动时不能直接解释为姿态。固定旋转手机对这些特征影响很小，但裤袋松动、手持和衣袋摆动会改变采样波形。单机加速度不能确定佩戴者是否随手机一起落地。
- 神经网络首先要求峰值 ≥2 g 且卸载 ≥0.22 或夹角 ≥35°（两者至少一个），或峰值 ≥1.55 g、夹角 ≥50° 且末段方差 ≤0.08 g²。通过后标准化，进入 8 → 8 ReLU → 1 sigmoid。单一最强峰和短后窗保留的时序有限，持续时间、反弹次数、重新拿起手机及更长的恢复活动均未显式编码。纯阈值在 ≥1.8 g 时把归一化冲击、卸载和夹角按 50%、25%、25% 加权，峰值更小时得分上限 0.35。低采样率、截断和缺失可能削弱峰值，插值不能恢复遗失的冲击。
- [训练笔记本](../fall_detection_colab.ipynb)先按受试者分组，再只用训练子集拟合开发阶段的标准化器，公共样本的重叠窗口随同一受试者分组。未发现这一轮明确的跨人泄漏。正例只在全段峰值附近取至多三个窗口，负例步长为一秒，两类先过滤初筛失败窗口。训练重采样使用中位间隔估算、滤波和多相重采样。线上每 20 ms 判断并使用真实时间间隔。旧窗口指标不能代表端到端检出率。
- 最终导出单元在全部特征上拟合标准化器，并对全部受试者重新划分训练与选模组。原测试组不再独立。合成掉落的十个组共享一个生成器。笔记本导出保留六位小数，仓库权重精度更高，缺少逐次训练清单，无法证明具体权重来自同一次运行。UMAFall 和 SisFall 均列为训练来源。IPqM 未列入该流程，作为本次冻结模型的外部对照。今后若据此调参，需另留未参与选模的人和数据源。
- [Dart](../../lib/fall_detection.dart)与 Kotlin 对固定测试的 19,940 窗逐项数值相等。分类器共享实际 Kotlin 源码，桌面仅模拟服务时序。测试另覆盖窗口边界、重复与倒序时戳、间断、冷却和批量回调，并固定服务源码摘要以提醒复核改动。Flutter 负责配置与演示，随身实时路径由原生前台服务运行。非唤醒传感器使用部分唤醒锁，唤醒型可批量回调。应用内演示可能进入真实倒计时，本工具未调用它。
- 后续优先分开复查取手机、跳跃和慢滑。若进入训练阶段，先按受试者划分，再切窗、拟合标准化器和选阈值。保留纯加速度路径及神经网络回退，独立验证和设备静默测试后再决定是否增添传感器或替换模型。

## 繁體中文摘要

兩組公開資料共 1,581 段實測模擬動作，另有 746 次替代時間軸與 2,000 次合成壓力測試。各組分開計算。UMAFall 曾用於訓練，原始時間戳下 38 段誤報中有 33 段來自拿手機通話。胸袋 IPqM 使用 15 人的 835 段日常及跌倒記錄，13 段誤報中有 12 段是跳躍。公開片段無法估計居家每小時誤報或長者自然跌倒的檢出率。

桌面直接編譯 Kotlin 分類器，模擬 50 Hz 插值、超過 250 ms 重設及 60 秒冷卻。八項特徵和兩種分數在 19,940 個視窗與 Dart 一致。IPqM 從人工標註起點匹配到結束後 2.5 秒。中位延遲 2.98 秒受到開頭收集視窗影響。UMAFall 只有片段標籤，延遲留空。合成慢滑、跪倒均漏報，手機落在床或沙發上容易誤報。陀螺儀僅供觀察。

筆記本開發階段按受試者分組，但只評估通過初篩的視窗。匯出時用全部資料標準化並重新分組，舊測試組失去獨立性。建議先檢查通話、跳躍和慢滑，再以獨立受試者驗證。未訓練 v3，未更改手機偵測或求救流程，未驗證實機鎖屏及耗電。

## English summary

The two public cohorts contain 1,581 staged smartphone recordings. The 746 alternative clock replays and 2,000 synthetic probes are separate comparisons. UMAFall overlaps a training source. Making a call accounts for 33 of 38 network false positives. The external IPqM cohort contains 835 unencumbered daily activities and staged falls from 15 participants. Jumping accounts for 12 of 13 false positives. These clips cannot establish home alarms per hour or sensitivity to naturally occurring falls in older adults.

The JVM runner compiles the Kotlin classifier and mirrors the 50 Hz grid, gap resets above 250 ms and 60 s cooldown. Both scores and all eight features agreed with Dart on 19,940 windows. IPqM uses annotated intervals extended by 2.5 s to allow for the trailing window. Its 2.98 s median from annotation start is affected by cold starts. UMAFall has clip labels only. Synthetic slides and kneeling falls were missed, while soft phone drops often triggered. Gyro is display-only.

The notebook splits by participant during development but scores only gated windows. The export refits the scaler across all data and regroups the cohort, losing the original independent test split. Review calls, jumps and slides first. Reserve fresh subjects for validation. No v3 training, changes to mobile alerts or physical device testing took place.

## 数据来源 / 資料來源 / Sources

- Eduardo Casilari & José A. Santoyo-Ramón, [UMAFall v8](https://doi.org/10.6084/m9.figshare.4214283.v8), corrected archive 43076140. [DataCite rights record](https://api.datacite.org/dois/10.6084/m9.figshare.4214283.v8) · [Casilari, Santoyo-Ramón & Cano-García, 2017](https://doi.org/10.1016/j.procs.2017.06.110).
- Caio Torkst, Leandro Soares, Eduardo Bezerra, Pablo Rangel, Diego Brandão, Gustavo Venturini & Jonathan Oliveira (2026), [IPqM-Fall, Zenodo release 24654271](https://doi.org/10.5281/zenodo.24654271) · [metadata](https://zenodo.org/api/records/24654271). Prepared 50 Hz archive, chest only. Check the accompanying publication before academic reuse.
- Both releases use [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Local transformations include channel selection, unit and timestamp normalization, resampling, event matching and aggregate metrics. Archives and individual traces remain outside Git.
- [SisFall](https://doi.org/10.3390/s17010198) is offered as a supplement, but overlaps training and uses a waist device. [UniMiB SHAR](https://boa.unimib.it/handle/10281/182484) provides preselected short samples. Separate raw-data terms were not confirmed here. Neither was imported. [KFall](https://sites.google.com/view/kfalldataset/home) requires identity and affiliation review and prohibits transfer. [MobiFall and MobiAct](https://bmi.hmu.gr/el/the-mobifall-and-mobiact-datasets/) require a request and signed agreement for noncommercial research or education. No request was submitted.
