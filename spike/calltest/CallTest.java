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

    // The volume to give back, kept on disk: adb dropping ends this program before it can restore.
    private static final java.io.File SAVED = new java.io.File("/data/local/tmp/airoid-call-volume");

    // The caller is heard on the Mac alone. No mute reaches the realme's call speaker without root, so:
    // off the loudspeaker, lowest volume (0 is raised to 1), and the mute Google's dialer uses for phones
    // where that one works.
    private static int silence(AudioManager audio) throws InterruptedException {
        for (AudioDeviceInfo device : audio.getAvailableCommunicationDevices())
            if (device.getType() == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE) {
                System.err.println("to the earpiece: " + audio.setCommunicationDevice(device));
                Thread.sleep(500); // each output has its own volume: read it after the switch
            }
        int volume = audio.getStreamVolume(AudioManager.STREAM_VOICE_CALL);
        try {
            if (volume <= 1 && SAVED.exists()) volume = Integer.parseInt(new String(java.nio.file.Files.readAllBytes(SAVED.toPath())));
            else java.nio.file.Files.write(SAVED.toPath(), Integer.toString(volume).getBytes());
        } catch (Exception e) { System.err.println("keeping the call volume: " + e); }
        audio.setStreamVolume(AudioManager.STREAM_VOICE_CALL, 0, 0);
        audio.setParameters("device_mute=true;direction=rx");
        return volume;
    }

    private static void restore(AudioManager audio, int volume) {
        audio.setParameters("device_mute=false;direction=rx");
        audio.setStreamVolume(AudioManager.STREAM_VOICE_CALL, volume, 0);
        audio.clearCommunicationDevice();
        SAVED.delete();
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
        int volume = 0;
        try {
            if (live) volume = silence(audio);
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
                int peak = 0, reads = 0;
                heard = System.nanoTime();
                for (int total = 0; live || total < RATE * 2 * SECONDS; ) {
                    if (live && (audio.getMode() != AudioManager.MODE_IN_CALL || System.nanoTime() - heard > 5_000_000_000L)) break;
                    // The phone's mic comes back on when a dialled call is picked up, and the caller then
                    // hears themselves. So mute again about twice a second, not once at the start.
                    if (live && reads++ % 25 == 0) {
                        if (!audio.isMicrophoneMute()) System.err.println("phone mic was on again: muting");
                        audio.setMicrophoneMute(true);
                    }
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
            if (live) restore(audio, volume);
        }
        System.exit(0);
    }
}
