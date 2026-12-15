# Vision demo for presenters | 视觉演示交接 | 視覺示範交接

[Desktop releases](https://github.com/vsd412/tapcall-2/releases/tag/review-mac-v1.0.0-beta.3) · [Bilingual presenter guide](../../docs/TapCall-Vision-Fall-Guide.pdf) · [Data credits](DATASETS.txt)

## A. Physical camera | 实体相机 | 實體相機

**Bring the prepared K230, its original card and a USB data cable.** The local three-minute demonstration uses the camera and its display. It requires no phone, stand, Wi-Fi or video library. It does not record or send alerts. Leave the stand disconnected.

1. Install [CanMV IDE K230 4.0.9](https://github.com/kendryte/canmv_ide/releases/tag/v4.0.9) for your computer. Download [Run-K230-Demo.py](https://github.com/vsd412/tapcall-2/releases/download/review-mac-v1.0.0-beta.3/Run-K230-Demo.py). Keep the file on the computer.
2. Connect the camera by USB, open the IDE and select **Connect** at the bottom left. Open the downloaded file and click **Run**. Keep the cable connected. The launcher checks the prepared script and model size on the card, then runs the script in memory.
3. Look for **UART OFF** and a moving picture on the display. Optional IDE preview uses **Frame Buffer**. Point at an unobstructed, consenting person standing or walking, or use a staged recording. Never ask anyone to fall. A test indication stays local.
4. The demonstration ends after about three minutes. Click **Run** again to repeat. Use **Stop** before disconnecting. After a power cycle, reconnect and run it again.

**Troubleshooting.** If the card is visible in the IDE you can also open `/sdcard/tapcall_focus_demo.py` directly. A missing file, changed script or missing model calls for checking the original card with the project owner. Do not flash firmware, format the card or save a new startup file. If **STAND** appears instead of **UART OFF**, stop the program. The separate wireless monitor can trigger real SOS actions.

**Privacy.** Keep the original card with the presenter. It may hold saved footage and pairing data. Do not copy its contents to a shared drive or show pairing details on a projector.

### 简体中文

带上原装存储卡和 USB 数据线。电脑安装上方的 IDE，下载启动文件。连接相机，在 IDE 左下角点连接，打开电脑上的启动文件并点运行。看到实时画面和 **UART OFF** 即可演示。三分钟后自动结束，断电后须重新运行。无需手机、底座或网络。请勿选择保存为 main.py。不要运行无线监测脚本或让人实际摔倒。

### 繁體中文

帶上原裝記憶卡及 USB 數據線。電腦安裝上方的 IDE，下載啟動檔。接上相機，在 IDE 左下角按連接，開啟電腦上的啟動檔並按執行。看到即時畫面及 **UART OFF** 就可以示範。三分鐘後自動結束，斷電後須重新執行。毋須手機、底座或網絡。請勿選擇儲存為 main.py。不要執行無線監測程式或讓人實際跌倒。

## B. Desktop replay | 电脑回放 | 電腦回放

Choose the viewer for your computer. No camera or IDE is required.

| Platform | First time | After setup |
| --- | --- | --- |
| [Mac arm64](https://github.com/vsd412/tapcall-2/releases/download/review-mac-v1.0.0-beta.3/TapCall-Review-Mac-arm64.zip) | macOS 15+, Python 3.13 arm64, open Setup.command | Open TapCall 摔倒检测.app |
| [Windows x64 preview](https://github.com/vsd412/tapcall-2/releases/download/review-mac-v1.0.0-beta.3/TapCall-Review-Windows-x64.zip) | Python 3.13 x64 with py launcher, open Setup.cmd | Open Start.cmd |

Extract the entire folder. Allow about 6 GB free. Read the [data credits](DATASETS.txt) before choosing the full non-commercial academic library. Press **Enter** at **[Y/n]**. Setup fetches the five data archives automatically and checks all 220 recordings. Finish this step before the event. After **220 clips ready**, start the app, select a language and open **Library**. A first run needs internet. Playback then works offline.

解压整个文件夹，首次运行安装程序。阅读授权说明，在 **[Y/n]** 处按回车，自动安装全部 220 段。等片库建好再打开播放器。现场可离线演示。

解壓整個資料夾，首次執行安裝程式。閱讀授權說明，在 **[Y/n]** 按 Enter，自動安裝全部 220 段。等片庫建好再開啟播放器。現場可以離線示範。

**Suggested order.** Play URFD fall 03, daily 33 and fall 18. Use **N** for the network, **S** for stars, **Space** to pause, and the arrow keys to step through frames. **Start demo** runs the existing loop. The library includes misses and false alarms. The viewer never sends alerts.

[Full installation, recovery and limitations](VIDEO_REVIEW.md#set-up-another-workstation) · [Camera connection guide](https://www.kendryte.com/k230_canmv/zh/v1.4/userguide/how_to_use_ide.html)
