import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.drawable.Drawable;
import android.os.Looper;
import android.util.Base64;

import java.io.ByteArrayOutputStream;

/**
 * Prints the real name, version and icon of each package named on the command line. Run on the TV by
 * app_process; nothing is installed and it exits when done.
 */
public class Info {
    public static void main(String[] args) throws Exception {
        Looper.prepareMainLooper();
        Class<?> threadClass = Class.forName("android.app.ActivityThread");
        Object thread = threadClass.getMethod("systemMain").invoke(null);
        Context context = (Context) threadClass.getMethod("getSystemContext").invoke(thread);
        PackageManager pm = context.getPackageManager();
        for (String name : args) {
            try {
                ApplicationInfo app = pm.getApplicationInfo(name, 0);
                String version = pm.getPackageInfo(name, 0).versionName;
                Drawable icon = pm.getApplicationIcon(app);
                Bitmap bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888);
                icon.setBounds(0, 0, 96, 96);
                icon.draw(new Canvas(bitmap));
                ByteArrayOutputStream png = new ByteArrayOutputStream();
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, png);
                System.out.println("CYT\t" + name
                        + "\t" + encode(String.valueOf(pm.getApplicationLabel(app)).getBytes("UTF-8"))
                        + "\t" + encode(String.valueOf(version).getBytes("UTF-8"))
                        + "\t" + encode(png.toByteArray()));
            } catch (Throwable ignored) {
                // A package that cannot be read keeps the name guessed on the PC.
            }
        }
        System.exit(0);
    }

    private static String encode(byte[] data) {
        return Base64.encodeToString(data, Base64.NO_WRAP);
    }
}
