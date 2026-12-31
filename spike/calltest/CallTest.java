// SPDX-License-Identifier: GPL-3.0-or-later
// Throwaway spike. The audio calls follow AndroMac's CallLine.java,
// Copyright (C) 2026 Anıl Metin and AndroMac contributors, https://github.com/anilmetin0/AndroMac
// (GPL-3.0-or-later, additional section 7 terms in its NOTICE). Modified and cut down for Airoid.
//
// Runs on the phone as the adb shell user. stdin: 16 kHz 16-bit mono PCM to say to the caller.
// stdout: the same format, what the caller says, for 10 seconds.
// With the argument `live` both run until the call ends or the Mac stops sending for 5 seconds.

import android.content.AttributionSource;
import android.content.Context;
import android.content.ContextWrapper;
import android.media.AudioAttributes;
import android.media.AudioDeviceInfo;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.AudioTrack;
import android.media.MediaRecorder;
import android.os.Build;
import android.os.Looper;
import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.lang.reflect.Method;

public class CallTest {
    private static final int RATE = 16000, SECONDS = 10;

    private static volatile long heard; // when the Mac last sent sound
    private static volatile int dropped; // bytes of late sound thrown away

    private static class Shell extends ContextWrapper {
        Shell(Context c) { super(c); }
        @Override public String getPackageName() { return "com.android.shell"; }
        @Override public String getOpPackageName() { return "com.android.shell"; }
        @Override public Context getApplicationContext() { return this; }
        @Override public AttributionSource getAttributionSource() {
            return new AttributionSource.Builder(2000).setPackageName("com.android.shell").build();
        }
    }

    private static void call(Object on, String name, Class<?> type, Object value) throws Exception {
        Method method = on.getClass().getDeclaredMethod(name, type);
        method.setAccessible(true);
        method.invoke(on, value);
    }

    private static AudioFormat format(int channel) {
        return new AudioFormat.Builder().setSampleRate(RATE).setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(channel).build();
    }

    private static AudioTrack toCaller(Context context, AudioDeviceInfo line, int first) {
        for (int way = first; way < 3; way++) {
            try {
                AudioAttributes.Builder about = new AudioAttributes.Builder().setContentType(AudioAttributes.CONTENT_TYPE_SPEECH);
                if (way < 2) call(about, "setSystemUsage", int.class, 17); // USAGE_CALL_ASSISTANT
                else about.setUsage(AudioAttributes.USAGE_MEDIA);
                AudioTrack.Builder builder = new AudioTrack.Builder().setAudioAttributes(about.build()).setAudioFormat(format(AudioFormat.CHANNEL_OUT_MONO));
                if (Build.VERSION.SDK_INT >= 34) builder.setContext(context);
                if (way == 0) call(builder, "setCallRedirectionMode", int.class, 1);
                AudioTrack track = builder.build();
                if (way > 0 && (line == null || !track.setPreferredDevice(line))) { track.release(); throw new Exception("no call line"); }
                track.setBufferSizeInFrames(RATE / 10); // 100 ms, or live talk lags
                track.play();
                System.err.println("speaking to caller: way " + way + " accepted");
                return track;
            } catch (Exception e) {
                System.err.println("speaking to caller: way " + way + " refused: " + (e.getCause() != null ? e.getCause() : e));
            }
        }
        return null;
    }

    private static AudioRecord fromCaller(Context context) throws Exception {
        AudioAttributes.Builder about = new AudioAttributes.Builder();
        call(about, "setInternalCapturePreset", int.class, MediaRecorder.AudioSource.VOICE_DOWNLINK);
        AudioRecord.Builder builder = new AudioRecord.Builder().setAudioFormat(format(AudioFormat.CHANNEL_IN_MONO));
        call(builder, "setContext", Context.class, context);
        call(builder, "setAudioAttributes", AudioAttributes.class, about.build());
        return builder.build();
    }

