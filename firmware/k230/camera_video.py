"""CanMV v1.8 adapter for the manually launched, local-only camera experiment."""
import os
import time
import uctypes
import image

from media.display import Display
from media.media import MediaManager, VIDEO_ENCODE_MOD_ID, VENC_DEV_ID
from media.sensor import CAM_CHN_ID_0, CAM_CHN_ID_1, CAM_CHN_ID_2, Sensor
from media.vencoder import Encoder, ChnAttrStr, StreamData
from media.mp4format import (K_MP4_CODEC_ID_H264, K_MP4_CONFIG_MUXER, K_MP4_STREAM_VIDEO,
                             k_mp4_config_s, k_mp4_frame_data_s, k_mp4_track_info_s,
                             k_u64_ptr, kd_mp4_create, kd_mp4_create_track, kd_mp4_destroy,
                             kd_mp4_destroy_tracks, kd_mp4_write_frame)

from event_video import EventVideo


class ClipFile:
    folder = '/data/tapcall'
    width, height, bitrate = 640, 480, 320

    def __init__(self):
        self.handle = self.track = self.partial = None
        self.frame = k_mp4_frame_data_s()
        self.frame.codec_id = K_MP4_CODEC_ID_H264

    def check_space(self):
        space = os.statvfs('/data')
        if space[0]*space[4] < 32000000:
            raise OSError('Not enough recording space')

    def begin(self):
        self.check_space()
        if 'tapcall' not in os.listdir('/data'):
            os.mkdir(self.folder)
        files = os.listdir(self.folder)
        # No clock required. Skip earlier clips and interrupted writes.
        n = 1
        for name in files:
            number = name.split('-')[0]
            if number.isdigit() and len(number) <= 8:
                n = max(n, int(number) + 1)
        if n > 99999999:
            raise OSError('No free clip number')
        self.base = self.folder + '/%05d-' % n
        cfg = k_mp4_config_s()
        cfg.config_type = K_MP4_CONFIG_MUXER
        self.partial = self.base + 'video.part'
        cfg.muxer_config.file_name[:] = self.partial.encode()
        # The regular muxer rewrites the file at close, stalling detection.
        cfg.muxer_config.fmp4_flag = True
        ptr = k_u64_ptr()
        if kd_mp4_create(ptr, cfg):
            raise OSError('Cannot open clip')
        self.handle = ptr.value
        video = k_mp4_track_info_s()
        video.track_type = K_MP4_STREAM_VIDEO
        video.time_scale = 1000
        video.video_info.width = self.width
        video.video_info.height = self.height
        video.video_info.codec_id = K_MP4_CODEC_ID_H264
        if kd_mp4_create_track(self.handle, ptr, video):
            raise OSError('Cannot create video track')
        self.track = ptr.value
        self.bytes = self.count = 0

    def write(self, stamp, data):
        self.frame.data = uctypes.addressof(data)
        self.frame.data_length = len(data)
        self.frame.time_stamp = stamp
        if kd_mp4_write_frame(self.handle, self.track, self.frame):
            raise OSError('Cannot write frame')
        self.bytes += len(data)
        self.count += 1
        self.duration = stamp

    def _close(self):
        handle, track = self.handle, self.track
        self.handle = self.track = None
        if handle is not None:
            try:
                if track is not None and kd_mp4_destroy_tracks(handle):
                    raise OSError('Cannot close video track')
            finally:
                if kd_mp4_destroy(handle):
                    raise OSError('Cannot close clip')

    def finish(self, kind):
        self._close()
        length = os.stat(self.partial)[6]
        if length < self.bytes * 9 // 10:
            raise OSError('Short write')
        dest = self.base + kind + '.mp4'
        os.rename(self.partial, dest)
        self.partial = None
        self.published = (dest.split('/')[-1], length, self.duration//1000)
        print('Saved', dest, 'bytes frames ms', length, self.count, self.duration//1000)

    def abort(self):
        try:
            self._close()
        finally:
            if self.partial:
                os.remove(self.partial)
                self.partial = None


class CameraVideo:
    def __init__(self, pre, post, suspects, test_at):
        self.video = EventVideo(ClipFile(), pre, post, suspects)
        self.test_at = test_at
        self.test_mode = bool(test_at)
        self.link = self.header = None
        self.encoder = Encoder()
        self.stream = StreamData()
        self.started = self.created = self.error = False
        self.since = self.max_ms = 0
        self.thumbnail = None
        self.next_preview = self.next_report = 0

    def create(self, pl):
        # The bundled PipeLine.create forces hardware IDE writeback even
        # when passed to_ide=False. Set up its LCD and pose channels directly.
        pl.sensor = sensor = Sensor(fps=30)
        sensor.reset()
        sensor.set_framesize(width=640, height=480, chn=CAM_CHN_ID_0)
        sensor.set_pixformat(Sensor.YUV420SP, chn=CAM_CHN_ID_0)
        sensor.set_framesize(width=640, height=480, chn=CAM_CHN_ID_2)
        sensor.set_pixformat(Sensor.RGBP888, chn=CAM_CHN_ID_2)
        pl.osd_img = image.Image(640, 480, image.ARGB8888)
        Display.bind_layer(**sensor.bind_info(x=0, y=0, chn=CAM_CHN_ID_0),
                           layer=Display.LAYER_VIDEO1)
        Display.init(Display.ST7701, width=640, height=480, osd_num=1, to_ide=False)
        pl.display_size = [Display.width(), Display.height()]
        try:
            writer = self.video.writer
            writer.check_space()
            width, height = writer.width, writer.height
            sensor.set_framesize(width=width, height=height, chn=CAM_CHN_ID_1, alignment=12)
            sensor.set_pixformat(Sensor.YUV420SP, chn=CAM_CHN_ID_1)
            # In v1.8 the encoder rate alone does not decimate the input.
            sensor._set_chn_fps(chn=CAM_CHN_ID_1, fps=15)
            enc = self.encoder
            enc.SetOutBufs(0, 8, width, height)
            src = sensor.bind_info(chn=CAM_CHN_ID_1)['src']
            self.link = MediaManager.link(src, (VIDEO_ENCODE_MOD_ID, VENC_DEV_ID, 0))
            attr = ChnAttrStr(enc.PAYLOAD_TYPE_H264, enc.H264_PROFILE_MAIN, width, height,
                              bit_rate=writer.bitrate, gopLen=15, src_frame_rate=15, dst_frame_rate=15)
            enc.Create(0, attr)
            self.created = True
            enc.Start(0)
            self.started = True
        except Exception as exc:
            self.fail(exc)
        MediaManager.init()

    def progress(self, t, frame, count, status, state):
        if t >= self.next_report:
            self.next_report = t + 3000
            print(state, 'detection frames', count, 'video frames', self.video.frames)
        if self.next_preview is not None and t >= self.next_preview:
            self.next_preview = t + 200
            self.preview(frame, status, state)

    def preview(self, frame, status, state):
        # Software JPEG from a smaller copy. Never modify the model input,
        # the LCD overlay or the full-size video sent to the SD card.
        if self.next_preview is None:
            return
        try:
            if frame is None:
                small = image.Image(320, 240, image.RGB565)
                small.clear()
            else:
                if self.thumbnail is None:
                    self.thumbnail = image.Image(320, 240, image.RGB888)
                pixels = self.thumbnail.to_numpy_ref()
                for c in range(3):
                    pixels[:, :, c] = frame[c, ::2, ::2]
                small = self.thumbnail.to_rgb565()
            small.draw_rectangle(0, 0, 320, 42, color=(16, 24, 32), fill=True)
            small.draw_string_advanced(5, 1, 16, status, color=(255, 255, 255))
            small.draw_string_advanced(5, 21, 16, state, color=(120, 255, 210))
            small.compressed_for_ide(quality=55)
        except Exception as exc:
            self.next_preview = self.thumbnail = None
            print('IDE preview unavailable', exc)

    def _poll(self):
        enc, stream = self.encoder, self.stream
        for _ in range(5):
            if enc.GetStream(0, stream, timeout=0) != 0:
                return
            try:
                if self.error:
                    # Drain and release the channel after a storage error.
                    # Stopping it here can stall inference for several frames.
                    continue
                for i in range(stream.pack_cnt):
                    # The encoder owns these pointers only until ReleaseStream.
                    data = uctypes.bytes_at(stream.data[i], stream.data_size[i])
                    category = stream.stream_type[i]
                    if category == enc.STREAM_TYPE_HEADER:
                        self.header = data
                        continue
                    key = category == enc.STREAM_TYPE_I
                    if key:
                        if not self.header:
                            continue
                        data = self.header + data
                    self.video.append(stream.pts[i], data, key)
            finally:
                enc.ReleaseStream(0, stream)

    def update(self, t, confirmed, suspect):
        if not self.started:
            return 'VIDEO OFF'
        start = time.ticks_ms()
        try:
            frames = self.video.frames
            self._poll()
            if self.error:
                return 'VIDEO OFF'
            if frames != self.video.frames:
                self.since = t
            elif t - self.since > 1000:
                raise OSError('Encoder stopped')
        except Exception as exc:
            self.fail(exc)
            return 'VIDEO OFF'
        try:
            test = self.test_at and t >= self.test_at * 1000
            if test:
                self.test_at = 0
            self.video.signal(confirmed, suspect, test)
            for _ in range(8):
                if not self.video.step() or time.ticks_diff(time.ticks_ms(), start) >= 5:
                    break
            self.max_ms = max(self.max_ms, time.ticks_diff(time.ticks_ms(), start))
            if self.video.kind:
                return 'REC ' + self.video.kind
            return 'BUFFER  saved %d' % self.video.saved
        except Exception as exc:
            self.error = True
            print('Saving disabled', exc)
            try:
                self.video.close()
            except Exception as cleanup:
                print('Video cleanup', cleanup)
            return 'VIDEO OFF'

    def fail(self, exc):
        self.error = True
        print('Video disabled', exc)
        self.close()

    def close(self):
        for op, args in ((self.video.close, ()), (self.link.destroy if self.link else None, ()),
                         (self.encoder.Stop if self.started else None, (0,)),
                         (self.encoder.Destroy if self.created else None, (0,))):
            if op:
                try:
                    op(*args)
                except Exception as exc:
                    print('Video cleanup', exc)
        self.started = self.created = False
        self.link = self.header = None

    def end_window(self):
        v = self.video
        try:
            v.end_window()
        except Exception as exc:
            self.fail(exc)
        print('Video frames peak_bytes max_gap_us max_work_ms saved error',
              v.frames, v.peak, v.gap, self.max_ms, v.saved, self.error)
