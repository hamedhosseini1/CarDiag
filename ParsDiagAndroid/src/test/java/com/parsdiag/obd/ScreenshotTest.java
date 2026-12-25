package com.parsdiag.obd;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.os.Looper;
import android.view.View;
import android.widget.LinearLayout;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.shadows.ShadowLooper;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

import java.io.File;
import java.io.FileOutputStream;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.TimeUnit;

/**
 * Renders real PNG screenshots of the ParsDiag screens with Robolectric's native
 * graphics runtime. Run with: ./gradlew :ParsDiagAndroid:testDebugUnitTest --tests "*ScreenshotTest*"
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "fa-rIR-w411dp-h891dp-xhdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class ScreenshotTest {

    private static File outDir() {
        File dir = new File("../screenshots");
        dir.mkdirs();
        return dir;
    }

    private static void save(View root, String name) throws Exception {
        int w = root.getWidth();
        int h = root.getHeight();
        if (w == 0 || h == 0) {
            w = 822;
            h = 1782;
            root.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY));
            root.layout(0, 0, w, h);
        }
        Bitmap bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(bmp);
        root.draw(c);
        File f = new File(outDir(), name);
        try (FileOutputStream fos = new FileOutputStream(f)) {
            bmp.compress(Bitmap.CompressFormat.PNG, 100, fos);
        }
        System.out.println("SCREENSHOT " + f.getAbsolutePath() + " " + w + "x" + h);
    }

    private static void setField(Object target, String name, Object value) throws Exception {
        Field f = target.getClass().getDeclaredField(name);
        f.setAccessible(true);
        f.set(target, value);
    }

    private static void idle(long ms) {
        ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS);
    }

    @Test
    public void renderAllScreens() throws Exception {
        ParsDiagActivity activity = Robolectric.buildActivity(ParsDiagActivity.class).setup().get();
        idle(1200);
        save(activity.getWindow().getDecorView(), "01_connect.png");

        Set<Integer> supported = new HashSet<>(Arrays.asList(
                0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10,
                0x11, 0x13, 0x14, 0x15, 0x1F, 0x21, 0x2F, 0x30, 0x31, 0x32,
                0x33, 0x3C, 0x42, 0x43, 0x45, 0x46, 0x5C, 0x5E));

        Method setupDashboard = ParsDiagActivity.class.getDeclaredMethod(
                "setupDashboard", String.class, Set.class);
        setupDashboard.setAccessible(true);
        setField(activity, "deviceName", "OBDII");
        setupDashboard.invoke(activity, "ISO 15765-4 CAN، ۱۱ بیت، ۵۰۰ کیلوبیت", supported);

        setField(activity, "connected", true);
        setField(activity, "vinReceived", true);
        ((android.widget.TextView) activity.findViewById(R.id.vinValue)).setText("KMHDU46D08U123456");
        Method updateUi = ParsDiagActivity.class.getDeclaredMethod("updateConnectUi");
        updateUi.setAccessible(true);
        updateUi.invoke(activity);

        Elm327Client.Readiness r = Elm327Client.parseReadiness("41 01 03 07 65 00");
        setField(activity, "lastReadiness", r);
        Method updateMil = ParsDiagActivity.class.getDeclaredMethod("updateMilValue");
        updateMil.setAccessible(true);
        updateMil.invoke(activity);

        Method updateValue = ParsDiagActivity.class.getDeclaredMethod(
                "updatePidValue", int.class, double.class);
        updateValue.setAccessible(true);

        updateValue.invoke(activity, 0x5E, 1.9);
        double[] rpms = {820, 845, 910, 980, 1050, 1120, 990, 880, 860, 900, 960, 1020, 1080, 1150, 1210, 1100, 950, 890, 870, 910};
        for (int i = 0; i < rpms.length; i++) {
            updateValue.invoke(activity, 0x0C, rpms[i]);
            updateValue.invoke(activity, 0x0D, 12 + i * 2.0);
            idle(120);
        }
        updateValue.invoke(activity, 0x05, 88.0);
        updateValue.invoke(activity, -1, 13.9);
        updateValue.invoke(activity, 0x04, 23.5);
        updateValue.invoke(activity, 0x0B, 34.0);
        updateValue.invoke(activity, 0x0F, 27.0);
        updateValue.invoke(activity, 0x10, 4.2);
        updateValue.invoke(activity, 0x11, 14.5);
        updateValue.invoke(activity, 0x0E, 12.5);
        updateValue.invoke(activity, 0x1F, 312.0);
        updateValue.invoke(activity, 0x2F, 62.0);
        updateValue.invoke(activity, 0x3C, 412.0);
        updateValue.invoke(activity, 0x42, 14.1);
        updateValue.invoke(activity, 0x30, 42.0);
        updateValue.invoke(activity, 0x06, -1.5);
        updateValue.invoke(activity, 0x07, 2.3);
        updateValue.invoke(activity, 0x13, 0.45);
        updateValue.invoke(activity, 0x14, 0.78);
        idle(1500);

        // Scroll to top of dashboard
        View dash = activity.findViewById(R.id.screenDashboard);
        if (dash instanceof android.widget.ScrollView) {
            ((android.widget.ScrollView) dash).scrollTo(0, 0);
        }
        idle(100);
        save(activity.getWindow().getDecorView(), "02_dashboard_top.png");

        // Scroll down to show info / trip / categories
        if (dash instanceof android.widget.ScrollView) {
            View content = activity.findViewById(R.id.dashboardContent);
            ((android.widget.ScrollView) dash).scrollTo(0, Math.min(content.getHeight() - dash.getHeight(), 900));
        }
        idle(100);
        save(activity.getWindow().getDecorView(), "03_dashboard_mid.png");

        if (dash instanceof android.widget.ScrollView) {
            View content = activity.findViewById(R.id.dashboardContent);
            ((android.widget.ScrollView) dash).scrollTo(0, content.getHeight());
        }
        idle(100);
        save(activity.getWindow().getDecorView(), "04_dashboard_bottom.png");

        // Codes tab: switch first (the tab may trigger an auto read that fails without a dongle),
        // then populate with sample data.
        com.google.android.material.bottomnavigation.BottomNavigationView nav =
                activity.findViewById(R.id.bottomNav);
        nav.setVisibility(View.VISIBLE);
        nav.setSelectedItemId(R.id.nav_codes);
        idle(500);

        Method populate = ParsDiagActivity.class.getDeclaredMethod("populateCodes", List.class);
        populate.setAccessible(true);
        populate.invoke(activity, Arrays.asList("P0171", "P0300", "P0420"));

        Method extras = ParsDiagActivity.class.getDeclaredMethod(
                "appendExtraCodeSections", List.class, List.class);
        extras.setAccessible(true);
        extras.invoke(activity, new ArrayList<String>(), Arrays.asList("P0420"));

        Method renderReadiness = ParsDiagActivity.class.getDeclaredMethod("renderReadinessCard");
        renderReadiness.setAccessible(true);
        renderReadiness.invoke(activity);

        Elm327Client.FreezeFrame frame = new Elm327Client.FreezeFrame();
        frame.dtc = "P0300";
        frame.values.put(0x0C, 1726.0);
        frame.values.put(0x0D, 64.0);
        frame.values.put(0x05, 91.0);
        frame.values.put(0x04, 68.0);
        frame.values.put(0x0B, 52.0);
        frame.values.put(0x11, 24.0);
        Method appendFrame = ParsDiagActivity.class.getDeclaredMethod(
                "appendFreezeFrameCard", Elm327Client.FreezeFrame.class);
        appendFrame.setAccessible(true);
        appendFrame.invoke(activity, frame);

        idle(300);
        save(activity.getWindow().getDecorView(), "05_codes_top.png");

        View codes = activity.findViewById(R.id.screenCodes);
        if (codes instanceof LinearLayout) {
            // screenCodes is a LinearLayout; scroll the inner ScrollView
        }
        View codesScroll = activity.findViewById(R.id.codesContent);
        if (codesScroll != null && codesScroll.getParent() instanceof android.widget.ScrollView) {
            ((android.widget.ScrollView) codesScroll.getParent()).scrollTo(0, 1100);
        }
        idle(100);
        save(activity.getWindow().getDecorView(), "06_codes_bottom.png");
    }
}
