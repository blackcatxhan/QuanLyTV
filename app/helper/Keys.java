import android.os.Looper;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.InputEvent;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import android.view.MotionEvent;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.lang.reflect.Method;

/**
 * Presses keys and taps for as long as the connection that started it is open. Before Android 11 the TV's own
 * `input` starts a new Java program for each press, which takes a small TV most of a second.
 *
 * Reads "key DPAD_UP" or "tap 960 540", one per line, and answers each with "ok" or "no". Run by app_process;
 * nothing is installed.
 */
public class Keys {
    private static final int WAIT_UNTIL_HANDLED = 2; // as `input` does

    private static Object manager;
    private static Method inject;

    public static void main(String[] args) throws Exception {
        Looper.prepareMainLooper();
        Class<?> type = Class.forName("android.hardware.input.InputManager");
        manager = type.getMethod("getInstance").invoke(null);
        inject = type.getMethod("injectInputEvent", InputEvent.class, int.class);
        BufferedReader in = new BufferedReader(new InputStreamReader(System.in, "UTF-8"));
        say("ready");
        for (String line = in.readLine(); line != null; line = in.readLine()) {
            boolean done = false;
            try {
                String[] words = line.trim().split(" ");
                done = words[0].equals("tap")
                        ? tap(Float.parseFloat(words[1]), Float.parseFloat(words[2]))
                        : words[0].equals("key") && key(KeyEvent.keyCodeFromString("KEYCODE_" + words[1]));
            } catch (Exception ignored) {
                // answered with "no"
            }
            say(done ? "ok" : "no");
        }
        System.exit(0);
    }

    private static void say(String word) {
        System.out.println(word);
        System.out.flush();
    }

    private static boolean key(int code) throws Exception {
        if (code == KeyEvent.KEYCODE_UNKNOWN) return false;
        long now = SystemClock.uptimeMillis();
        return send(key(now, KeyEvent.ACTION_DOWN, code)) & send(key(now, KeyEvent.ACTION_UP, code));
    }

    private static KeyEvent key(long now, int action, int code) {
        return new KeyEvent(now, now, action, code, 0, 0, KeyCharacterMap.VIRTUAL_KEYBOARD, 0, 0,
                InputDevice.SOURCE_KEYBOARD);
    }

    private static boolean tap(float x, float y) throws Exception {
        long now = SystemClock.uptimeMillis();
        return send(touch(now, MotionEvent.ACTION_DOWN, x, y, 1)) & send(touch(now, MotionEvent.ACTION_UP, x, y, 0));
    }

    private static MotionEvent touch(long now, int action, float x, float y, float pressure) {
        MotionEvent event = MotionEvent.obtain(now, now, action, x, y, pressure, 1, 0, 1, 1, 0, 0);
        event.setSource(InputDevice.SOURCE_TOUCHSCREEN);
        return event;
    }

    private static boolean send(InputEvent event) throws Exception {
        return (Boolean) inject.invoke(manager, event, WAIT_UNTIL_HANDLED);
    }
}
