"""Offline viewer translations. Keep detector IDs, filenames and raw exports intact."""
from video_library import atomic_write

LANGUAGES = {'zh-Hans': '简体中文', 'zh-Hant': '繁體中文', 'en': 'English'}
DEFAULT = 'zh-Hans'
_language = DEFAULT


def preference(home):
    try:
        code = (home/'language.txt').read_text(encoding='utf-8').strip()
        return code if code in LANGUAGES else DEFAULT
    except (OSError, UnicodeError):
        return DEFAULT


def set_language(code, home=None):
    global _language
    if code not in LANGUAGES:
        raise ValueError(code)
    if home is not None:
        atomic_write(home/'language.txt', code.encode())
    _language = code


def language():
    return _language


def tr(source, *values):
    text = source
    if _language != DEFAULT and source in MESSAGES:
        text = MESSAGES[source][1 if _language == 'en' else 0]
    return text.format(*values) if values else text


def error_text(message):
    # Built-in validation errors can also arrive prefixed by a script error type.
    kind, _, detail = message.partition(' ')
    if kind in ('ValueError', 'TypeError', 'RuntimeError') and detail in MESSAGES:
        return kind+' '+tr(detail)
    return tr(message)


def clip_title(entry):
    if entry.local:
        return entry.path.name
    category = tr('摔倒') if entry.fall else tr('日常')
    return f'{entry.source}   {category} {entry.number}'


