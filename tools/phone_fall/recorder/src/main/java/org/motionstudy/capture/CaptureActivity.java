package org.motionstudy.capture;

import android.app.Activity;
import android.content.Intent;
import android.graphics.drawable.GradientDrawable;
import android.hardware.*;
import android.media.AudioManager;
import android.media.ToneGenerator;
import android.net.Uri;
import android.os.*;
import android.text.InputFilter;
import android.text.InputType;
import android.view.*;
import android.view.inputmethod.InputMethodManager;
import android.widget.*;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.UUID;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

/** Foreground-only motion study. No access to calls, contacts or the production app. */
public final class CaptureActivity extends Activity implements SensorEventListener {
    private static final String[] TASKS = {"desk", "pocket", "ear", "liesit", "liestand", "sitstand", "still"};
    private static final int INK = 0xff0b1620, MINT = 0xff5ae5c4, LIGHT = 0xfff1f6fb, MUTED = 0xffbbccde;
    private static final int PREP = 10000, BASELINE = 4000, ACTION = 10000;
    private static final int EXPORT = 21;
    private enum State { READY, PREPARING, STILL, MOVING, CONFIRM }
    private State state = State.READY;
    private final Handler timer = new Handler(Looper.getMainLooper());
    private final StringBuilder csv = new StringBuilder();
    private SensorManager manager;
    private Sensor sensor;
    private ToneGenerator tone;
    private LinearLayout form;
    private EditText participant;
    private Spinner task;
    private TextView status, guide;
    private Button primary, cancel, export;
    private long deadline, startNs, originNs, cueMs;
    private int count;
    private String prefix;

    private int dp(int v) { return Math.round(getResources().getDisplayMetrics().density * v); }

