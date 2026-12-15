# USB 实时复测 / USB 即時複測 / USB Live evaluation

Motion Replay · Motion Live · Neural network + [C](PHASE.md) · 0.80 · 2026-12-15

| 数据集 / 資料集 / Dataset | 片段 / Trials | 原始网络 / 原始網路 / Raw network | 演示 / 示範 / Reviewed | 演示事件 / 示範事件 / Events |
| --- | ---: | ---: | ---: | ---: |
| UMAFall · 日常 / ADL | 538 | 38 | 16 | 20 |
| UMAFall · 模拟跌倒 / 模擬跌倒 / Staged fall | 208 | 203 | 203 | 221 |
| IPqM · 日常 / ADL | 496 | 13 | 1 | 1 |
| IPqM · 模拟跌倒 / 模擬跌倒 / Staged fall | 339 | 329 | 329 | 368 |
| HAPT · 日常连续记录 / 日常連續記錄 / ADL sessions | 61 | 3 | 1 | 1 |
| i-PROGNOSIS · 未标注通话 / 未標註通話 / Unlabelled calls | 394 | 26 | 24 | 29 |

原始及复核列均按至少触发一次的片段计数。最后一列统计所有独立触发，单段可多次触发。连续通过阈值的窗口合并，同一冲击峰不会因分数上下波动重复触发。低于阈值后，新的冲击峰可以立即触发。复测不改变分类器或模型权重。USB 连接可同步配套调试版的静默设置。通话没有跌倒标签，不能按误报计。两套模拟跌倒数据的漏检数仍为 5 和 10。UMAFall 与训练来源重叠，规则设计参考过这些记录，结果不能直接推算现场效果。

原始及複核欄均按至少觸發一次的片段計數。最後一欄統計所有獨立觸發，單段可多次觸發。連續通過閾值的視窗合併，同一衝擊峰不會因分數波動重複觸發。低於閾值後，新的衝擊峰可立即觸發。複測不會變更分類器或模型權重。USB 連線可同步配套偵錯版的靜默設定。通話缺少跌倒標註，不能按誤報計。兩套模擬跌倒資料的漏報數仍為 5 及 10。UMAFall 與訓練來源重疊，規則設計參考過這些記錄，結果不能直接推算現場效果。

Raw and reviewed counts are trials with at least one trigger. Events count all distinct triggers. Consecutive positive windows form one episode. A score dip followed by a new peak can trigger immediately. Repeated crossings for the same peak count once. Replay uses the original network weights. USB Live can [sync silent test](README.md#pairing) on a matching TapCall debug build. Unlabelled calls cannot be counted as false alarms. Five and ten staged falls remain undetected, respectively. UMAFall overlaps training. These datasets include development examples, so the results cannot establish performance at the venue.

## 复现 / 重現 / Reproduction

[数据说明 / 資料說明 / Data](PHASE.md) · [运行指南 / 操作指南 / Guide](demo/Guide.txt)

```sh
cd tools/phone_fall
./Open.command --fetch --batch
/opt/anaconda3/bin/python3 validate.py --hapt --calls
/opt/anaconda3/bin/python3 check_live.py
```

- [check_live.py](check_live.py) · [DemoCheck.kt](DemoCheck.kt) · [LiveDetector.kt](live/src/main/kotlin/org/motionstudy/live/LiveDetector.kt)
- `$PHONE_FALL_HOME/validation/usb/summary.csv` · `versions.json`
- UMAFall recorded · IPqM 50 Hz · HAPT & i-PROGNOSIS optional · HAPT noncommercial research only
- [Android foreground service types](https://developer.android.com/develop/background-work/services/fgs/service-types#health)
