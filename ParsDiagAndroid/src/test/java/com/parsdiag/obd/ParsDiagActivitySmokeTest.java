package com.parsdiag.obd;

import android.widget.LinearLayout;

import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowInsetsCompat;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

import java.lang.reflect.Method;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Set;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class ParsDiagActivitySmokeTest {

    @Test
    public void launches() {
        ParsDiagActivity activity = Robolectric.buildActivity(ParsDiagActivity.class).setup().get();
        assertNotNull(activity);
        System.out.println("ACTIVITY_LAUNCHED_OK");
    }

    @Test
    public void insetsAreApplied() {
        ParsDiagActivity activity = Robolectric.buildActivity(ParsDiagActivity.class).setup().get();
        LinearLayout header = activity.findViewById(R.id.headerContainer);
        LinearLayout root = activity.findViewById(R.id.rootContainer);
        int baseTop = header.getPaddingTop();
        int baseNavBottom = activity.findViewById(R.id.bottomNav).getPaddingBottom();
        WindowInsetsCompat insets = new WindowInsetsCompat.Builder()
                .setInsets(WindowInsetsCompat.Type.systemBars(), Insets.of(0, 90, 0, 48))
                .build();
        ViewCompat.dispatchApplyWindowInsets(root, insets);
        assertEquals(baseTop + 90, header.getPaddingTop());
        assertEquals(baseNavBottom + 48, activity.findViewById(R.id.bottomNav).getPaddingBottom());
        assertEquals(48, activity.findViewById(R.id.contentFrame).getPaddingBottom());
        System.out.println("INSETS_OK");
    }

    @Test
    public void dashboardAndCodesViewsRender() throws Exception {
        ParsDiagActivity activity = Robolectric.buildActivity(ParsDiagActivity.class).setup().get();

        Set<Integer> supported = new HashSet<>(Arrays.asList(
                0x04, 0x05, 0x06, 0x07, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F,
                0x10, 0x11, 0x1F, 0x21, 0x23, 0x2E, 0x2F, 0x31, 0x33, 0x42,
                0x43, 0x45, 0x46, 0x5C, 0x5E));

        Method setupDashboard = ParsDiagActivity.class.getDeclaredMethod(
                "setupDashboard", String.class, Set.class);
        setupDashboard.setAccessible(true);
        setupDashboard.invoke(activity, "ISO 15765-4 CAN (11 بیت / 500k)", supported);

        Method updateValue = ParsDiagActivity.class.getDeclaredMethod(
                "updatePidValue", int.class, double.class);
        updateValue.setAccessible(true);
        int[] pids = {0x04, 0x05, 0x06, 0x07, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F,
                0x10, 0x11, 0x1F, 0x21, 0x23, 0x2E, 0x2F, 0x31, 0x33, 0x42,
                0x43, 0x45, 0x46, 0x5C, 0x5E, -1};
        for (int pid : pids) {
            updateValue.invoke(activity, pid, 42.5);
        }

        LinearLayout sections = activity.findViewById(R.id.dashboardSections);
        assertTrue("dashboard categories should be built", sections.getChildCount() >= 5);

        Method populateCodes = ParsDiagActivity.class.getDeclaredMethod("populateCodes", java.util.List.class);
        populateCodes.setAccessible(true);
        populateCodes.invoke(activity, Arrays.asList("P0171", "P0300", "P0420", "P0700", "C0035", "U0100", "B0001"));
        LinearLayout codes = activity.findViewById(R.id.codesContent);
        assertTrue("code cards should be built", codes.getChildCount() >= 7);

        populateCodes.invoke(activity, java.util.Collections.emptyList());
        assertTrue(codes.getChildCount() >= 1);

        Method error = ParsDiagActivity.class.getDeclaredMethod("showCodesError", String.class);
        error.setAccessible(true);
        error.invoke(activity, "ارتباط با ECU برقرار نشد.");
        assertTrue(codes.getChildCount() >= 1);
        System.out.println("DASHBOARD_AND_CODES_OK");
    }

    @Test
    public void newDashboardWidgetsAndReadinessRender() throws Exception {
        ParsDiagActivity activity = Robolectric.buildActivity(ParsDiagActivity.class).setup().get();

        Set<Integer> supported = new HashSet<>(Arrays.asList(
                0x04, 0x05, 0x0C, 0x0D, 0x13, 0x2D, 0x32, 0x3C));

        Method setupDashboard = ParsDiagActivity.class.getDeclaredMethod(
                "setupDashboard", String.class, Set.class);
        setupDashboard.setAccessible(true);
        setupDashboard.invoke(activity, "ISO 15765-4 CAN (11 بیت / 500k)", supported);

        Method updateValue = ParsDiagActivity.class.getDeclaredMethod(
                "updatePidValue", int.class, double.class);
        updateValue.setAccessible(true);
        updateValue.invoke(activity, 0x0C, 2500.0);
        updateValue.invoke(activity, 0x0D, 60.0);
        updateValue.invoke(activity, 0x05, 90.0);
        updateValue.invoke(activity, 0x3C, 420.0);

        assertNotNull(activity.findViewById(R.id.gaugeRpm));
        assertNotNull(activity.findViewById(R.id.gaugeSpeed));
        assertNotNull(activity.findViewById(R.id.sparkline));
        assertNotNull(activity.findViewById(R.id.milValue));
        assertNotNull(activity.findViewById(R.id.tripDistance));

        LinearLayout sections = activity.findViewById(R.id.dashboardSections);
        assertTrue("emission category should be built", sections.getChildCount() >= 4);

        Elm327Client.Readiness r = Elm327Client.parseReadiness("41 01 00 07 65 00");
        java.lang.reflect.Field f = ParsDiagActivity.class.getDeclaredField("lastReadiness");
        f.setAccessible(true);
        f.set(activity, r);
        Method render = ParsDiagActivity.class.getDeclaredMethod("renderReadinessCard");
        render.setAccessible(true);
        render.invoke(activity);

        LinearLayout codes = activity.findViewById(R.id.codesContent);
        assertTrue("readiness card should be added", codes.getChildCount() >= 1);

        Method extras = ParsDiagActivity.class.getDeclaredMethod(
                "appendExtraCodeSections", java.util.List.class, java.util.List.class);
        extras.setAccessible(true);
        extras.invoke(activity, Arrays.asList("P0300"), Arrays.asList("P0420"));
        assertTrue("pending/permanent sections should be added", codes.getChildCount() >= 3);
        System.out.println("NEW_DASHBOARD_WIDGETS_OK");
    }
}
