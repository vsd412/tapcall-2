"""Generate a local, manually launched recording test. No UART or networking."""
import argparse
import inspect
from pathlib import Path

from build_focus import live_window, source, write
from event_video import EventVideo
from video_review import Engine


def recording(home, target, pre=10, post=10, suspects=False, seconds=180, test_at=0, load=False,
              phone=False):
    EventVideo(None, pre, post)
    if not 1 <= seconds <= 300 or test_at < 0 or (test_at and test_at + post + 1 > seconds):
        raise ValueError('Allow time to finish the test clip within 300 seconds')
    mode = 'load' if load else 'rescue'
    root = Path(__file__).parent
    code = source(target.parent, Engine(home).params)
    camera = (root/'k230_fall_stand.py').read_text()
    code += '\n' + camera[camera.index('def draw(osd,'):camera.index('def main(')]
    code += '\n' + inspect.getsource(live_window)
    code += '\n' + inspect.getsource(EventVideo)
    code += '\n' + (root/'camera_video.py').read_text().replace('from event_video import EventVideo\n', '')
    init = 'CameraVideo(PRE_SECONDS, POST_SECONDS, SAVE_SUSPECTS, TEST_AT_SECONDS)'
    if phone:
        if test_at or load:
            raise ValueError('Phone mode cannot inject a test or load event')
        code += '\n' + (root/'phone_video.py').read_text()
        init = 'PhoneVideo(TC_SESSION, TC_PRE, TC_SUSPECTS, TC_TRIAL)'
    code = ("""# Local recording test. UART OFF. No audio. No automatic startup.
PRE_SECONDS = %d
POST_SECONDS = %d
SAVE_SUSPECTS = %r
TEST_AT_SECONDS = %d
""" % (pre, post, suspects, test_at)) + code + """
print('Local camera recording UART OFF')
pl = PipeLine(rgb888p_size=[640,480], display_size=[640,480], display_mode='lcd')
app = None
recorder = %s
try:
    recorder.create(pl)
    app = PoseApp()
    app.configure()
    pl.sensor.run()
    summary = live_window(pl, app, %r, %s, recorder)
    time.sleep_ms(400)
finally:
    recorder.close()
    if app:
        app.deinit()
    pl.destroy()
    gc.collect()
    nn.shrink_memory_pool()
print('Camera test finished', summary)
""" % (init, mode, '28 if TC_TRIAL else %d' % seconds if phone else str(seconds))
    write(target, code)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=Path)
    parser.add_argument('target', type=Path)
    parser.add_argument('--pre', type=int, default=10)
    parser.add_argument('--post', type=int, default=10)
    parser.add_argument('--suspects', action='store_true')
    parser.add_argument('--seconds', type=int, default=180)
    parser.add_argument('--test-at', type=int, default=0,
                        help='Inject one test event at this second. Zero disables it.')
    parser.add_argument('--load', action='store_true', help='Force two pose passes per frame')
    parser.add_argument('--phone', action='store_true', help='USB phone session only, no test trigger')
    recording(**vars(parser.parse_args()))