# Simplified source -> Traditional Chinese, English.
MESSAGES = {
    # Playback
    '身体直立': ('身體直立', 'Upright'),
    '弯腰或低姿态': ('彎腰或低姿態', 'Bent or low'),
    '低位停留': ('低位停留', 'Staying low'),
    '疑似下落，观察中': ('疑似下落，觀察中', 'Possible fall'),
    '规则确认': ('規則確認', 'Rule confirmed'),
    '未追踪到人体': ('未追蹤到人體', 'No person tracked'),
    '姿态变化': ('姿態變化', 'Posture change'),
    '画面下缘运动': ('畫面下緣運動', 'Motion at lower edge'),
    '持续低位': ('持續低位', 'Staying low'),
    '追踪中断后运动': ('追蹤中斷後運動', 'Motion after track loss'),
    '规则确认摔倒': ('規則確認摔倒', 'Fall confirmed by pose'),
    '复核确认摔倒': ('覆核確認摔倒', 'Fall confirmed on review'),
    '落地复核  ·  ': ('落地覆核  ·  ', 'Landing ·  '),
    '疑似  ·  ': ('疑似  ·  ', 'Possible ·  '),
    '正在分析视频': ('正在分析影片', 'Analyzing video'),
    '将 MP4 拖到这里': ('將 MP4 拖到這裡', 'Drop an MP4 here'),
    '正在提取人体姿态与运动轨迹': ('正在提取人體姿態與運動軌跡', 'Extracting poses and tracking motion'),
    '或点此选择本地视频，最长 10 分钟': ('或點此選擇本機影片，最長 10 分鐘', 'or click to open a local clip up to 10 minutes long'),
    'TapCall  ·  摔倒检测回放': ('TapCall  ·  摔倒檢測回放', 'TapCall  ·  Visual Fall Replay'),
    '视觉摔倒检测': ('視覺摔倒檢測', 'Visual Fall Replay'),
    '检测回放': ('檢測回放', 'Replay'),
    '神经网络': ('神經網絡', 'Network'),
    '开始演示': ('開始示範', 'Start demo'),
    '循环播放精选摔倒与日常片段，按 Esc 结束': (
        '循環播放精選摔倒與日常片段，按 Esc 結束',
        'Loop selected falls and daily activities. Press Esc to stop.'),
    '自选轮播': ('自訂輪播', 'Playlist'),
    '演示片库   {0}': ('示範片庫   {0}', 'Library   {0}'),
    '选择视频': ('選擇影片', 'Open video'),
    '检测脚本': ('檢測腳本', 'Script'),
    '导入本机 Python 脚本，与内置检测对比。请先结束轮播。': (
        '匯入本機 Python 腳本，與內建檢測對比。請先結束輪播。',
        'End the demo to compare a local Python script with the built-in detector.'),
    '等待视频': ('等待影片', 'No video'),
    '上一段': ('上一段', 'Previous'),
    '下一段': ('下一段', 'Next'),
    '重新分析': ('重新分析', 'Reanalyze'),
    '从视频重新提取姿态，跳过片库缓存': ('從影片重新提取姿態，跳過片庫快取', 'Extract fresh poses without using the library cache.'),
    '显示骨架': ('顯示骨架', 'Skeleton'),
    '定位首次检出': ('定位首次檢出', 'First hit'),
    '播放': ('播放', 'Play'),
    '上一帧': ('上一幀', 'Prev frame'),
    '下一帧': ('下一幀', 'Next frame'),
    '整段结果': ('整段結果', 'Clip result'),
    '打开视频后自动检测': ('開啟影片後自動檢測', 'Open a video to analyze it'),
    '等待分析': ('等待分析', 'Ready'),
    '疑似事件仅供人工复核。': ('疑似事件僅供人工覆核。', 'Review possible falls before drawing conclusions.'),
    '逐帧指标': ('逐幀指標', 'Frame metrics'),
    '判定说明': ('判定說明', 'Guide'),
    '人体追踪  /  暂无数据': ('人體追蹤  /  尚無資料', 'No tracking data'),
    '事件定位': ('事件定位', 'Events'),
    '点击定位': ('按一下定位', 'Click to seek'),
    '导出指标 CSV': ('匯出指標 CSV', 'Export CSV'),
    '导出板端复测片段': ('匯出板端復測片段', 'Export board clip'),
    '导出当前帧附近的短片段。内含视频和本地模型，请勿上传。': (
        '匯出目前幀附近的短片段。內含影片和本機模型，請勿上傳。',
        'Export nearby frames with local weights. Keep this file private.'),
    '空格': ('空白鍵', 'Space'),
    '播放 / 暂停': ('播放 / 暫停', 'Play / pause'),
    '逐帧查看': ('逐幀查看', 'Step'),
    '星标': ('星號', 'Star'),
    '切换视图': ('切換視圖', 'Switch view'),
    '片库': ('片庫', 'Library'),
    '打开视频': ('開啟影片', 'Open'),
    '结束演示': ('結束示範', 'End demo'),
    '退帧': ('退幀', 'Back'),
    '进帧': ('進幀', 'Next'),
    '当前对比脚本  ': ('目前對比腳本  ', 'Current script  '),
    '与内置检测逐帧对比': ('與內建檢測逐幀對比', 'Compare each frame with the built-in detector'),
    '仅导入可信的单文件 Python 脚本。脚本在本机隔离运行，每段视频重新开始。退出应用后清除选择。\n\n可使用示例中的 PoseFallDetector 类，或定义 detect(t_ms, people, grid) 返回 True 或 False。\n\n片库统计、右侧指标和板端导出始终使用内置算法。': (
        '請只匯入可信的單一 Python 腳本。每段影片均在本機獨立的隔離環境中執行。離開程式後會清除選擇。\n\n可使用範例中的 PoseFallDetector 類別，或定義 detect(t_ms, people, grid) 並傳回 True 或 False。\n\n片庫統計、右側指標及匯出片段均使用內建演算法。',
        'Only import trusted, single-file Python scripts. Each video runs in a fresh local sandbox. The selection clears on exit.\n\nUse the sample PoseFallDetector class or define detect(t_ms, people, grid) returning True or False.\n\nLibrary results, frame metrics and board exports always use the built-in detector.'),
    '导入脚本': ('匯入腳本', 'Import script'),
    '另存示例': ('另存示例', 'Save example'),
    '移除脚本': ('移除腳本', 'Remove script'),
    '取消': ('取消', 'Cancel'),
    '保存原规则示例': ('儲存原規則示例', 'Save example detector'),
    '选择可信的检测脚本': ('選擇可信的檢測腳本', 'Select a trusted script'),
    '无法读取或保存脚本': ('無法讀取或儲存腳本', 'Could not read or save the script'),
    '脚本对比中': ('腳本比較中', 'Comparing'),
    '对比  ·  ': ('對比  ·  ', 'Compare ·  '),
    '选择视频开始对比': ('選擇影片開始對比', 'Open a video to compare'),
    '脚本错误': ('腳本錯誤', 'Script error'),
    '脚本未完成': ('腳本未完成', 'Script stopped'),
    '查看错误': ('查看錯誤', 'View error'),
    '尚未检出': ('尚未檢出', 'No hit yet'),
    '未检出': ('未檢出', 'No hit'),
    '检出摔倒  ': ('檢出摔倒  ', 'Fall detected  '),
    '演示片库': ('示範片庫', 'Library'),
    '缺少已验证的摔倒和日常片段，请重新生成本地片库索引。': (
        '缺少已驗證的摔倒和日常片段，請重新生成本機片庫索引。',
        'No verified fall and daily pairs. Rebuild the library index.'),
    '停止循环并查看当前视频的整段结果': ('停止循環並查看目前影片的整段結果', 'Stop looping and inspect the current clip.'),
    '下一段无法读取，轮播已结束。请检查本地片库。': (
        '下一段無法讀取，輪播已結束。請檢查本機片庫。',
        'Could not open the next clip. Playback stopped. Check the local library.'),
    '追踪 {0}/{1} 帧  {2:.0%}': ('追蹤 {0}/{1} 幀  {2:.0%}', 'Tracked {0}/{1}  ·  {2:.0%}'),
    '等待事件': ('等待事件', 'Waiting for events'),
    '疑似摔倒': ('疑似摔倒', 'Possible fall'),
    '已检测到': ('已檢測到', 'Cue · '),
    '，继续观察姿态与运动。': ('，繼續觀察姿態與運動。', '. Checking posture and motion.'),
    '等待人体出现': ('等待人體出現', 'Waiting for a person'),
    '当前画面没有可用的人体轨迹。': ('目前畫面沒有可用的人體軌跡。', 'No usable body track in this frame.'),
    '下落观察中': ('下落觀察中', 'Watching descent'),
    '已检测到快速下落，正在检查低位姿态是否持续。': (
        '已檢測到快速下落，正在檢查低位姿態是否持續。',
        'Rapid descent. Checking for a sustained low pose.'),
    '未触发检测': ('未觸發檢測', 'No event'),
    '正在追踪人体，尚未发现需要复核的事件。': ('正在追蹤人體，尚未發現需要覆核的事件。', 'Tracking a person. No review cues so far.'),
    '正在取消': ('正在取消', 'Canceling'),
    '选择本地视频': ('選擇本機影片', 'Open a local video'),
    '视频 (*.mp4 *.mov *.m4v *.MP4 *.MOV *.M4V)': (
        '影片 (*.mp4 *.mov *.m4v *.MP4 *.MOV *.M4V)',
        'Video (*.mp4 *.mov *.m4v *.MP4 *.MOV *.M4V)'),
    '正在对比': ('正在對比', 'Comparing'),
    '取消分析': ('取消分析', 'Cancel analysis'),
    '正在准备演示': ('正在準備示範', 'Preparing demo'),
    '分析中': ('分析中', 'Analyzing'),
    '首次载入模型可能需要几秒钟': ('首次載入模型可能需要幾秒鐘', 'First load may take a moment'),
    '等待结果': ('等待結果', 'Waiting for results'),
    '分析完成后自动播放。': ('分析完成後自動播放。', 'Playback starts after analysis.'),
    '正在查找事件': ('正在尋找事件', 'Finding events'),
    '无法分析': ('無法分析', 'Analysis failed'),
    '已取消': ('已取消', 'Canceled'),
    '请重新选择视频': ('請重新選擇影片', 'Choose another video'),
    '支持 MP4、MOV 和 M4V': ('支援 MP4、MOV 和 M4V', 'Supports MP4, MOV and M4V'),
    '暂无事件': ('尚無事件', 'No events'),
    '无法分析视频': ('無法分析影片', 'Could not analyze the video'),
    '检测结果与片库索引不一致，已结束轮播。请重新分析片库。': (
        '檢測結果與片庫索引不一致，已結束輪播。請重新分析片庫。',
        'The result changed. Demo stopped. Rebuild the library index.'),
    '内置判断': ('內建判斷', 'Built-in check'),
    '内置结果': ('內建結果', 'Built-in result'),
    '当前判断': ('目前判斷', 'Live result'),
    '随机轮播': ('隨機輪播', 'Shuffle'),
    '精选轮播': ('精選輪播', 'Demo'),
    '按视频时间显示检测结果': ('按影片時間顯示檢測結果', 'Reveal results as the clip plays.'),
    '本段没有标记': ('本段沒有標記', 'No markers'),
    '确认后  ·  逐帧指标': ('確認後  ·  逐幀指標', 'After confirmation'),
    '轨迹 {0}': ('軌跡 {0}', 'Track {0}'),
    '轨迹 {0} 已中断': ('軌跡 {0} 已中斷', 'Track {0} lost'),
    '暂无轨迹': ('尚無軌跡', 'No track'),
    '    当前 / 参考': ('    目前 / 參考', '    Value / limit'),
    '第 {0} 帧  ·  追踪 {1} 人  ·  {2}{3}': (
        '第 {0} 幀  ·  追蹤 {1} 人  ·  {2}{3}',
        'Frame {0}  ·  People {1}  ·  {2}{3}'),
    '骨架中断  ·  复核记录': ('骨架中斷  ·  覆核記錄', 'Track lost · Evidence'),
    '第 {0} 帧无骨架    下列为 {1:.3f} 秒的记录': (
        '第 {0} 幀無骨架    下列為 {1:.3f} 秒的記錄',
        'Frame {0} untracked   ·   Evidence at {1:.3f} s'),
    '暂停': ('暫停', 'Pause'),
    '重播': ('重播', 'Replay'),
    '导出到本机': ('匯出到本機', 'Export locally'),
    '请选择正确的文件扩展名': ('請選擇正確的副檔名', 'Select the correct file extension.'),
    '已导出板端复测脚本': ('已匯出板端復測腳本', 'Board replay exported'),
    '{0} 至 {1}\n\n在板端 IDE 中打开并运行。UART 已关闭。片段从空历史开始，结果可能不同。文件包含视频和本地模型，请勿上传或设为启动脚本。': (
        '{0} 至 {1}\n\n在板端 IDE 中開啟並執行。UART 已關閉。片段從空歷史開始，結果可能不同。檔案包含影片和本機模型，請勿上傳或設為啟動腳本。',
        '{0} to {1}\n\nRun the clip in the board IDE. UART is off. Starting without prior frames may change results. The file includes video and model weights. Do not upload it or set it as a startup script.'),
    '已导出检测记录    ': ('已匯出檢測記錄    ', 'Exported    '),
    '导出失败': ('匯出失敗', 'Export failed'),
    'TapCall 摔倒检测': ('TapCall 摔倒檢測', 'TapCall Visual Fall Replay'),
    # Library and measurements
    '快速确认': ('快速確認', 'Fast'),
    '常规确认': ('常規確認', 'Standard'),
    '低位持续': ('低位持續', 'Low pose'),
    '轨迹中断': ('軌跡中斷', 'Track lost'),
    '低位确认': ('低位確認', 'Low pose'),
    '中断后确认': ('中斷後確認', 'After loss'),
    '仅疑似': ('僅屬疑似', 'Possible'),
    '未触发': ('未觸發', 'No event'),
    '未追踪': ('未追蹤', 'No track'),
    '落地后保持低位': ('落地後保持低位', 'Stays low'),
    '画面下缘': ('畫面下緣', 'Lower edge'),
    '日常对照': ('日常對照', 'Daily activity'),
    '快速确认示例': ('快速確認示例', 'Fast descent'),
    '站立后向后跌': ('站立後向後跌', 'Falls backward'),
    '从椅子侧跌': ('從椅子側跌', 'Off a chair'),
    '向后跌倒': ('向後跌倒', 'Falls backward'),
    '追踪中断': ('追蹤中斷', 'Track lost'),
    '室内走动': ('室內走動', 'Walking'),
    '弯腰练习': ('彎腰練習', 'Bending'),
    '俯卧撑': ('掌上壓', 'Push-ups'),
    '漏检复盘': ('漏檢復盤', 'Missed fall'),
    '快速下落并明显倾斜，观察至少 0.70 秒，至少 3 次低位稳定。': (
        '快速下落並明顯傾斜，觀察至少 0.70 秒，至少 3 次低位穩定。',
        'Rapid descent and strong tilt, with at least 3 stable low readings after a watch period of at least 0.70 s.'),
    '持续观察至少 1.8 秒，关节移动已降至阈值以内。': (
        '持續觀察至少 1.8 秒，關節移動已降至門檻以內。',
        'After at least 1.8 s, joint movement is within the stability limit.'),
    '仍能看到身体保持低位，落点附近画面变化持续，运动减弱。': (
        '仍能看到身體保持低位，落點附近畫面變化持續，運動減弱。',
        'The body stays low. Changes persist near the landing point as motion slows.'),
    '下落时丢失骨架，结合落点变化间接判断，建议人工复核。': (
        '下落時失去骨架，結合落點變化間接判斷，建議人工覆核。',
        'Tracking stopped during descent. Motion near the landing point gives indirect evidence. Review the clip.'),
    '有可疑信号，未达到任何确认条件。': (
        '有可疑訊號，未達到任何確認條件。',
        'A cue appeared without enough evidence to confirm a fall.'),
    '有人体轨迹，未触发疑似或确认。': (
        '有人體軌跡，未觸發疑似或確認。',
        'A person was tracked without any fall cues or confirmations.'),
    '全段无可用人体轨迹。': ('全段無可用人體軌跡。', 'No usable body track throughout the clip.'),
    '暂无样本': ('尚無樣本', 'No samples'),
    '摔倒检出': ('摔倒檢出', 'Detected'),
    '漏检': ('漏檢', 'Missed'),
    '日常误报': ('日常誤報', 'False alarms'),
    '取消星标': ('取消星號', 'Remove star'),
    '添加星标': ('加上星號', 'Add star'),
    '无法保存星标': ('無法儲存星號', 'Could not save favorites'),
    '本机视频': ('本機影片', 'Local video'),
    '本机': ('本機', 'Local'),
    '待分析': ('待分析', 'Pending'),
    '全部视频': ('全部影片', 'All clips'),
    '星标收藏': ('星號收藏', 'Starred'),
    '摔倒样本': ('摔倒樣本', 'Falls'),
    '日常样本': ('日常樣本', 'Daily activities'),
    '摔倒漏检': ('摔倒漏檢', 'Missed falls'),
    '全部来源': ('全部來源', 'All sources'),
    '搜索编号或场景，如 03': ('搜尋編號或場景，如 03', 'Search ID or scene'),
    '单击播放，点击星形收藏。统计覆盖全片库已分析视频，漏检仅计无任何标记的摔倒。': (
        '按一下播放，按星號收藏。統計涵蓋全片庫已分析的影片，漏檢只計完全沒有標記的摔倒。',
        'Click a clip to play or a star to save it. Counts cover all analyzed clips. Missed falls have no markers.'),
    '    S 切换星标': ('    S 切換星號', '    S toggles the star'),
    '演示片库    {0} / {1}': ('示範片庫    {0} / {1}', 'Library    {0} / {1}'),
    '点视频右上角的星形收藏': ('按影片右上角的星號即可收藏', 'Star a clip to save it here'),
    '无匹配结果': ('沒有符合的結果', 'No matches'),
    '点缩略图添加或取消轮播，点星形收藏。播放顺序和文件路径仅保存在本机。': (
        '點縮圖加入或取消輪播，點星形收藏。播放順序和檔案路徑僅儲存在本機。',
        'Click a thumbnail to toggle it in the queue. Stars are separate. Order and paths stay on this device.'),
    '清空': ('清空', 'Clear'),
    '上移': ('上移', 'Up'),
    '下移': ('下移', 'Down'),
    '移除': ('移除', 'Remove'),
    '添加本机视频': ('加入本機影片', 'Add local videos'),
    '按列表顺序循环': ('按列表順序循環', 'Loop in order'),
    '每轮随机播放': ('每輪隨機播放', 'Shuffle each round'),
    '保存并播放': ('儲存並播放', 'Save and play'),
    '可多选 MP4、MOV 或 M4V。仅在本机保存文件路径。': (
        '可多選 MP4、MOV 或 M4V。僅在本機儲存檔案路徑。',
        'Select MP4, MOV or M4V files. Paths stay local.'),
    '保存空列表': ('儲存空列表', 'Save empty list'),
    '播放列表   {0} 段': ('播放列表   {0} 段', 'Playlist   {0}'),
    '无法保存播放列表': ('無法儲存播放列表', 'Could not save playlist'),
    '{0:.3f} 秒 · {1}': ('{0:.3f} 秒 · {1}', '{0:.3f} s · {1}'),
    '轨迹中断，落点变化提供间接证据，建议复核。': (
        '軌跡中斷，落點變化提供間接證據，建議覆核。',
        'Track lost. Indirect evidence only. Review the clip.'),
    '身体持续处于低位，落点附近运动减弱。': ('身體持續處於低位，落點附近運動減弱。', 'Body stayed low as motion slowed near the landing.'),
    '原规则未确认': ('原規則未確認', 'No rule hit'),
    '观察 {0} 毫秒': ('觀察 {0} 毫秒', 'Watched {0} ms'),
    '{0:.3f} 秒触发{1}，事件来自追踪 {2}。': ('{0:.3f} 秒觸發{1}，事件來自追蹤 {2}。', '{0:.3f} s · {1} · Track {2}'),
    '{0:.3f} 秒触发{1}。': ('{0:.3f} 秒觸發{1}。', '{0:.3f} s · {1}. '),
    '观察 {0:.3f} 秒，{1} 次低位观察跨越 {2} 毫秒。': (
        '觀察 {0:.3f} 秒，{1} 次低位觀察跨越 {2} 毫秒。',
        '{0:.3f} s observed, {1} low readings over {2} ms.'),
    '观察 {0:.3f} 秒，关节移动已降至 {1:.3f} 身高/秒。': (
        '觀察 {0:.3f} 秒，關節移動已降至 {1:.3f} 身高/秒。',
        '{0:.3f} s observed. Joint speed fell to {1:.3f} heights/s.'),
    '常规观察 {0:.3f} / {1:.3f} 秒，片尾仍在观察。\n快速路径最长稳定 {2} 毫秒，要求至少 180 毫秒。': (
        '一般觀察 {0:.3f} / {1:.3f} 秒，片尾仍在觀察。\n快速路徑最長穩定 {2} 毫秒，要求至少 180 毫秒。',
        'Clip ended during review ({0:.3f}/{1:.3f} s).\nFast stability reached {2} of 180 ms.'),
    '片尾仍在观察。常规路径还要求关节移动足够小，快速路径要求强下落后持续稳定。': (
        '片尾仍在觀察。常規路徑還要求關節移動足夠小，快速路徑要求強下落後持續穩定。',
        'Clip ended during review. The standard path needs still joints. The fast path needs a strong, stable drop.'),
    '仅触发复核提示。点击下方事件，查看该时刻的姿态与运动数据。': (
        '僅觸發覆核提示。按一下下方事件，查看該時刻的姿態與運動資料。',
        'Possible fall only. Select an event to inspect the pose and motion.'),
    '追踪不足，请检查取景和遮挡。': ('追蹤不足，請檢查取景和遮擋。', 'Limited tracking. Check framing and obstructions.'),
    '未发现标记，仍可能漏检。': ('未發現標記，仍可能漏檢。', 'No markers. A fall could still have been missed.'),
    '四种确认方式': ('四種確認方式', 'Four ways to confirm a fall'),
    '单段可满足多种条件。片库优先标注姿态规则，回放按时间显示首次确认。': (
        '單段可滿足多種條件。片庫優先標示姿態規則，回放按時間顯示首次確認。',
        'A clip can meet multiple conditions. Library badges prioritize pose rules. Replay shows the first confirmation.'),
    '其他结果': ('其他結果', 'Other outcomes'),
    '怎样读图': ('怎樣讀圖', 'Reading the graph'),
    '落地复核至少观察 320 毫秒，需疑似信号、落点附近至少 3 次持续变化且跨度至少 180 毫秒，并看到运动减弱。仅丢失骨架不会确认摔倒。': (
        '落地覆核至少觀察 320 毫秒，需疑似訊號、落點附近至少 3 次持續變化且跨度至少 180 毫秒，並看到運動減弱。僅失去骨架不會確認摔倒。',
        'Landing review takes at least 320 ms. It needs a cue, changes near the landing point in at least three samples over 180 ms or more, and slowing motion. Track loss alone cannot confirm a fall.'),
    '时序分达到 0.80 后还需满足姿态和连续性条件。青线与橙线分别表示正负贡献，灰格表示缺失。时序分不等于摔倒概率。结果仅供本机回放参考。': (
        '時序分數達到 0.80 後還需滿足姿態和連續性條件。青線與橙線分別表示正負貢獻，灰格表示缺失。時序分數不等於摔倒機率。結果僅供本機回放參考。',
        'A score of 0.80 still needs posture and timing checks. Teal and orange links show positive and negative contributions. Gray cells mark missing data. The score is not a probability. For local review only.'),
    '关闭': ('關閉', 'Close'),
    '逐帧检测指标': ('逐幀檢測指標', 'Frame measurements'),
    '下落幅度': ('下落幅度', 'Drop'),
    '身高': ('身高', 'H'),
    '峰值速度': ('峰值速度', 'Peak speed'),
    '身高/秒': ('身高/秒', 'H/s'),
    '躯干倾角': ('軀幹傾角', 'Tilt'),
    '观察  ·  快 / 常': ('觀察  ·  快 / 常', 'Fast / normal'),
    '秒': ('秒', 's'),
    '关节移动': ('關節移動', 'Joint motion'),
    '快速稳定': ('快速穩定', 'Stable'),
    '   {0} 次': ('   {0} 次', '   × {0}'),
    '毫秒': ('毫秒', 'ms'),
    '时序分  ·  非概率': ('時序分數 · 非機率', 'Score'),
    '落地复核观察': ('落地覆核觀察', 'Landing check'),
    '骨架中断': ('骨架中斷', 'Track lost for'),
    '{0} 毫秒': ('{0} 毫秒', '{0} ms'),
    '落地观察': ('落地觀察', 'Landing check'),
    '{0} / 320 毫秒': ('{0} / 320 毫秒', '{0} / 320 ms'),
    '运动网格': ('運動網格', 'Motion grid'),
    '运动峰值': ('運動峰值', 'Peak motion'),
    '{0} 格': ('{0} 格', '{0} cells'),
    '观察帧运动': ('觀察幀運動', 'Motion in frame'),
    '此帧没有关节读数或时序分。': ('此幀沒有關節讀數或時序分數。', 'No joint readings or model score for this frame.'),
    '通过下落前的姿态与落点附近的变化复核。': (
        '通過下落前的姿態與落點附近的變化覆核。',
        'Review uses earlier poses and motion near landing.'),
    '{0:.2f} 或 {1:.2f}': ('{0:.2f} 或 {1:.2f}', '{0:.2f} or {1:.2f}'),
    # Network inspector
    '水平位移': ('水平位移', 'X shift'),
    '垂直位移': ('垂直位移', 'Y shift'),
    '宽高比': ('寬高比', 'Aspect'),
    '下落速度': ('下落速度', 'Speed'),
    '距今时间': ('距今時間', 'Time lag'),
    '可见标记': ('可見標記', 'Visible'),
    '时序网络输入、隐藏层和输出': ('時序網絡輸入、隱藏層和輸出', 'Temporal network inputs, hidden layer and output'),
    '输入   8 × 8': ('輸入   8 × 8', 'Input   8 × 8'),
    '旧 → 新': ('舊 → 新', 'Old → new'),
    '时序分': ('時序分數', 'Score'),
    '达到参考值': ('達到參考值', 'At or above'),
    '低于参考值': ('低於參考值', 'Below'),
    '未计算': ('未計算', 'No score'),
    '参考值 {0:.2f}': ('參考值 {0:.2f}', 'Cutoff {0:.2f}'),
    'H{0}    偏置 {1:+.3f}    激活值 {2:.3f}    对输出的贡献 {3:+.3f}（激活函数前）': (
        'H{0}    偏差 {1:+.3f}    激活值 {2:.3f}    對輸出的貢獻 {3:+.3f}（激活函數前）',
        'H{0}    Bias {1:+.3f}    Activation {2:.3f}    Pre-sigmoid contribution {3:+.3f}'),
    '缺失，输入填 0': ('缺失，輸入填 0', 'Missing, filled with 0'),
    '{0}    距今 {1}–{2} 毫秒    模型输入 {3}    连线汇总该行 8 格': (
        '{0}    距今 {1}–{2} 毫秒    模型輸入 {3}    連線匯總該行 8 格',
        '{0}    {1}–{2} ms ago    Input {3}    Links sum all 8 cells'),
    '轨迹 {0}    每格 {1} 毫秒    青线为正贡献，橙线为负贡献    点方格或节点查看数值': (
        '軌跡 {0}    每格 {1} 毫秒    青線為正貢獻，橙線為負貢獻    點方格或節點查看數值',
        'Track {0}    {1} ms/bin    Teal adds, orange subtracts    Click to inspect'),
    '时序神经网络': ('時序神經網絡', 'Temporal neural network'),
    '峰值帧': ('峰值幀', 'Peak frame'),
    '姿态规则': ('姿態規則', 'Pose rules'),
    '落地复核': ('落地覆核', 'Landing check'),
    '截至当前帧': ('截至目前幀', 'So far'),
    '视频帧   →   姿态网络   →   17 个关节点   →   1.2 秒姿态窗口   →   时序分': (
        '影格   →   姿態網絡   →   17 個關節點   →   1.2 秒視窗   →   時序分數',
        'Frame   →   Pose network   →   17 joints   →   1.2 s window   →   Score'),
    '播放视频后显示实际模型输入和激活值。': (
        '播放影片後顯示實際模型輸入和激活值。',
        'Play a clip to inspect model inputs and activations.'),
    '时序分仅辅助筛查。姿态规则可独立确认，落地复核还要结合画面运动。': (
        '時序分數僅輔助篩查。姿態規則可獨立確認，落地覆核還要結合畫面運動。',
        'The score helps flag candidates. Pose rules can confirm a fall independently. Landing review also checks motion.'),
    '{0:.3f} 秒，时序分 {1:.3f}': ('{0:.3f} 秒，時序分數 {1:.3f}', '{0:.3f} s, score {1:.3f}'),
    '暂无时序分': ('尚無時序分數', 'No score available'),
    '已播峰值帧': ('已播峰值幀', 'Peak so far'),
    '视频帧   →   姿态网络   →   {0} 人 × 17 关节点   →   1.2 秒窗口   →   时序分': (
        '影格   →   姿態網絡   →   {0} 人 × 17 關節點   →   1.2 秒視窗   →   時序分數',
        'Frame   →   Pose network   →   {0} × 17 joints   →   1.2 s window   →   Score'),
    '本机未加载时序权重，仅使用姿态规则。': (
        '本機未載入時序權重，僅使用姿態規則。',
        'Temporal weights unavailable. Only pose rules are running.'),
    '当前帧没有有效骨架，时序网络未运行。画面运动仍可用于复核。': (
        '目前幀沒有有效骨架，時序網絡未執行。畫面運動仍可用於覆核。',
        'No pose to score. Image motion can still support a landing check.'),
    '需同一人至少 250 毫秒的轨迹，且下落至少 0.14 身高，才计算时序分。': (
        '需同一人至少 250 毫秒的軌跡，且下落至少 0.14 身高，才計算時序分數。',
        'Scoring requires a 250 ms track and a drop of at least 0.14 body heights.'),
    '已确认': ('已確認', 'Confirmed'),
    '候选观察中': ('候選觀察中', 'Watching'),
    '未确认': ('未確認', 'Unconfirmed'),
    '未启用': ('未啟用', 'Off'),
    '检出摔倒': ('檢出摔倒', 'Fall detected'),
    '骨架中断 {0} 毫秒，运动从峰值 {1} 格降至 {2} 格。画面变化仅提供间接证据。': (
        '骨架中斷 {0} 毫秒，運動從峰值 {1} 格降至 {2} 格。畫面變化僅提供間接證據。',
        'Track lost for {0} ms. Motion went from a peak of {1} cells to {2}. This is indirect evidence.'),
    '落地观察期间，当前运动 {0} 格，峰值 {1} 格。还需检查落点是否持续变化。': (
        '落地觀察期間，目前運動 {0} 格，峰值 {1} 格。還需檢查落點是否持續變化。',
        'Motion in {0} cells, peak {1}. The landing check also looks for persistent changes.'),
    '首次检出 {0:.3f} 秒，{1}。': ('首次檢出 {0:.3f} 秒，{1}。', 'First hit at {0:.3f} s · {1}. '),
    '骨架已中断，依据落点变化间接判断，建议人工复核。': (
        '骨架已中斷，依據落點變化間接判斷，建議人工覆核。',
        'Track lost. Review the indirect motion evidence.'),
    '可在检测回放查看事件和逐帧指标。': ('可在檢測回放查看事件和逐幀指標。', 'See Replay for events and frame metrics.'),
    '时序分不代表摔倒概率。姿态规则可以独立确认，落地复核还要结合画面运动。': (
        '時序分數不代表摔倒機率。姿態規則可以獨立確認，落地覆核還要結合畫面運動。',
        'The score is not a probability. Pose rules can confirm a fall independently. Landing review also checks motion.'),
    '时序分曲线，空白表示未计算，点击跳到相应时间': (
        '時序分數曲線，空白表示未計算，按一下跳到相應時間',
        'Score history. Gaps indicate no inference. Click to seek.'),
    '空白为未计算    ·    点击定位': ('空白為未計算    ·    按一下定位', 'Gaps indicate no score    ·    Click to seek'),
    # Input and validation
    '无法选取右半幅画面': ('無法選取右半幅畫面', 'Could not select the right half of the frame.'),
    '请选择本机 MP4、MOV 或 M4V 视频': ('請選擇本機 MP4、MOV 或 M4V 影片', 'Select a local MP4, MOV or M4V video.'),
    '无法识别视频容器，请先导出为 MP4': (
        '無法識別影片容器，請先匯出為 MP4',
        'Unknown video container. Export the video as MP4 first.'),
    '无法读取视频，请尝试 H.264 格式的 MP4': ('無法讀取影片，請嘗試 H.264 格式的 MP4', 'Cannot read video. Try an H.264 MP4.'),
    '请截取不超过 10 分钟的片段': ('請截取不超過 10 分鐘的片段', 'Choose a clip up to 10 minutes long.'),
    '视频中途改变了分辨率，请分段检测': (
        '影片中途改變了解像度，請分段檢測',
        'Resolution changed during playback. Analyze the sections separately.'),
    '视频为空或解码提前中断，请检查文件完整性': (
        '影片為空或解碼提前中斷，請檢查檔案完整性',
        'The video is empty or decoding stopped early. Check the file.'),
    '请先在本地模型目录中放入姿态模型 yolov8n-pose.pt': (
        '請先在本機模型目錄中放入姿態模型 yolov8n-pose.pt',
        'Place yolov8n-pose.pt in the local model directory first.'),
    '姿态模型与时序模型不匹配，请检查模型目录': (
        '姿態模型與時序模型不相符，請檢查模型資料夾',
        'Pose and temporal weights do not match. Check the model directory.'),
    '板端复测需要本地时序模型': ('板端復測需要本機時序模型', 'Board replay requires local temporal weights.'),
    '请选择不超过 256 KB 的单个 Python 脚本。': (
        '請選擇不超過 256 KB 的單個 Python 腳本。',
        'Select a single Python script up to 256 KB.'),
    '脚本对比需要本机系统的隔离环境。': ('腳本比較需要本機系統的隔離環境。', 'Script comparison requires a local sandbox.'),
    '脚本运行超时': ('腳本執行超時', 'Script timed out.'),
    '脚本未完成，请检查隔离环境或资源用量。': (
        '腳本未完成，請檢查隔離環境或資源用量。',
        'Script failed. Check the sandbox and resource usage.'),
    '无法启用脚本隔离': ('無法啟用腳本隔離', 'Could not start the sandbox.'),
    '请提供 detect(t_ms, people, grid) 或 PoseFallDetector 类。': (
        '請提供 detect(t_ms, people, grid) 或 PoseFallDetector 類。',
        'Provide detect(t_ms, people, grid) or a PoseFallDetector class.'),
    'detect 必须返回 True 或 False。': ('detect 必須返回 True 或 False。', 'detect must return True or False.'),
    '摔倒': ('摔倒', 'Fall'),
    '日常': ('日常', 'Daily'),
    '无法保存语言设置': (
        '無法儲存語言設定',
        'Could not save the language'),
    '读图指南': (
        '讀圖指南',
        'Read the graph'),
    '从方格到摔倒判断': (
        '從方格到摔倒判斷',
        'From input cells to the fall decision'),
    '每列代表 150 毫秒，从左到右共 1.2 秒。每列取该时段最后一次有效姿态。': (
        '每欄代表 150 毫秒，從左到右共 1.2 秒。每欄取該時段最後一次有效姿態。',
        'Each column uses the last valid pose in a 150 ms interval. Read left to right across 1.2 seconds.'),
    '横向移动了多远。按估计身高换算，左右方向都取正值。': (
        '橫向移動了多遠。按估計身高換算，左右方向都取正值。',
        'Horizontal distance from the current center, in body heights. Both directions are positive.'),
    '身体中心相对当时下降了多少。正值向下，负值向上。': (
        '身體中心相對當時下降了多少。正值向下，負值向上。',
        'How far the center has moved down since then. Negative values mean it moved up.'),
    '躯干偏离直立的角度除以 90°。接近 1 表示接近水平。': (
        '軀幹偏離直立的角度除以 90°。接近 1 表示接近水平。',
        'Tilt from vertical divided by 90°. A value near 1 means the torso is almost horizontal.'),
    '人体框的宽度除以高度后再除以 2。身体横躺时通常较大。': (
        '人體框的寬度除以高度後再除以 2。身體橫躺時通常較大。',
        'Half the body box width-to-height ratio. A horizontal body often gives a larger value.'),
    '当时轨迹中已观察到的下落距离，按身高换算，上限为 1。': (
        '當時軌跡中已觀察到的下落距離，按身高換算，上限為 1。',
        'Drop observed in the track at that time, in body heights (H), capped at 1.'),
    '下落峰值速度除以每秒 1.5 个身高，上限为 1。': (
        '下落峰值速度除以每秒 1.5 個身高，上限為 1。',
        'Peak descent speed divided by 1.5 body heights per second, capped at 1.'),
    '该次观察距当前帧的时间除以 1.2 秒。越接近现在，数值越小。': (
        '該次觀察距目前影格的時間除以 1.2 秒。越接近現在，數值越小。',
        'Time since the observation divided by 1.2 seconds. Smaller means more recent.'),
    '1 表示该列有姿态，0 表示缺失。缺失列整列填零，灰格不代表静止。': (
        '1 表示該欄有姿態，0 表示缺失。缺失欄整欄填零，灰格不代表靜止。',
        '1 means a pose was seen. A gray column is missing and filled with zeros. It does not mean stillness.'),
    '颜色与连线': (
        '顏色與連線',
        'Colors and links'),
    '同一行内，颜色越亮表示数值幅度越大。青色为正，橙色为负。连线汇总这一行对下一层的贡献。': (
        '同一行內，顏色越亮表示數值幅度越大。青色為正，橙色為負。連線匯總這一行對下一層的貢獻。',
        'Brighter cells mean larger magnitudes. Teal is positive and orange is negative. Each input link combines the contributions of all eight cells in its row.'),
    'H1 到 H12 综合 64 个输入。ReLU 把负值置零。节点亮起表示有响应，每个节点都可能同时用到多个特征。': (
        'H1 到 H12 綜合 64 個輸入。ReLU 把負值設為零。節點亮起表示有反應，每個節點都可能同時用到多個特徵。',
        'Each of the 12 units combines 64 inputs. ReLU sets negative results to zero. A lit unit has a positive activation and can respond to several features at once.'),
    '最终判断': (
        '最終判斷',
        'Final decision'),
    'Sigmoid 将输出压到 0 至 1。1.000 是显示值，不代表 100% 确定。看下方两条判定路径，任一确认即可检出。': (
        'Sigmoid 將輸出限制在 0 至 1。1.000 是顯示值，不代表 100% 確定。看下方兩條判定路徑，任一確認即可檢出。',
        'Sigmoid maps the output to 0–1. A rounded 1.000 does not mean certainty. Either the pose rules or the landing check can confirm a fall.'),
}
