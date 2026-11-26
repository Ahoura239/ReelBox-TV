package org.reelbox.reelbox;

import android.app.Dialog;
import android.content.Context;
import android.content.ContextWrapper;
import android.content.pm.ActivityInfo;
import android.media.AudioManager;
import android.os.Bundle;
import android.os.Looper;
import android.view.KeyEvent;
import android.view.View;
import android.widget.SeekBar;
import android.widget.TextView;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import org.robolectric.annotation.LooperMode;
import org.robolectric.annotation.Implements;
import org.robolectric.annotation.Implementation;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.util.ReflectionHelpers;
import org.videolan.libvlc.MediaPlayer;
import static org.junit.Assert.*;

/** Real activity wiring, native Dialog/SeekBar and AudioManager/Window state.
 * Only VLC JNI/XML use the lifecycle fixture seams; no decoding/device claim. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 28, manifest = Config.NONE, qualifiers = "w360dp-h780dp-mdpi", shadows = {
    NativePlayerLifecycleAndroidTest.Decoder.class, NativePlayerLifecycleAndroidTest.VideoLayout.class,
    NativePlayerLevelsAndroidTest.DeviceAudio.class, NativePlayerLevelsAndroidTest.StopEngine.class
}, instrumentedPackages = {"org.videolan.libvlc"})
@LooperMode(LooperMode.Mode.PAUSED)
@GraphicsMode(GraphicsMode.Mode.LEGACY)
public class NativePlayerLevelsAndroidTest {
    @Test public void tvCenterActsOnceOnPlayAndRevealsHiddenChromeWithoutClickThrough() throws Exception {
        try (Session s = new Session(true)) {
            View play = s.overlay.findViewWithTag("player-play");
            View chrome = s.overlay.findViewWithTag("player-controls");
            assertSame("TV initially focuses Play", play, s.overlay.findFocus());
            press(s.activity, KeyEvent.KEYCODE_DPAD_CENTER);
            assertFalse(s.player.isPlaying());
            press(s.activity, KeyEvent.KEYCODE_DPAD_CENTER);
            assertTrue(s.player.isPlaying());
            Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(3));
            assertEquals(View.GONE, chrome.getVisibility());
            s.decoder.calls.clear();
            press(s.activity, KeyEvent.KEYCODE_DPAD_CENTER);
            assertEquals(View.VISIBLE, chrome.getVisibility());
            assertSame(play, s.overlay.findFocus());
            assertFalse(s.player.isPlaying());
            assertEquals(1, java.util.Collections.frequency(s.decoder.calls, "pause"));
            assertFalse(s.decoder.calls.contains("play"));
        }
    }

    private static void press(VlcPlayerActivity activity, int code) {
        activity.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN, code));
        activity.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_UP, code));
        idle();
    }

    @Test public void tvMediaKeysSeekAndSetPlaybackWithoutActingOnTheFocusedButton() throws Exception {
        try (Session s = new Session(true)) {
            assertTrue(s.overlay.findViewWithTag("player-settings").requestFocus());
            press(s.activity, KeyEvent.KEYCODE_MEDIA_PAUSE);
            press(s.activity, KeyEvent.KEYCODE_MEDIA_PAUSE);
            assertFalse(s.player.isPlaying());
            assertEquals(1, java.util.Collections.frequency(s.decoder.calls, "pause"));
            press(s.activity, KeyEvent.KEYCODE_MEDIA_PLAY);
            press(s.activity, KeyEvent.KEYCODE_MEDIA_PLAY);
            assertTrue(s.player.isPlaying());
            assertEquals(1, java.util.Collections.frequency(s.decoder.calls, "play"));
            press(s.activity, KeyEvent.KEYCODE_MEDIA_FAST_FORWARD);
            assertEquals(40_000L, s.player.getTime());
            press(s.activity, KeyEvent.KEYCODE_MEDIA_REWIND);
            assertEquals(30_000L, s.player.getTime());
            assertNull(get(s.activity, "dialog"));
        }
    }

    @Test public void tvSettingsOwnsRemoteFocusAndBackReturnsToTheOpeningControl() throws Exception {
        try (Session s = new Session(true)) {
            View settings = s.overlay.findViewWithTag("player-settings");
            assertTrue(settings.requestFocus());
            press(s.activity, KeyEvent.KEYCODE_DPAD_CENTER);
            Dialog sheet = (Dialog) get(s.activity, "dialog");
            assertNotNull(sheet);
            assertTrue(sheet.isShowing());
            assertEquals("Audio track", sheet.getCurrentFocus().getContentDescription());
            assertTrue(sheet.getCurrentFocus().getForeground().isStateful());
            press(s.activity, KeyEvent.KEYCODE_MEDIA_PAUSE);
            assertTrue("Modal must not send keys to the covered player", s.player.isPlaying());
            sheet.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_BACK));
            sheet.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_BACK));
            idle();
            assertNull(get(s.activity, "dialog"));
            assertSame(settings, s.overlay.findFocus());
        }
    }

    @Test public void tvDirectionalFocusReachesVisibleControlsAndSeekBarOwnsHorizontalKeys() throws Exception {
        try (Session s = new Session(true)) {
            assertNull(s.overlay.findViewWithTag("player-lock"));
            assertNull(s.overlay.findViewWithTag("player-pip"));
            View play = s.overlay.findViewWithTag("player-play");
            assertTrue(play.getForeground().isStateful());
            assertEquals("player-rewind", moveFocus(s, KeyEvent.KEYCODE_DPAD_LEFT, View.FOCUS_LEFT).getTag());
            assertSame(play, moveFocus(s, KeyEvent.KEYCODE_DPAD_RIGHT, View.FOCUS_RIGHT));
            assertEquals("player-forward", moveFocus(s, KeyEvent.KEYCODE_DPAD_RIGHT, View.FOCUS_RIGHT).getTag());
            assertEquals("player-seek", moveFocus(s, KeyEvent.KEYCODE_DPAD_DOWN, View.FOCUS_DOWN).getTag());
            s.decoder.calls.clear();
            press(s.activity, KeyEvent.KEYCODE_DPAD_RIGHT);
            assertEquals(36_000L, s.player.getTime()); // 5% of a 120-second timeline, not a 10-second jump.
            assertEquals(1, java.util.Collections.frequency(s.decoder.calls, "seek"));
            assertEquals("player-brightness", moveFocus(s, KeyEvent.KEYCODE_DPAD_DOWN, View.FOCUS_DOWN).getTag());
            assertEquals("player-volume", moveFocus(s, KeyEvent.KEYCODE_DPAD_RIGHT, View.FOCUS_RIGHT).getTag());
            assertEquals("player-settings", moveFocus(s, KeyEvent.KEYCODE_DPAD_RIGHT, View.FOCUS_RIGHT).getTag());

            Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(3));
            press(s.activity, KeyEvent.KEYCODE_DPAD_RIGHT);
            assertEquals(46_000L, s.player.getTime());
            assertSame(play, s.overlay.findFocus());
        }
    }

    private static View moveFocus(Session s, int code, int direction) {
        // Activity.dispatchKeyEvent is below ViewRootImpl, which runs directional
        // focus search after an unhandled DOWN. Exercise the same framework search.
        if (!s.activity.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN, code))) {
            View previous = s.overlay.findFocus();
            View next = previous.focusSearch(direction);
            if (next != null) next.requestFocus(direction);
        }
        s.activity.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_UP, code));
        return s.overlay.findFocus();
    }

    @Test public void tvErrorMovesFocusToRetryAndDoesNotInterceptBack() throws Exception {
        try (Session s = new Session(true)) {
            s.overlay.findViewWithTag("player-settings").requestFocus();
            set(s.activity, "error", true);
            call(s.activity, "render");
            assertEquals("player-retry", s.overlay.findFocus().getTag());
            press(s.activity, KeyEvent.KEYCODE_MEDIA_PAUSE);
            assertTrue("Recovery UI must not trigger transport commands", s.player.isPlaying());
            // This fixture lays out the window without a ViewRoot dispatcher;
            // an untracked BACK UP must pass through to Android unchanged.
            assertFalse(s.activity.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_BACK)));
            s.activity.onBackPressed();
            assertTrue(s.activity.isFinishing());
        }
    }

    @Test public void phoneDoesNotUseTvRemoteRoutingOrHidePhoneControls() throws Exception {
        try (Session s = new Session()) {
            assertNotNull(s.overlay.findViewWithTag("player-lock"));
            assertNotNull(s.overlay.findViewWithTag("player-pip"));
            press(s.activity, KeyEvent.KEYCODE_MEDIA_PAUSE);
            assertTrue(s.player.isPlaying());
        }
    }

    @Test public void tvVolumeArrowChangesOneRealStreamStepOnACoarseDevice() throws Exception {
        try (Session s = new Session(true)) {
            Shadows.shadowOf(s.audio).setStreamMaxVolume(7);
            assertTrue(s.overlay.findViewWithTag("player-volume").requestFocus());
            press(s.activity, KeyEvent.KEYCODE_DPAD_CENTER);
            Dialog sheet = (Dialog) get(s.activity, "dialog");
            assertNotNull(sheet);
            SeekBar bar = slider(sheet);
            assertSame(bar, sheet.getCurrentFocus());
            assertTrue(bar.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_DPAD_RIGHT)));
            assertEquals(5, s.audio.getStreamVolume(AudioManager.STREAM_MUSIC));
            assertEquals(71, bar.getProgress());
        }
    }

    @Test public void importedPortraitPreferenceIsIgnoredOnlyOnTv() throws Exception {
        Context context = org.robolectric.RuntimeEnvironment.getApplication();
        NativePlayerLaunch launch = NativePlayerLaunch.Companion.from(Map.of(
            "url", "https://example.invalid/video.mp4", "orientation", "portrait"), List.of());
        for (boolean tv : new boolean[] {true, false}) {
            var controller = Robolectric.buildActivity(VlcPlayerActivity.class,
                VlcPlayerActivity.Companion.intent(context, launch, "portrait-preference"));
            VlcPlayerActivity activity = controller.get();
            if (tv) useTvPackage(activity);
            activity.setTheme(android.R.style.Theme_Material_NoActionBar);
            controller.create();
            try {
                assertEquals(tv ? ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                    : ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT, activity.getRequestedOrientation());
            } finally {
                controller.destroy();
                releaseSurfaces((View) get(activity, "root"));
                idle();
            }
        }
    }

    private static void useTvPackage(VlcPlayerActivity activity) {
        // Simulate the TV app ID without a separate packaged build.
        ReflectionHelpers.setField(activity, "mBase", new ContextWrapper(activity.getBaseContext()) {
            @Override public String getPackageName() { return "org.reelbox.tv"; }
        });
    }

    @Test public void verticalSwipesLeaveLevelsUnchangedAndManualControlsWork() throws Exception {
        try (Session s = new Session()) {
            s.overlay.measure(View.MeasureSpec.makeMeasureSpec(360, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(780, View.MeasureSpec.EXACTLY));
            s.overlay.layout(0, 0, 360, 780);
            DeviceAudio device = Shadow.extract(s.audio);
            int originalVolume = s.audio.getStreamVolume(AudioManager.STREAM_MUSIC);
            int writes = device.writes;
            float originalBrightness = s.activity.getWindow().getAttributes().screenBrightness;
            for (float x : new float[] {60f, 300f}) {
                long down = android.os.SystemClock.uptimeMillis();
                int[] actions = {android.view.MotionEvent.ACTION_DOWN, android.view.MotionEvent.ACTION_MOVE, android.view.MotionEvent.ACTION_UP};
                float[] ys = {320f, 120f, 120f};
                for (int i = 0; i < actions.length; i++) {
                    android.view.MotionEvent event = android.view.MotionEvent.obtain(down,
                        android.os.SystemClock.uptimeMillis(), actions[i], x, ys[i], 0);
                    try { s.overlay.dispatchTouchEvent(event); } finally { event.recycle(); }
                    assertEquals("Vertical swipes must not adjust window brightness", originalBrightness,
                        s.activity.getWindow().getAttributes().screenBrightness, 0f);
                    assertEquals("Vertical swipes must not adjust media volume", originalVolume,
                        s.audio.getStreamVolume(AudioManager.STREAM_MUSIC));
                    assertEquals("Vertical swipes must not write volume", writes, device.writes);
                }
            }
            Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(350));
            assertEquals(View.GONE, ((View) get(s.overlay, "feedback")).getVisibility());
            Dialog brightness = s.open("player-brightness");
            userProgress(slider(brightness), 40);
            assertEquals(.4f, s.activity.getWindow().getAttributes().screenBrightness, .0001f);
            brightness.dismiss(); idle();
            Dialog volume = s.open("player-volume");
            userProgress(slider(volume), 80);
            assertEquals(Math.round(.8f * s.audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)),
                s.audio.getStreamVolume(AudioManager.STREAM_MUSIC));
        }
    }
    @Implements(value = org.videolan.libvlc.LibVLC.class, callThroughByDefault = true)
    public static class StopEngine {
        @Implementation protected static void loadLibraries() {}
        @Implementation protected void nativeNew(String[] options, String home) {
            throw new IllegalStateException("Host fixture intentionally stops at JNI decoder boundary");
        }
    }
    @Implements(AudioManager.class)
    public static class DeviceAudio extends org.robolectric.shadows.ShadowAudioManager {
        boolean fixed;
        boolean denied, ignored;
        int writes;
        @Implementation protected boolean isVolumeFixed() { return fixed; }
        @Implementation @Override protected void setStreamVolume(int stream, int index, int flags) {
            writes++;
            if (denied) throw new SecurityException("Host fixture: immutable device policy");
            if (!ignored) super.setStreamVolume(stream, index, flags);
        }
    }
    private static Object get(Object target, String name) throws Exception {
        Field f = target.getClass().getDeclaredField(name); f.setAccessible(true); return f.get(target);
    }
    private static void set(Object target, String name, Object value) throws Exception {
        Field f = target.getClass().getDeclaredField(name); f.setAccessible(true); f.set(target, value);
    }
    private static void call(VlcPlayerActivity activity, String name) throws Exception {
        Method m = VlcPlayerActivity.class.getDeclaredMethod(name); m.setAccessible(true); m.invoke(activity);
    }
    private static void idle() { Shadows.shadowOf(Looper.getMainLooper()).idle(); }
    private static final class Session implements AutoCloseable {
        final VlcPlayerActivity activity = Robolectric.buildActivity(VlcPlayerActivity.class).get();
        final AudioManager audio = (AudioManager) activity.getSystemService(Context.AUDIO_SERVICE);
        final MediaPlayer player = Shadow.newInstanceOf(MediaPlayer.class);
        final NativePlayerLifecycleAndroidTest.Decoder decoder = Shadow.extract(player);
        final PlayerOverlayView overlay;
        Session() throws Exception { this(false); }
        Session(boolean tv) throws Exception {
            if (tv) useTvPackage(activity);
            activity.setTheme(android.R.style.Theme_Material_NoActionBar);
            audio.setStreamVolume(AudioManager.STREAM_MUSIC, 4, 0);
            set(activity, "launch", NativePlayerLaunch.Companion.from(Map.of(
                "url", "https://example.invalid/video.mp4", "title", "Levels fixture"), List.of()));
            set(activity, "audio", audio);
            set(activity, "started", true); set(activity, "foreground", true);
            call(activity, "buildUi");
            overlay = (PlayerOverlayView) get(activity, "overlay");
            set(activity, "player", player); set(activity, "hasFocus", true);
            if (tv) {
                set(activity, "positionMs", 30_000L); decoder.time = 30_000L;
                set(activity, "durationMs", 120_000L);
                set(activity, "focusRequest", new android.media.AudioFocusRequest.Builder(
                    AudioManager.AUDIOFOCUS_GAIN).build());
            }
            overlay.render(new PlayerOverlayState("Levels", 30000L, 120000L, true, false, false, true, 1f, false));
            if (tv) {
                View decor = activity.getWindow().getDecorView();
                decor.measure(View.MeasureSpec.makeMeasureSpec(960, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(540, View.MeasureSpec.EXACTLY));
                decor.layout(0, 0, 960, 540);
            }
        }
        Dialog open(String tag) throws Exception {
            View button = overlay.findViewWithTag(tag); assertNotNull("Missing footer button " + tag, button);
            button.performClick();
            Dialog result = (Dialog) get(activity, "dialog");
            assertNotNull("Footer must open a native slider dialog", result); assertTrue(result.isShowing());
            return result;
        }
        @Override public void close() throws Exception {
            set(activity, "player", null); activity.finish();
            releaseSurfaces((View) get(activity, "root"));
            ((ExecutorService) get(activity, "teardown")).shutdownNow(); idle();
            NativePlayerRequests.INSTANCE.getResults().dispose();
        }
    }
    private static void releaseSurfaces(View view) {
        if (view instanceof android.view.SurfaceView) ((android.view.SurfaceView) view).getHolder().getSurface().release();
        if (view instanceof android.view.ViewGroup) {
            android.view.ViewGroup group = (android.view.ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) releaseSurfaces(group.getChildAt(i));
        }
    }
    private static SeekBar slider(Dialog d) {
        SeekBar bar = d.getWindow().getDecorView().findViewWithTag("player-level-slider");
        assertNotNull("Real native SeekBar required", bar); return bar;
    }
    private static String value(Dialog d) {
        TextView label = d.getWindow().getDecorView().findViewWithTag("player-level-value");
        assertNotNull(label); return label.getText().toString();
    }
    private static void userProgress(SeekBar bar, int progress) {
        Bundle args = new Bundle(); args.putFloat(android.view.accessibility.AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE, progress);
        assertTrue("Real accessibility SeekBar callback", bar.performAccessibilityAction(
            android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_PROGRESS.getId(), args));
    }
    private static PlayerControlsState controls(Session s) throws Exception { return (PlayerControlsState) get(s.overlay, "controls"); }

    @Test public void brightnessReadsSystemFallbackUpdatesBothWindowsAndRestoresSentinel() throws Exception {
        try (Session s = new Session()) {
            android.provider.Settings.System.putInt(s.activity.getContentResolver(), android.provider.Settings.System.SCREEN_BRIGHTNESS, 153);
            assertEquals(-1f, s.activity.getWindow().getAttributes().screenBrightness, 0f);
            Dialog d = s.open("player-brightness"); SeekBar bar = slider(d);
            assertEquals(60, bar.getProgress()); assertEquals("60%", value(d));
            assertEquals("Dialog starts with player window policy", -1f, d.getWindow().getAttributes().screenBrightness, 0f);
            userProgress(bar, 72);
            assertEquals(.72f, s.activity.getWindow().getAttributes().screenBrightness, .0001f);
            assertEquals("Foremost dialog window must brighten too", .72f, d.getWindow().getAttributes().screenBrightness, .0001f);
            assertEquals("72%", value(d));
            assertEquals(153, android.provider.Settings.System.getInt(s.activity.getContentResolver(), android.provider.Settings.System.SCREEN_BRIGHTNESS));
            Dialog volume = s.open("player-volume");
            assertEquals(.72f, volume.getWindow().getAttributes().screenBrightness, .0001f);
            Dialog settings = s.open("player-settings");
            assertEquals(.72f, settings.getWindow().getAttributes().screenBrightness, .0001f);
            s.activity.finish();
            assertEquals("Restore follow-system sentinel immediately on exit", -1f, s.activity.getWindow().getAttributes().screenBrightness, 0f);
            assertEquals(153, android.provider.Settings.System.getInt(s.activity.getContentResolver(), android.provider.Settings.System.SCREEN_BRIGHTNESS));
        }
    }

    @Test public void interruptedSlidersDismissAndRejectStaleEvents() throws Exception {
        for (String interruption : List.of("pause", "stop", "pip", "lock", "release", "finish", "destroy")) {
            for (String tag : List.of("player-volume", "player-brightness")) {
                try (Session s = new Session()) {
                    Dialog d = s.open(tag); SeekBar bar = slider(d);
                    userProgress(bar, 60);
                    int volume = s.audio.getStreamVolume(AudioManager.STREAM_MUSIC);
                    float brightness = s.activity.getWindow().getAttributes().screenBrightness;
                    if (interruption.equals("pause")) call(s.activity, "onPause");
                    if (interruption.equals("stop")) call(s.activity, "onStop");
                    if (interruption.equals("pip")) {
                        org.robolectric.util.ReflectionHelpers.setField(Shadows.shadowOf(s.activity), "isInPictureInPictureMode", true);
                        s.activity.onPictureInPictureModeChanged(true, new android.content.res.Configuration());
                    }
                    if (interruption.equals("lock")) s.overlay.findViewWithTag("player-lock").performClick();
                    if (interruption.equals("release")) s.overlay.release();
                    if (interruption.equals("finish")) s.activity.finish();
                    if (interruption.equals("destroy")) call(s.activity, "onDestroy");
                    if (!interruption.equals("release")) assertFalse(interruption + " must dismiss the sheet", d.isShowing());
                    float expectedBrightness = (interruption.equals("finish") || interruption.equals("destroy")) ? -1f : brightness;
                    userProgress(bar, 20);
                    assertEquals(interruption + " stale stream write", volume, s.audio.getStreamVolume(AudioManager.STREAM_MUSIC));
                    assertEquals(interruption + " stale brightness write", expectedBrightness, s.activity.getWindow().getAttributes().screenBrightness, 0f);
                    if (interruption.equals("lock")) s.overlay.findViewWithTag("player-unlock").performClick();
                    if (interruption.equals("pause") || interruption.equals("stop") || interruption.equals("lock")) {
                        set(s.activity, "started", true); set(s.activity, "foreground", true); s.overlay.setForeground(true);
                        Dialog fresh = s.open(tag);
                        assertNotSame(d, fresh); userProgress(bar, 30);
                        assertEquals("Cancelled sheet cannot rearm after recovery", volume, s.audio.getStreamVolume(AudioManager.STREAM_MUSIC));
                        assertEquals(brightness, s.activity.getWindow().getAttributes().screenBrightness, 0f);
                        idle(); assertNull("Old dismissal must not drop replacement timer hold", controls(s).getDeadlineMs());
                    }
                }
            }
        }
    }

    @Test public void fixedAndZeroRangeVolumeRemainReadableButDisabled() throws Exception {
        try (Session s = new Session()) {
            DeviceAudio device = Shadow.extract(s.audio); device.fixed = true;
            Dialog fixed = s.open("player-volume");
            assertFalse("Fixed-volume devices have no adjustable music stream", slider(fixed).isEnabled());
            assertEquals("27%", value(fixed));
            device.fixed = false; device.setStreamMaxVolume(0);
            Dialog zero = s.open("player-volume");
            assertFalse(slider(zero).isEnabled()); assertEquals("0%", value(zero));
        }
    }

    @Test public void deniedAndIgnoredVolumeWritesReadBackWithoutCrashing() throws Exception {
        try (Session s = new Session()) {
            DeviceAudio device = Shadow.extract(s.audio);
            Dialog d = s.open("player-volume"); SeekBar bar = slider(d);
            device.denied = true; userProgress(bar, 80);
            assertEquals(4, s.audio.getStreamVolume(AudioManager.STREAM_MUSIC));
            assertEquals("27%", value(d)); assertEquals(27, bar.getProgress());
            device.denied = false; device.ignored = true; userProgress(bar, 80);
            assertEquals("Read-only streams must not display an imaginary requested value", "27%", value(d));
        }
    }

    @Test public void realRecreationPreservesChoiceRestoresOriginalAndNeverWritesStartupVolume() throws Exception {
        Context context = org.robolectric.RuntimeEnvironment.getApplication();
        NativePlayerLaunch launch = NativePlayerLaunch.Companion.from(Map.of("url", "https://example.invalid/video.mp4"), List.of());
        android.content.Intent intent = VlcPlayerActivity.Companion.intent(context, launch, "brightness-recreation");
        var old = Robolectric.buildActivity(VlcPlayerActivity.class, intent);
        old.get().setTheme(android.R.style.Theme_Material_NoActionBar);
        old.get().getWindow().setAttributes(brightness(old.get(), .34f));
        DeviceAudio audio = Shadow.extract(old.get().getSystemService(Context.AUDIO_SERVICE));
        int writes = audio.writes;
        old.create().start().resume();
        set(old.get(), "error", false); call(old.get(), "render");
        PlayerOverlayView overlay = (PlayerOverlayView) get(old.get(), "overlay");
        overlay.findViewWithTag("player-brightness").performClick();
        Dialog sheet = (Dialog) get(old.get(), "dialog");
        assertEquals("Explicit window brightness wins over system fallback", 34, slider(sheet).getProgress());
        userProgress(slider(sheet), 81);
        Bundle saved = new Bundle(); old.saveInstanceState(saved);
        old.pause().stop().destroy();
        releaseSurfaces((View) get(old.get(), "root"));
        assertFalse(sheet.isShowing());
        assertEquals(.34f, old.get().getWindow().getAttributes().screenBrightness, 0f);
        var recreated = Robolectric.buildActivity(VlcPlayerActivity.class, intent);
        recreated.get().setTheme(android.R.style.Theme_Material_NoActionBar);
        try {
            recreated.create(saved).start().resume();
            assertEquals("Activity recreation retains the user's local brightness choice", .81f,
                recreated.get().getWindow().getAttributes().screenBrightness, .0001f);
            assertEquals("Neither fresh nor recreated launch writes device music volume", writes, audio.writes);
        } finally {
            recreated.pause().stop().destroy();
            releaseSurfaces((View) get(recreated.get(), "root"));
        }
        assertEquals("Recreated disposal restores original, not the chosen override", .34f,
            recreated.get().getWindow().getAttributes().screenBrightness, 0f);
    }
    private static android.view.WindowManager.LayoutParams brightness(VlcPlayerActivity a, float value) {
        android.view.WindowManager.LayoutParams attrs = a.getWindow().getAttributes(); attrs.screenBrightness = value; return attrs;
    }

    @Test public void nativeTouchKeyboardAndCancellationKeepLiveWindowValue() throws Exception {
        try (Session s = new Session()) {
            Dialog d = s.open("player-brightness"); SeekBar bar = slider(d);
            bar.measure(View.MeasureSpec.makeMeasureSpec(300, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(48, View.MeasureSpec.EXACTLY));
            bar.layout(0, 0, 300, 48);
            touch(bar, android.view.MotionEvent.ACTION_DOWN, 80);
            touch(bar, android.view.MotionEvent.ACTION_MOVE, 240);
            assertTrue("A real native thumb drag must be tracking", bar.isPressed());
            assertEquals("Brightness changes live, before finger UP", bar.getProgress() / 100f,
                s.activity.getWindow().getAttributes().screenBrightness, .0001f);
            float live = s.activity.getWindow().getAttributes().screenBrightness;
            touch(bar, android.view.MotionEvent.ACTION_CANCEL, 240);
            assertFalse(bar.isPressed());
            assertEquals("Canceling a live adjustment does not mutate global/system state or roll it back", live,
                s.activity.getWindow().getAttributes().screenBrightness, 0f);
            bar.requestFocus();
            assertTrue(bar.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_DPAD_LEFT)));
            assertEquals(bar.getProgress() / 100f, s.activity.getWindow().getAttributes().screenBrightness, .0001f);
            userProgress(bar, 0); assertEquals(0f, s.activity.getWindow().getAttributes().screenBrightness, 0f);
            userProgress(bar, 100); assertEquals(1f, s.activity.getWindow().getAttributes().screenBrightness, 0f);
            d.cancel(); userProgress(bar, 20);
            assertEquals("Back/outside cancellation invalidates callbacks synchronously", 1f,
                s.activity.getWindow().getAttributes().screenBrightness, 0f);
        }
    }
    private static void touch(SeekBar bar, int action, float x) {
        long now = android.os.SystemClock.uptimeMillis();
        android.view.MotionEvent event = android.view.MotionEvent.obtain(now, now, action, x, 24, 0);
        try { assertTrue(bar.dispatchTouchEvent(event)); } finally { event.recycle(); }
    }

    @Test public void lateOldActivityDisposalCannotRestoreOverANewPlayerWindow() throws Exception {
        try (Session old = new Session(); Session fresh = new Session()) {
            userProgress(slider(old.open("player-brightness")), 20);
            userProgress(slider(fresh.open("player-brightness")), 90);
            call(old.activity, "onDestroy");
            assertEquals(-1f, old.activity.getWindow().getAttributes().screenBrightness, 0f);
            assertEquals(.9f, fresh.activity.getWindow().getAttributes().screenBrightness, .0001f);
        }
    }

    @Test public void volumeUsesRealStreamStepsReadbackAndNeverDecoderGain() throws Exception {
        try (Session s = new Session()) {
            Shadows.shadowOf(s.audio).setStreamMaxVolume(15);
            s.audio.setStreamVolume(AudioManager.STREAM_MUSIC, 4, 0);
            Dialog d = s.open("player-volume"); SeekBar bar = slider(d);
            assertEquals("Opening must not write an arbitrary startup volume", 4, s.audio.getStreamVolume(AudioManager.STREAM_MUSIC));
            assertEquals(27, bar.getProgress()); assertEquals("27%", value(d));
            s.decoder.calls.clear(); userProgress(bar, 51);
            assertEquals(8, s.audio.getStreamVolume(AudioManager.STREAM_MUSIC));
            assertEquals("Read back quantized Android volume", 53, bar.getProgress()); assertEquals("53%", value(d));
            assertTrue("System slider must not touch LibVLC focus/unity gain", s.decoder.calls.isEmpty());
            assertNull(controls(s).getDeadlineMs());
            Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(4500));
            assertTrue(controls(s).getChromeVisible());
            d.dismiss(); idle(); assertNotNull(controls(s).getDeadlineMs());
            userProgress(bar, 10); assertEquals("Dismissed callbacks cannot write", 8, s.audio.getStreamVolume(AudioManager.STREAM_MUSIC));
        }
    }
}
