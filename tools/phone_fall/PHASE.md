# 手机拿取与起身 / 手機拿取與起身 / Phone handling and rising

2026-12-14 · [实机采集 / 實機採集 / Recorder](recorder/Guide.txt) · [上版复核 / 上版複核 / Review B](REVIEW.md) · [基线 / 基準 / Baseline](BASELINE.md)

| 测试 / 測試 / Test · 0.80 | 原模型 / Baseline | B | C |
|---|---:|---:|---:|
| UMAFall · 通话误报 / 通話誤報 / Call FP | 33/46 | 23/46 | 14/46 |
| UMAFall · 全部日常误报 / 全部日常誤報 / ADL FP | 38/538 | 25/538 | 16/538 |
| UMAFall · 模拟跌倒检出 / 模擬跌倒檢出 / Staged TP | 203/208 | 203/208 | 203/208 |
| IPqM · 日常误报 / 日常誤報 / ADL FP | 13/496 | 1/496 | 1/496 |
| IPqM · 模拟跌倒检出 / 模擬跌倒檢出 / Staged TP | 329/339 | 329/339 | 329/339 |
| HAPT · 躺到站 / 躺到站 / Lie-to-stand overlaps | 2/58 | 2/58 | 0/58 |
| HAPT · 躺到坐 / 躺到坐 / Lie-to-sit overlaps | 0/60 | 0/60 | 0/60 |
| HAPT · 全段触发 / 全段觸發 / All events in 6.19 h | 3 | 3 | 1 |
| i-PROGNOSIS · 通话触发 / 通話觸發 / Calls with alerts | 26/394 | 24/394 | 24/394 |
| HAR70+ · 腰背 / 腰背 / Lower-back events in 12.34 h | 0 | 0 | 0 |
| HAR70+ · 大腿 / 大腿 / Thigh events in the same 12.34 h | 10 | 1 | 1 |

## 简体中文

**建议保留 8 → 8 → 1、0.80 和现有手机流程。** B 是早期 Mac 演示中的离线复核，C 用于[离线回放和 USB 实时演示](LIVE.md)。没有重新训练，TapCall 自身的分类器保持不变。通话子集包含在 UMAFall 日常组中。模拟跌倒没有代表自然跌倒的保证。

- 旧网络把 150 个三轴采样点压成 8 个统计量。[对照测试](test_lab.py) 在同一条合成曲线的峰前加入一次往返翻转。两条曲线的 8 个输入逐项相同，原模型都给出约 0.9954。只加神经元无法区分这对输入。C 额外查看窗口内的方向变化，可将两条曲线分开。这个例子只说明信息损失。
- **起身线索**。B 放行后，在原峰值 p 之前取 15 点均值（p−25 至 p−11）。若其模长大于 0.75 g、与开头 25 点均值夹角至少 30°、与末尾 40 点均值夹角小于 25°，且峰值低于 3 g、峰区相邻向量差均值小于 0.40 g，则标记为提前转向。两个 HAPT 误报窗口的首次触发分别是 144.60 和 145.82 秒。它们与躺到站标注有重叠，剩余一次触发在未标注的结尾。
- **拿取线索**。若峰区相邻向量差最大值小于 1 g，每隔 10 点比较相邻两组各 20 点的均值。两者模长均大于 0.5 g 且夹角超过 120° 时标记为平滑翻转。两项测试都使用 p−15 至 p+14 的 29 次相邻差，只看当前窗口，拦下的窗口不启动冷却，下一窗照常判断。它们不能确认人体姿势，也不能判断是否真的在通话。没有用动作标签、通话状态、固定手机轴或未来采样。
- **代价**。在主时间轴上，C 对比 B 没有新增漏检或推迟已检出跌倒。相对原模型仍有 11 段推迟，最长 1.32 秒。C 调到 0.90 后，UMAFall、IPqM 的命中数分别降到 202、323。改变采样时钟也有风险。50 Hz 合成慢滑与跪倒仍漏掉 20/20。不能直接开启拦截。
- **下一步**。演示前保留原模型和复核 C。演示后只用已有的公开数据，按参与者划分训练组和测试组。先比较加入冲击前后转向时序的模型与当前演示，检查每小时误报、漏检和首次触发延迟。若仍有稳定的改进空间，再评估小型一维卷积网络。只有日常记录时无法验证漏检风险。

## 繁體中文

保留手機上的 8 → 8 → 1 和 0.80。B 是 早期 Mac 示範 的離線複核，C 用於[離線回放及 USB 即時示範](LIVE.md)。合成對照在峰前增加一次來回翻轉，兩段的八項輸入完全相同，原模型同為約 0.9954。只加神經元無法區分它們。C 檢查兩種線索，一是峰前已轉向而後續方向接近，二是衝擊較平滑且出現大幅翻轉。只讀當前視窗，被攔下的視窗不進入冷卻。不能由此確認姿勢或通話。

