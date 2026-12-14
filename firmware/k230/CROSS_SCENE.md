# 跨场景验证与相对姿态复核

在 `e9e9ab8` 基线上进行的离线实验。保留已安装播放器、正式相机和告警路径。
先读[落地复核说明](LANDING.md)。本实验把新路径作为附加信号，与内置版逐段比较。
**暂不建议启用实验信号发送告警。** 在新的高位斜拍场景中两版都漏掉了大部分摔倒。

## 看结果

同一台开发机的本地目录为仓库同级的 `k230-eval/generalization`。

- 打开 `dev.html` 查看原有的 220 段录像，打开 `external.html` 查看新场景的 100 段。
  点“新增检出”“漏检”或“误报”可以定位录像。报告依赖本地视频，请保留目录结构。
- 打开 `size.html` 对比同一段视频在两种姿态输入尺寸下的判断和跟踪覆盖率。
  可切换内置版和实验版，分别查找提高分辨率后新增或丢失的检出。
- 在播放器中结束轮播，点“检测脚本”导入本地生成的 `TapCall-Relative.py`。
  右侧显示内置结果，视频下方显示实验版。可用 A4-Fall-05 对比，实验版在 3.520 秒确认。
  在“自选轮播”中添加 `clips` 里的 MP4 可以测试新场景。内置片库仍按原有 220 段统计。
  仅导入自己生成的可信脚本。脚本含本机时序参数，不随仓库分发。
- `dev.csv` 和 `external.csv` 保留每段每种采样方式的判断与时间。
  `rule` 为原规则，`combined` 为内置版，`trial` 为实验版。
  首次确认取各自路径中最早的信号，单独出现黄色疑似不给检出分。
  本机通过播放器隔离进程运行生成脚本，约 15 帧/秒下全部 320 段首次确认时间与评测一致。

## 新数据与试验顺序