    // The caller is heard on the Mac alone, as AndroMac does it. Muting can be refused: then as low as it goes.
    private static void silence(AudioManager audio) {
        audio.adjustStreamVolume(AudioManager.STREAM_VOICE_CALL, AudioManager.ADJUST_MUTE, 0);
        if (!audio.isStreamMute(AudioManager.STREAM_VOICE_CALL))
            audio.setStreamVolume(AudioManager.STREAM_VOICE_CALL, audio.getStreamMinVolume(AudioManager.STREAM_VOICE_CALL), 0);
    }

    // Which of these silences this phone's own earpiece is found by ear: see run.sh quiet.
    private static void quiet(AudioManager audio, int way, boolean on) throws Exception {
        int call = AudioManager.STREAM_VOICE_CALL;
        if (way == 1) {
            if (on) audio.setStreamVolume(call, 0, 0);
        } else if (way == 2) {
            // Below AudioManager: tell the audio policy that the earpiece is at volume 0.
            for (Method method : Class.forName("android.media.AudioSystem").getDeclaredMethods()) {
                if (!method.getName().equals("setStreamVolumeIndexAS")) continue;
                Class<?>[] types = method.getParameterTypes();
                Object[] values = new Object[types.length];
                for (int i = 0; i < types.length; i++) values[i] = types[i] == boolean.class ? on : 0;
                values[0] = call;
                if (types.length > 2) {
                    values[1] = on ? 0 : audio.getStreamVolume(call);
                    values[types.length - 1] = AudioDeviceInfo.TYPE_BUILTIN_EARPIECE; // the policy's earpiece is also 1
                }
                System.err.println("  answered " + method.invoke(null, values));
                return;
            }
            throw new Exception("not on this phone");
        } else if (way == 3) {
            Method mute = AudioManager.class.getDeclaredMethod("setMasterMute", boolean.class, int.class);
            mute.setAccessible(true);
            mute.invoke(audio, on, 0);
        } else {
            audio.setParameters("SET_SPEECH_DL_MUTE=" + (on ? 1 : 0)); // a guess at MediaTek's name for it
        }
    }

    private static void tryQuiet(Context context, AudioManager audio) throws Exception {
        String[] names = {"normal, nothing changed", "volume zero", "policy volume zero", "master mute", "driver setting"};
        AudioRecord record = fromCaller(context);
        record.startRecording();
        int volume = audio.getStreamVolume(AudioManager.STREAM_VOICE_CALL);
        byte[] sound = new byte[640];
        for (int way = 0; way < names.length; way++) {
            System.err.println("WAY " + way + " (" + names[way] + "): listen to the PHONE now");
            try {
                if (way > 0) quiet(audio, way, true);
                int peak = 0;
                for (int total = 0; total < RATE * 2 * 7; ) {
                    int read = record.read(sound, 0, sound.length);
                    if (read <= 0) break;
                    for (int i = 0; i + 1 < read; i += 2) peak = Math.max(peak, Math.abs((short) (sound[i] & 255 | sound[i + 1] << 8)));
                    total += read;
                }
                System.err.println("  the Mac would still hear: " + (peak > 500 ? "yes" : "NO") + " (" + peak + ")");
            } catch (Exception e) {
                System.err.println("  refused: " + (e.getCause() != null ? e.getCause() : e));
            } finally {
                try { if (way > 0) quiet(audio, way, false); } catch (Exception e) { System.err.println("  undo: " + e); }
                audio.setStreamVolume(AudioManager.STREAM_VOICE_CALL, volume, 0);
            }
            Thread.sleep(1500);
        }
    }