主時間軸上 C 相對 B 沒有新增漏報或延遲，相對原模型仍有 11 段較晚，最多 1.32 秒。改到 0.90 時命中降至 202 和 323。UMAFall 通話已包含在日常組中。HAPT 參與規則設計，仍有一次未標註結尾觸發。獨立通話樣本沒有跌倒標籤，C 與 B 觸發數相同。HAR70+ 為穿戴式感測器，22 個離開躺姿的邊界都有資料中斷。示範前保留原模型和複核 C。示範後只用既有公開資料，按參與者區分訓練組和測試組，比較加入衝擊前後轉向時序的模型與目前示範，檢查每小時誤報、漏報及首次觸發延遲，再決定是否評估小型一維卷積網路。日常記錄無法證明自然跌倒檢出率。

## English

Keep the 8 → 8 → 1 network and 0.80 threshold on the phone. B is the earlier Mac offline review. C adds two checks in [offline replay and USB Live](LIVE.md). In a synthetic test, inserting a brief extra rotation before the peak produces exactly the same eight inputs and network score of about 0.9954. More hidden units cannot separate those inputs. C checks whether the turn had already happened before the peak or a large flip accompanied a smooth impulse. It uses only the current window. Rejected windows do not consume cooldown. These patterns cannot establish posture or call status.

On the primary clocks, C added no misses or delays over B. Eleven detections were still later than the original network, by up to 1.32 seconds. At 0.90 the hit counts fall to 202 and 323. UMAFall calls are included in its ADL total. HAPT informed rule design and one unlabelled tail alert remains. B and C had equal alert counts on the independent calls, which lack fall labels. HAR70+ uses wearables. All 22 lying-exit boundaries have gaps. Keep the network plus C for the demonstration. Afterwards use existing public datasets and hold out entire subjects. Test whether turn timing relative to impact improves on the network plus C. Compare false alarms per hour, missed falls and first detection delays before considering a small 1D convolutional network. ADL trials cannot measure sensitivity to natural falls.

## 数据边界 / 資料界限 / Data limitations

- [UMAFall and IPqM](BASELINE.md) · Original UMAFall clock, prepared IPqM 50 Hz. Both have been inspected. UMAFall overlaps the network’s training data. [UCI HAPT](https://doi.org/10.24432/C54G7M) · Reyes-Ortiz et al., 30 waist-phone users. Count alerts whose 150-sample window intersects a transition. No reset at label changes. HAPT is development data for C, used for noncommercial research only.
- [Papadopoulos et al., i-PROGNOSIS](https://doi.org/10.5281/zenodo.3519213) · [Recording protocol](https://zenodo.org/record/3676557/files/alpapado2019jbhi.pdf). Independent of C design. The 2019 archive contains incoming and outgoing calls, up to about 75 seconds each. Use 24 fixed 6 MiB ranges starting at floor(i × 1887103603 / 24), i from 0 to 23. Keep complete numeric arrays only, verify [hashes](call-slices.sha256), subtract first timestamp in ns and interpret XYZ as m/s² based on observed gravity. Total 6.58 valid hours. This byte sample favors shorter records near block edges, may overrepresent heavy contributors and cannot identify unique subject counts. Excluded from TP/FP scoring. No assumption that each call includes pickup or that no fall occurred.
- [UCI HAR70+](https://archive.ics.uci.edu/dataset/780/har70) · 18 older adults, paired accelerometers. Original timestamps, 255 resets per location. Gaps at all 22 exits from lying exceed 250 ms. Do not treat missing transitions as successful rejections. The two locations share time. Do not add their hours. Both additional sources are CC BY 4.0. Only derived counts and code are included here.

## 复现 / 重現 / Reproduction

```sh
cd tools/phone_fall
./Open.command --fetch --batch
/opt/anaconda3/bin/python3 test_lab.py -v
/opt/anaconda3/bin/python3 validate.py --cohort --hapt --calls --har70
```

`$PHONE_FALL_HOME/validation/<source>/` · `summary.csv` 默认 / 預設 / 0.80 · `metrics.csv` 各档 / 各檔 / all thresholds · `trials.csv` 逐段 / 逐段 / per recording · `transitions.csv` 起身标注或边界 / 起身標註或邊界 / where available. `comparison` is the reference for paired changes. `events` includes unscored triggers. `excluded` counts trials left out of TP/FP calculations.

[采集指南 / 採集指南 / Collection guide](recorder/Guide.txt) · `./Validate.command` reads `$PHONE_FALL_HOME/capture/inbox/*.zip` or accepts ZIP paths. Use `validate.py --emulator` separately for smoke tests. Quality checks in [capture.py](capture.py) flag timing, rate, gaps, baseline gravity, early motion and missing movement. Device scoring counts the complete confirmed ADL trial, including quiet baseline. Review pre-cue alerts separately. The app uses a foreground accelerometer and records actual callback time. It cannot test overnight or background behavior.