新数据来自 Jose Camilo Eraso、Elena Muñoz、Mariela Muñoz、Jesus Pinto 的
[CAUCAFall v5](https://data.mendeley.com/datasets/7w7fccy7ky/5)，
[DOI 10.17632/7w7fccy7ky.5](https://doi.org/10.17632/7w7fccy7ky.5)，
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。
选用全部 10 人各 10 个动作的原始 AVI 视频。五类模拟跌倒与五类日常活动各 50 段。
日常活动包含走路、跳跃、下跪、坐下及拾物。高位固定摄像头与部分遮挡使它适合检查机位变化。

1. 按 URFD 时间标注复跑六组采样，基线 CSV 与上轮完全一致。
2. 仅用旧 220 段试验相对姿态复核。锁定 `relative_review.py` 后才对新组评分。
   锁定时 SHA-256 为 `c06e45ef9128f6b4082f60b3e19bc6d3a6a3e527cb54fedb384aeafa61fbe974`。
3. 从官方压缩包按范围取出 100 个 AVI 并验证 CRC。用 FFmpeg 直接封装成 MP4，
   保持压缩视频流不变。按实际解码时间戳采样。仅浏览器预览重新编码成 H.264。
   按文件所在动作组计分，使用整段标签，未测 CAUCAFall 落地延迟。
4. 首次独立比较后才进行姿态输入分辨率诊断。后续若根据本结果修改参数，
   应将本组视为开发数据，另留独立录像检验。所有结果均不能推算家庭环境下的可靠性。

## 检出和误报

| 数据组 | 摔倒 / 日常 | 原规则检出 | 内置检出 | 实验检出 | 内置误报 | 实验误报 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| URFD | 30 / 40 | 8 | 26 | 26 | 0 | 0 |
| GMDCSA24 | 67 / 83 | 15 | 45 | 53 | 1 | 1 |
| 开发集合计 | 97 / 123 | 23 | 71 | 79 | 1 | 1 |
| CAUCAFall 独立组 | 50 / 50 | 5 | 10 | 11 | 1 | 1 |

表中使用约 15 帧/秒。开发集新增 8 段全部来自 GMDCSA24 的第 3 和第 4 位参与者。
其中 3 段为持续横卧，5 段为追踪中断。误报仍为 A4-ADL-06 的俯卧撑。新组新增的
一段为 FallRightS9，两个版本均误报 PickupobjectS9。新组实验版剩余 39 段漏检中，
23 段的可跟踪帧不足一半，19 段片尾跟踪中断超过 1 秒，两类有重叠。
只有 4 段出现过疑似提示。片尾未跟踪不能单独证明发生了摔倒。

| 采样频率 | 开发集内置 / 实验检出 | 新组内置 / 实验检出 |
| --- | --- | --- |
| 约 7.5 帧/秒，偏移 0、1 | 51、50 / 65、61 | 6、5 / 9、10 |
| 约 5 帧/秒，偏移 0、1、2 | 31、26、22 / 39、34、34 | 1、3、3 / 4、4、3 |

各偏移组的误报数未增加。所有采样方式均未出现早于 URFD 落地标注的确认。
各组反复使用同一批视频，不能把不同偏移当成更多独立视频。

## 判定方法

[相对姿态复核](relative_review.py)读取同一条人体轨迹与同一份 32 × 24 绿色通道采样。
原有规则、时序网络和落地复核均保持原样。新路径保留下落前的身高、中心位置和
可见关节的最高点，用来判断姿态转平或急速下落。只有落点附近的像素相对原画面
持续改变、运动减弱且至少观察了 400 毫秒，才继续判断。

- FLAT 要求至少三次横卧观测，跨度至少 240 毫秒，中心高度相对稳定。
- LOST 要求跟踪中断前有多次横卧证据，或出现强烈下落并与画面底边保持距离。
  单纯丢失人体不能触发。起身、换人、多人、场景突变和长时间丢帧会重置观察。
- 新路径只会增加信号，无法消除内置误报。把坐下、俯卧撑、拾物和走出画面分别作为回归用例。

## 姿态输入尺寸对照

在看到独立组结果后，用同一批 100 段录像做桌面诊断。跟踪覆盖率是每段录像中
跟踪到人体的采样帧占比，表中按动作组取中位数。两种尺寸均使用相同的模型权重、
采样时刻、运动网格和判断参数，统一映射至 640 × 480 坐标。

| 输入 | 摔倒跟踪覆盖率 | 日常跟踪覆盖率 | 内置检出 | 实验检出 | 两版各自误报 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 320 × 320 | 45.9% | 95.7% | 10/50 | 11/50 | 1/50 |
| 640 × 640 | 88.9% | 98.3% | 19/50 | 21/50 | 2/50 |

实验版增加 13 段检出，也失去原先能检出的 3 段。两次误报分别是 PickupobjectS6
和 PickupobjectS9。更清楚的姿态输入有助于跟踪，但仍有 29 段摔倒未确认。
下一步优先试验在 320 输入上裁剪人体附近区域、跟踪中断时重新定位，并检查拾物时
快速起身的情况。需要另外测量设备上的推理耗时和丢帧率。

本次 640 推理在桌面使用 MPS，受内存限制，按录像顺序分批使用 16、8、4 帧。
复现脚本固定每批 4 帧，末批可重复最后一帧补齐形状，补齐部分的预测不会参与计分。
不同硬件和批量可能影响临界帧。全部 100 段的 320 跟踪帧数、原规则、内置版和实验版
首次确认时间均与上面的独立组逐项一致。此诊断没有更换设备模型或修改播放器。

## 板端复测

用原有姿态模型在设备内存临时复测。三个窗口从首帧开始，均已正常退出，
共 160 帧通过 SHA-256 校验。没有 UART 发送逻辑，不写启动脚本。下表为窗口内首次确认。

| 录像 | 帧数 | 板端跟踪帧 | 桌面内置 | 桌面实验 | 板端内置 | 板端实验 |
| --- | ---: | ---: | --- | --- | --- | --- |
| FallRightS9 | 55 | 41 | 无 | 3.200 秒 | 无 | 无 |
| PickupobjectS9 | 60 | 56 | 3.750 秒 | 3.750 秒 | 无 | 3.950 秒 |
| FallRightS2 | 45 | 27 | 2.600 秒 | 2.400 秒 | 无 | 无 |

这三个窗口有意包含新增检出、误报和常规命中。结果说明桌面上的改进未必能迁移到板端。
在 PickupobjectS9 中，板端原规则未触发，新增 LOST 路径出现误报。该例必须保留。
后续优先对齐两端的姿态关键点、人体可见区与遮挡处理，并补充不同机位的日常活动。

## 复现

在仓库根目录使用已配置的[桌面环境](VIDEO_REVIEW.md)。新环境请从官方记录获取原始录像，
将 `avi` 改为解压目录。脚本会检查全部 100 个文件名。生成文件留在仓库外。
每次选择新输出文件，已有外部数据时可省略 `--avi` 并复用之前的 `ext` 和预览视频。
不使用 MPS 时可省略 `--device mps`，未缓存的 640 推理默认在 CPU 运行。
切换推理设备时用新的输出目录，避免复用旧缓存。

```sh
home="$HOME/Library/Application Support/TapCall Review"
py="$home/env/bin/python"
src=firmware/k230
work=../k230-eval
out=$(mktemp -d "$work/cross.XXXXXX")
ext="$out/external"
avi="$work/generalization/CAUCAFall"
"$py" -B "$src/cross_scene.py" "$home" "$out/dev.csv" --labels "$work/clips/urfall-cam0-falls.csv" --rates
"$py" -B "$src/cross_scene.py" "$home" "$out/external.csv" --external "$ext" --avi "$avi" --rates
"$py" -B "$src/build_cross_scene.py" "$home" "$out/TapCall-Relative.py"
"$py" -B "$src/landing_report.py" "$home" "$out/dev.csv" "$out/dev.html"
mkdir "$ext/preview"
for video in "$ext"/clips/*.mp4
do
  ffmpeg -v error -nostdin -n -i "$video" -an -c:v libx264 -threads 2 -crf 21 -preset veryfast -pix_fmt yuv420p -movflags +faststart "$ext/preview/${video##*/}"
done
"$py" -B "$src/landing_report.py" "$ext" "$out/external.csv" "$out/external.html" --cauca
"$py" -B "$src/pose_scale_eval.py" "$home" "$ext" "$out/size.csv" --device mps
"$py" -B "$src/landing_report.py" "$ext" "$out/size.csv" "$out/size.html" --cauca
```

生成单独的板端实验脚本后只在 IDE 临时运行，确认显示 UART OFF。每段运行结束后再切换。
播放器的常规板端导出只使用内置版。

```sh
"$py" -B "$src/build_cross_scene.py" "$home" "$out/right9.py" --video "$ext/clips/FallRightS9.mp4" --count 55
"$py" -B "$src/build_cross_scene.py" "$home" "$out/pick9.py" --video "$ext/clips/PickupobjectS9.mp4" --count 60
"$py" -B "$src/build_cross_scene.py" "$home" "$out/right2.py" --video "$ext/clips/FallRightS2.mp4" --count 45
```