    public static void main(String[] args) throws Exception {
        boolean live = args.length > 0 && args[0].equals("live");
        Looper.prepareMainLooper();
        Class<?> app = Class.forName("android.app.ActivityThread");
        Context context = new Shell((Context) app.getMethod("getSystemContext").invoke(app.getMethod("systemMain").invoke(null)));
        AudioManager audio = (AudioManager) context.getSystemService(Context.AUDIO_SERVICE);
        System.err.println(Build.MANUFACTURER + " " + Build.MODEL + ", Android API " + Build.VERSION.SDK_INT);
        // The app starts this the moment the call is answered, a little before the line is up.
        for (int i = 0; i < 30 && audio.getMode() != AudioManager.MODE_IN_CALL; i++) Thread.sleep(100);
        if (audio.getMode() != AudioManager.MODE_IN_CALL) {
            System.err.println("no phone call is active (audio mode " + audio.getMode() + ")");
            System.exit(3);
        }

        if (args.length > 0 && args[0].equals("quiet")) {
            tryQuiet(context, audio);
            System.exit(0);
        }

        AudioDeviceInfo line = null;
        for (AudioDeviceInfo device : audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS))
            if (device.getType() == AudioDeviceInfo.TYPE_TELEPHONY) line = device;

        // `way0`..`way2` starts at that method. Default 1: the realme accepts 0 but sends no sound.
        AudioTrack track = toCaller(context, line, args.length > 0 && args[0].startsWith("way") ? args[0].charAt(3) - '0' : 1);
        AudioRecord record = null;
        try {
            record = fromCaller(context);
            record.startRecording();
        } catch (Exception e) {
            System.err.println("hearing caller: refused: " + (e.getCause() != null ? e.getCause() : e));
        }

        boolean wasMuted = audio.isMicrophoneMute();
        audio.setMicrophoneMute(true); // so the caller only hears what the Mac sends
        int volume = audio.getStreamVolume(AudioManager.STREAM_VOICE_CALL);
        try {
            if (live) silence(audio);
            Thread speaking = null;
            if (track != null) {
                speaking = new Thread(() -> {
                    try {
                        if (!live) Thread.sleep(2000);
                        byte[] sound = new byte[640];
                        // readNBytes keeps samples whole, so dropping a block cannot turn the rest into noise.
                        for (int n; (n = System.in.readNBytes(sound, 0, sound.length)) > 0; ) {
                            heard = System.nanoTime();
                            // As AndroMac does: more than 200 ms waiting is lag that would stay, so drop it.
                            if (live && System.in.available() > RATE * 2 / 5) { dropped += n; continue; }
                            track.write(sound, 0, n);
                        }
                        System.err.println("speaking to caller: sentence sent");
                    } catch (Exception e) { System.err.println("speaking to caller: " + e); }
                });
                speaking.setDaemon(true);
                speaking.start();
            }
            if (record != null) {
                FileOutputStream out = new FileOutputStream(FileDescriptor.out);
                byte[] sound = new byte[640];
                int peak = 0;
                heard = System.nanoTime();
                for (int total = 0; live || total < RATE * 2 * SECONDS; ) {
                    if (live && (audio.getMode() != AudioManager.MODE_IN_CALL || System.nanoTime() - heard > 5_000_000_000L)) break;
                    int read = record.read(sound, 0, sound.length);
                    if (read <= 0) { System.err.println("hearing caller: read error " + read); break; }
                    for (int i = 0; i + 1 < read; i += 2)
                        peak = Math.max(peak, Math.abs((short) (sound[i] & 255 | sound[i + 1] << 8)));
                    out.write(sound, 0, read);
                    total += read;
                }
                System.err.println("hearing caller: loudest sample " + peak + " of 32767" + (peak == 0 ? " (pure silence: blocked)" : ""));
            }
            if (live) System.err.println("speaking to caller: dropped " + dropped / (RATE * 2 / 1000) + " ms of late sound");
            if (speaking != null && !live) speaking.join(8000);
        } finally {
            audio.setMicrophoneMute(wasMuted);
            if (live) {
                audio.adjustStreamVolume(AudioManager.STREAM_VOICE_CALL, AudioManager.ADJUST_UNMUTE, 0);
                audio.setStreamVolume(AudioManager.STREAM_VOICE_CALL, volume, 0);
            }
        }
        System.exit(0);
    }
}