    private void add(View v, int height) {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-1, height < 0 ? -2 : dp(height));
        params.topMargin = dp(9);
        form.addView(v, params);
    }

    private TextView label(int res, int size, int color) {
        TextView v = new TextView(this);
        if (res != 0) v.setText(res);
        v.setTextSize(size);
        v.setTextColor(color);
        add(v, -1);
        return v;
    }

    private Button button(int res, boolean bright, View.OnClickListener listener) {
        Button v = new Button(this);
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(bright ? MINT : 0xff233c50);
        bg.setCornerRadius(dp(15));
        v.setBackground(bg);
        v.setTextColor(bright ? INK : LIGHT);
        v.setTextSize(18);
        v.setAllCaps(false);
        if (res != 0) v.setText(res);
        v.setOnClickListener(listener);
        add(v, 56);
        return v;
    }

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        manager = getSystemService(SensorManager.class);
        sensor = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(INK);
        scroll.setFitsSystemWindows(true);
        form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        form.setPadding(dp(22), dp(12), dp(22), dp(30));
        scroll.addView(form);
        label(R.string.title, 30, LIGHT);
        label(R.string.about, 16, MUTED);
        TextView who = label(R.string.who, 16, MINT);
        participant = new EditText(this);
        participant.setId(View.generateViewId());
        who.setLabelFor(participant.getId());
        participant.setTextSize(20);
        participant.setSelectAllOnFocus(true);
        participant.setInputType(InputType.TYPE_CLASS_NUMBER);
        participant.setFilters(new InputFilter[]{new InputFilter.LengthFilter(4)});
        add(participant, 52);
        TextView choose = label(R.string.choose, 16, MINT);
        task = new Spinner(this);
        task.setId(View.generateViewId());
        choose.setLabelFor(task.getId());
        task.setAdapter(ArrayAdapter.createFromResource(this, R.array.activities,
                android.R.layout.simple_spinner_dropdown_item));
        add(task, 56);
        guide = label(R.string.guide, 17, LIGHT);
        status = label(0, 22, MINT);
        primary = button(R.string.start, true, v -> {
            if (state == State.CONFIRM) saveTrial();
            else if (state == State.READY) startTrial();
        });
        cancel = button(R.string.cancel, false, v -> reset(0));
        export = button(0, false, v -> startActivityForResult(
                new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("application/zip").putExtra(Intent.EXTRA_TITLE, "Motion.zip"), EXPORT));
        setContentView(scroll);
        getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
        reset(sensor == null ? R.string.unavailable : 0);
    }

    private File[] trials() {
        File[] files = getFilesDir().listFiles((dir, name) -> name.endsWith(".csv"));
        return files == null ? new File[0] : files;
    }

    private void reset(int message) {
        timer.removeCallbacksAndMessages(null);
        manager.unregisterListener(this);
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        state = State.READY;
        csv.setLength(0);
        status.setText(message == 0 ? "" : getString(message));
        status.setVisibility(message == 0 ? View.GONE : View.VISIBLE);
        guide.setVisibility(View.VISIBLE);
        task.setEnabled(true);
        participant.setEnabled(true);
        primary.setText(R.string.start);
        primary.setEnabled(sensor != null);
        primary.setVisibility(View.VISIBLE);
        cancel.setVisibility(View.GONE);
        int n = trials().length;
        export.setText(getString(R.string.export, n));
        export.setVisibility(n > 0 ? View.VISIBLE : View.GONE);
    }

    private void startTrial() {
        String code = participant.getText().toString();
        if (!code.matches("[1-9][0-9]{0,3}")) {
            participant.setError(getString(R.string.who));
            return;
        }
        getSystemService(InputMethodManager.class).hideSoftInputFromWindow(participant.getWindowToken(), 0);
        String model = Build.MODEL.replaceAll("[^A-Za-z0-9-]", "-");
        boolean emulator = Build.HARDWARE.contains("ranchu") || Build.HARDWARE.contains("goldfish")
                || Build.FINGERPRINT.startsWith("generic") || Build.MODEL.contains("sdk_gphone");
        prefix = (emulator ? "emulator" : "motion") + "_p" + code + "_" + model + "_"
                + TASKS[task.getSelectedItemPosition()] + "_";
        participant.setEnabled(false);
        task.setEnabled(false);
        primary.setVisibility(View.GONE);
        export.setVisibility(View.GONE);
        guide.setVisibility(View.GONE);
        status.setVisibility(View.VISIBLE);
        cancel.setText(R.string.cancel);
        cancel.setVisibility(View.VISIBLE);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        if (tone == null) {
            try { tone = new ToneGenerator(AudioManager.STREAM_MUSIC, 45); }
            catch (RuntimeException ignored) { /* Visual countdown is still available. */ }
        }
        count = 0;
        state = State.PREPARING;
        deadline = SystemClock.elapsedRealtime() + PREP;
        tick();
    }

    private void tick() {
        long now = SystemClock.elapsedRealtime();
        if (now >= deadline) {
            if (state == State.PREPARING) {
                state = State.STILL;
                startNs = SystemClock.elapsedRealtimeNanos();
                if (!manager.registerListener(this, sensor, 20000, 0)) {
                    reset(R.string.unavailable);
                    return;
                }
                deadline = now + BASELINE;
            } else if (state == State.STILL) {
                if (count == 0) { reset(R.string.fail); return; }
                state = State.MOVING;
                cueMs = now - originNs / 1000000;
                if (tone != null) tone.startTone(ToneGenerator.TONE_PROP_BEEP, 180);
                deadline = now + ACTION;
            } else if (state == State.MOVING) {
                manager.unregisterListener(this);
                if (tone != null) tone.startTone(ToneGenerator.TONE_PROP_BEEP2, 300);
                if (count < 150) { reset(R.string.fail); return; }
                state = State.CONFIRM;
                getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                status.setText(getString(R.string.confirm, count));
                primary.setText(R.string.keep);
                primary.setVisibility(View.VISIBLE);
                cancel.setText(R.string.discard);
                return;
            }
        }
        int res = state == State.PREPARING ? R.string.prep : state == State.STILL ? R.string.hold : R.string.go;
        status.setText(getString(res, (deadline - now + 999) / 1000));
        timer.postDelayed(this::tick, Math.min(250, deadline - now));
    }

    @Override public void onSensorChanged(SensorEvent e) {
        if ((state != State.STILL && state != State.MOVING) || e.timestamp < startNs) return;
        long callback = SystemClock.elapsedRealtime();
        if (count++ == 0) originNs = e.timestamp;
        csv.append(e.timestamp - originNs).append(',').append(callback - originNs / 1000000);
        for (int j = 0; j < 3; j++) csv.append(',').append(e.values[j]);
        csv.append('\n');
    }

    @Override public void onAccuracyChanged(Sensor s, int accuracy) {}

    private void saveTrial() {
        String name = prefix + cueMs + "_" + UUID.randomUUID() + ".csv";
        File target = new File(getFilesDir(), name);
        try {
            File tmp = new File(getFilesDir(), "pending.tmp");
            Files.write(tmp.toPath(), ("time_ns,callback_ms,ax,ay,az\n" + csv).getBytes(StandardCharsets.UTF_8));
            Files.move(tmp.toPath(), target.toPath());
            reset(R.string.saved);
            int n = 0;
            for (File f : trials()) if (f.getName().startsWith(prefix)) n++;
            status.setText(getString(R.string.saved, n));
        } catch (IOException e) {
            status.setText(R.string.error);
        }
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request != EXPORT || result != RESULT_OK || data == null || data.getData() == null) return;
        Uri uri = data.getData();
        File[] files = trials();
        export.setEnabled(false);
        new Thread(() -> {
            int resultText = R.string.done;
            try (OutputStream stream = getContentResolver().openOutputStream(uri, "w")) {
                if (stream == null) throw new IOException();
                try (ZipOutputStream zip = new ZipOutputStream(new BufferedOutputStream(stream))) {
                    for (File file : files) {
                        zip.putNextEntry(new ZipEntry(file.getName()));
                        Files.copy(file.toPath(), zip);
                        zip.closeEntry();
                    }
                }
            } catch (IOException | SecurityException e) { resultText = R.string.error; }
            final int message = resultText;
            runOnUiThread(() -> {
                export.setEnabled(true);
                if (state == State.READY) {
                    status.setVisibility(View.VISIBLE);
                    status.setText(message);
                }
            });
        }).start();
    }

    @Override protected void onPause() {
        if (state != State.READY && state != State.CONFIRM) reset(R.string.fail);
        super.onPause();
    }

    @Override protected void onDestroy() {
        if (tone != null) tone.release();
        super.onDestroy();
    }
}
