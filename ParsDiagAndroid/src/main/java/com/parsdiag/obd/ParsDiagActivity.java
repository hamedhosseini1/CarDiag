package com.parsdiag.obd;

import android.Manifest;
import android.animation.ValueAnimator;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.content.BroadcastReceiver;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.Settings;
import android.text.TextUtils;
import android.util.Log;
import android.view.Gravity;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.view.animation.DecelerateInterpolator;
import android.widget.ImageButton;
import android.widget.ImageView;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import androidx.activity.EdgeToEdge;
import androidx.activity.SystemBarStyle;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.annotation.NonNull;
import androidx.appcompat.app.AppCompatActivity;
import androidx.core.app.ActivityCompat;
import androidx.core.content.ContextCompat;
import androidx.core.content.res.ResourcesCompat;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.preference.PreferenceManager;

import com.parsdiag.common.UTF8Bundle;
import com.google.android.material.bottomnavigation.BottomNavigationView;
import com.google.android.material.button.MaterialButton;
import com.google.android.material.card.MaterialCardView;
import com.google.android.material.chip.Chip;
import com.google.android.material.chip.ChipGroup;
import com.google.android.material.dialog.MaterialAlertDialogBuilder;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.MissingResourceException;
import java.util.ResourceBundle;
import java.util.Set;

/**
 * ParsDiag main screen: simple, RTL, Persian-first OBD-II workflow.
 * 1) Connect to the ELM327 Bluetooth dongle
 * 2) Automatically read supported ECU parameters and show them in categories
 * 3) Read stored fault codes and clear them from the ECU
 */
public class ParsDiagActivity extends AppCompatActivity {

    private static final String TAG = "ParsDiag";
    private static final int REQ_BT_PERMISSIONS = 7001;
    private static final int WARN_NONE = 0;
    private static final int WARN_PERMISSION = 1;
    private static final int WARN_ENABLE_BT = 2;
    private static final int TAB_DASHBOARD = 0;
    private static final int TAB_CODES = 1;
    private static final String KEY_LAST_MAC = "cd_last_mac";
    private static final String KEY_LAST_NAME = "cd_last_name";
    private static final String KEY_APP_LANGUAGE = "app_language";

    // ---------------------------------------------------------------- views
    private LinearLayout rootContainer;
    private FrameLayout contentFrame;
    private LinearLayout headerContainer;
    private int baseHeaderTopPadding = 0;
    private int baseNavBottomPadding = 0;
    private ScrollView screenConnect;
    private ScrollView screenDashboard;
    private LinearLayout screenCodes;
    private LinearLayout dashboardSections;
    private LinearLayout codesContent;
    private LinearLayout deviceListContainer;
    private LinearLayout loadingOverlay;
    private LinearLayout btOffCard;
    private LinearLayout codesStatusRow;
    private BottomNavigationView bottomNav;
    private MaterialButton btnConnectPick, btnScan, btnReadCodes, btnClearCodes, btnWarnAction, btnCancelConnect, btnBluetoothSettings, btnDiagnostics;
    private ImageButton btnDisconnect, btnSettings, btnRefresh, btnReadCodesIcon;
    private TextView statusText, headerSubtitle, loadingTitle, loadingSubtitle;
    private TextView deviceHint, connectError, btWarnText, codesStatusText;
    private TextView heroCoolant, heroBattery;
    private TextView protoValue, vinValue, pidCountValue, deviceNameValue, milValue;
    private TextView tripDistance, tripTime, tripAvgSpeed, tripFuel;
    private GaugeView gaugeRpm, gaugeSpeed;
    private SparklineView sparkline;
    private ChipGroup chartChips;
    private Chip chipRpm, chipSpeed, chipCoolant, chipLoad;
    private View statusDot;

    // ---------------------------------------------------------------- state
    private Elm327Client client;
    private BluetoothAdapter btAdapter;
    private SharedPreferences prefs;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Map<Integer, TextView> valueViews = new LinkedHashMap<>();
    private final Map<Integer, PidDef> pidDefs = new LinkedHashMap<>();
    private final Map<String, BluetoothDevice> foundDevices = new LinkedHashMap<>();
    private ResourceBundle dtcDescriptions;
    private ActivityResultLauncher<Intent> enableBtLauncher;

    private boolean connected = false;
    private boolean connecting = false;
    private boolean manualDisconnect = false;
    private int connectAttempt = 0;
    private boolean discovering = false;
    private boolean codesReading = false;
    private boolean codesClearing = false;
    private boolean codesLoaded = false;
    private boolean vinReceived = false;
    private boolean permissionAsked = false;
    private boolean lastReady = false;
    private int currentTab = TAB_DASHBOARD;
    private int warnAction = WARN_NONE;
    private String deviceName = "";
    private String pendingMac = "";
    private String pendingName = "";
    private String appliedLang = "fa";
    private BluetoothDevice pendingBondDevice;
    private boolean pendingBondAuto = false;
    private final List<String> lastCodes = new ArrayList<>();

    // Live extras: readiness, pending/permanent codes, freeze frame and trip computer
    private int chartPid = 0x0C;
    private Elm327Client.Readiness lastReadiness;
    private Elm327Client.DtcReport lastReport;
    private Elm327Client.FreezeFrame lastFreezeFrame;
    private boolean freezeFrameRequested = false;
    private final Map<Integer, Double> lastNumeric = new HashMap<>();
    private final Map<Integer, ValueAnimator> valueAnimators = new HashMap<>();
    private double tripDistanceKm = 0;
    private double tripFuelL = 0;
    private double lastSpeedKmh = 0;
    private double lastFuelRateLph = 0;
    private long tripStartMs = 0;
    private long lastTripUpdateMs = 0;
    private long lastTripUiMs = 0;
    private boolean hasFuelRatePid = false;
    private ValueAnimator pulseAnimator;

    private BroadcastReceiver btStateReceiver;
    private BroadcastReceiver discoveryReceiver;
    private boolean receiversRegistered = false;

    // ---------------------------------------------------------------- lifecycle

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        SettingsActivity.applyLocale(this);
        EdgeToEdge.enable(this,
                SystemBarStyle.dark(Color.TRANSPARENT),
                SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT));
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_pars_diag);

        prefs = PreferenceManager.getDefaultSharedPreferences(this);
        appliedLang = prefs.getString(KEY_APP_LANGUAGE, "fa");

        btAdapter = BluetoothAdapter.getDefaultAdapter();
        client = new Elm327Client();
        try {
            dtcDescriptions = UTF8Bundle.getBundle("com.parsdiag.ecu.prot.obd.res.codes");
        } catch (Exception ignored) {
            dtcDescriptions = null;
        }

        bindViews();
        setupListeners();
        registerReceivers();

        enableBtLauncher = registerForActivityResult(
                new ActivityResultContracts.StartActivityForResult(),
                result -> {
                    updateConnectUi();
                    if (isBtOn() && hasBtPermissions()) {
                        ui.postDelayed(this::tryAutoConnect, 250);
                    }
                });

        updateConnectUi();
        lastReady = hasBtPermissions() && isBtOn();

        if (savedInstanceState == null && !hasBtPermissions()) {
            askPermissions();
        }
        ui.postDelayed(this::tryAutoConnect, 400);
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (prefs != null) {
            String lang = prefs.getString(KEY_APP_LANGUAGE, "fa");
            if (!lang.equals(appliedLang)) {
                appliedLang = lang;
                recreate();
                return;
            }
        }
        boolean ready = hasBtPermissions() && isBtOn();
        if (!connected && !connecting) {
            updateConnectUi();
            if (ready && !lastReady) {
                // User enabled Bluetooth or granted the permission from system settings.
                ui.postDelayed(this::tryAutoConnect, 250);
            }
        }
        lastReady = ready;
    }

    @Override
    protected void onDestroy() {
        ui.removeCallbacksAndMessages(null);
        if (pulseAnimator != null) {
            pulseAnimator.cancel();
            pulseAnimator = null;
        }
        for (ValueAnimator va : valueAnimators.values()) {
            try { va.cancel(); } catch (Exception ignored) {}
        }
        valueAnimators.clear();
        if (client != null) {
            client.shutdown();
        }
        unregisterReceivers();
        super.onDestroy();
    }

    @Override
    public void onBackPressed() {
        if (connected && currentTab == TAB_CODES) {
            bottomNav.setSelectedItemId(R.id.nav_dashboard);
            return;
        }
        super.onBackPressed();
    }

    // ---------------------------------------------------------------- bind

    private void bindViews() {
        rootContainer = findViewById(R.id.rootContainer);
        contentFrame = findViewById(R.id.contentFrame);
        headerContainer = findViewById(R.id.headerContainer);
        baseHeaderTopPadding = headerContainer.getPaddingTop();
        screenConnect = findViewById(R.id.screenConnect);
        screenDashboard = findViewById(R.id.screenDashboard);
        screenCodes = findViewById(R.id.screenCodes);
        dashboardSections = findViewById(R.id.dashboardSections);
        codesContent = findViewById(R.id.codesContent);
        deviceListContainer = findViewById(R.id.deviceListContainer);
        loadingOverlay = findViewById(R.id.loadingOverlay);
        btOffCard = findViewById(R.id.btOffCard);
        codesStatusRow = findViewById(R.id.codesStatusRow);
        bottomNav = findViewById(R.id.bottomNav);

        btnConnectPick = findViewById(R.id.btnConnectPick);
        btnScan = findViewById(R.id.btnScan);
        btnReadCodes = findViewById(R.id.btnReadCodes);
        btnClearCodes = findViewById(R.id.btnClearCodes);
        btnWarnAction = findViewById(R.id.btnWarnAction);
        btnCancelConnect = findViewById(R.id.btnCancelConnect);
        btnDiagnostics = findViewById(R.id.btnDiagnostics);

        btnDisconnect = findViewById(R.id.btnDisconnect);
        btnSettings = findViewById(R.id.btnSettings);
        btnRefresh = findViewById(R.id.btnRefresh);
        btnBluetoothSettings = findViewById(R.id.btnBluetoothSettings);
        btnReadCodesIcon = findViewById(R.id.btnReadCodesIcon);

        statusText = findViewById(R.id.statusText);
        headerSubtitle = findViewById(R.id.headerSubtitle);
        loadingTitle = findViewById(R.id.loadingTitle);
        loadingSubtitle = findViewById(R.id.loadingSubtitle);
        deviceHint = findViewById(R.id.deviceHint);
        connectError = findViewById(R.id.connectError);
        btWarnText = findViewById(R.id.btWarnText);
        codesStatusText = findViewById(R.id.codesStatusText);

        heroCoolant = findViewById(R.id.heroCoolant);
        heroBattery = findViewById(R.id.heroBattery);

        gaugeRpm = findViewById(R.id.gaugeRpm);
        gaugeSpeed = findViewById(R.id.gaugeSpeed);
        sparkline = findViewById(R.id.sparkline);
        chartChips = findViewById(R.id.chartChips);
        chipRpm = findViewById(R.id.chipRpm);
        chipSpeed = findViewById(R.id.chipSpeed);
        chipCoolant = findViewById(R.id.chipCoolant);
        chipLoad = findViewById(R.id.chipLoad);
        milValue = findViewById(R.id.milValue);
        tripDistance = findViewById(R.id.tripDistance);
        tripTime = findViewById(R.id.tripTime);
        tripAvgSpeed = findViewById(R.id.tripAvgSpeed);
        tripFuel = findViewById(R.id.tripFuel);

        gaugeRpm.configure(0, 8000, "RPM", "دور موتور", 0, getColor(R.color.cd_accent));
        gaugeSpeed.configure(0, 240, "km/h", "سرعت", 0, getColor(R.color.cd_primary));
        sparkline.configure(0, 8000, "RPM", getColor(R.color.cd_accent));

        protoValue = findViewById(R.id.protoValue);
        vinValue = findViewById(R.id.vinValue);
        pidCountValue = findViewById(R.id.pidCountValue);
        deviceNameValue = findViewById(R.id.deviceNameValue);

        statusDot = findViewById(R.id.statusDot);

        vinValue.setTextDirection(View.TEXT_DIRECTION_LTR);
        loadingOverlay.setVisibility(View.GONE);
        baseNavBottomPadding = bottomNav.getPaddingBottom();
        applyWindowInsets();
    }

    private void applyWindowInsets() {
        ViewCompat.setOnApplyWindowInsetsListener(rootContainer, (v, insets) -> {
            Insets bars = insets.getInsets(WindowInsetsCompat.Type.systemBars());
            headerContainer.setPadding(
                    headerContainer.getPaddingLeft(),
                    baseHeaderTopPadding + bars.top,
                    headerContainer.getPaddingRight(),
                    headerContainer.getPaddingBottom());
            contentFrame.setPadding(
                    contentFrame.getPaddingLeft(),
                    contentFrame.getPaddingTop(),
                    contentFrame.getPaddingRight(),
                    bars.bottom);
            bottomNav.setPadding(
                    bottomNav.getPaddingLeft(),
                    bottomNav.getPaddingTop(),
                    bottomNav.getPaddingRight(),
                    baseNavBottomPadding + bars.bottom);
            return insets;
        });
        ViewCompat.requestApplyInsets(rootContainer);
    }

    private void setupListeners() {
        btnSettings.setOnClickListener(v ->
                startActivity(new Intent(this, SettingsActivity.class)));

        btnDisconnect.setOnClickListener(v -> {
            if (client != null) {
                manualDisconnect = true;
                client.disconnect();
            }
        });

        btnConnectPick.setOnClickListener(v -> onConnectButtonTapped());
        btnScan.setOnClickListener(v -> onScanButtonTapped());
        btnRefresh.setOnClickListener(v -> onScanButtonTapped());
        btnBluetoothSettings.setOnClickListener(v -> openBluetoothSettings());

        btnWarnAction.setOnClickListener(v -> {
            if (warnAction == WARN_PERMISSION) {
                handlePermissionAction();
            } else if (warnAction == WARN_ENABLE_BT) {
                requestEnableBt();
            }
        });

        btnCancelConnect.setOnClickListener(v -> {
            if (!connecting) return;
            connectAttempt++;
            if (client != null) client.cancelConnect();
            connecting = false;
            pendingMac = "";
            pendingName = "";
            hideLoading();
            updateConnectUi();
        });

        bottomNav.setOnItemSelectedListener(item -> {
            if (item.getItemId() == R.id.nav_codes) {
                showTab(TAB_CODES);
            } else {
                showTab(TAB_DASHBOARD);
            }
            return true;
        });

        btnDiagnostics.setOnClickListener(v -> showDiagnosticsDialog());

        chartChips.setOnCheckedStateChangeListener((group, checkedIds) -> {
            if (checkedIds == null || checkedIds.isEmpty()) return;
            int id = checkedIds.get(0);
            if (id == R.id.chipRpm) {
                selectChart(0x0C, 0, 8000, "RPM");
            } else if (id == R.id.chipSpeed) {
                selectChart(0x0D, 0, 240, "km/h");
            } else if (id == R.id.chipCoolant) {
                selectChart(0x05, 0, 140, "°C");
            } else if (id == R.id.chipLoad) {
                selectChart(0x04, 0, 100, "٪");
            }
        });

        btnReadCodes.setOnClickListener(v -> readCodes());
        btnReadCodesIcon.setOnClickListener(v -> readCodes());
        btnClearCodes.setOnClickListener(v -> confirmClearCodes());
    }

    private void registerReceivers() {
        btStateReceiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                if (BluetoothAdapter.ACTION_STATE_CHANGED.equals(intent.getAction())) {
                    int state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR);
                    if (state == BluetoothAdapter.STATE_OFF) {
                        discovering = false;
                        foundDevices.clear();
                    }
                    if (!connecting && !connected) {
                        updateConnectUi();
                    }
                }
            }
        };

        discoveryReceiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                String action = intent.getAction();
                if (BluetoothDevice.ACTION_FOUND.equals(action)) {
                    BluetoothDevice device = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE);
                    if (device != null) {
                        String addr = safeAddress(device);
                        if (!TextUtils.isEmpty(addr) && !foundDevices.containsKey(addr)) {
                            foundDevices.put(addr, device);
                        }
                        if (!connected && !connecting) refreshDevices();
                    }
                } else if (BluetoothAdapter.ACTION_DISCOVERY_STARTED.equals(action)) {
                    discovering = true;
                    if (!connected && !connecting) {
                        updateScanButton();
                        refreshDevices();
                    }
                } else if (BluetoothAdapter.ACTION_DISCOVERY_FINISHED.equals(action)) {
                    discovering = false;
                    if (!connected && !connecting) {
                        updateScanButton();
                        refreshDevices();
                    }
                } else if (BluetoothDevice.ACTION_BOND_STATE_CHANGED.equals(action)) {
                    BluetoothDevice bonded = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE);
                    int bondState = intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, BluetoothDevice.ERROR);
                    if (pendingBondDevice != null && bonded != null
                            && safeAddress(bonded).equalsIgnoreCase(safeAddress(pendingBondDevice))) {
                        if (bondState == BluetoothDevice.BOND_BONDED) {
                            BluetoothDevice target = pendingBondDevice;
                            boolean auto = pendingBondAuto;
                            pendingBondDevice = null;
                            hideConnectError();
                            connectToDevice(target, auto);
                        } else if (bondState == BluetoothDevice.BOND_NONE) {
                            pendingBondDevice = null;
                            showConnectError("جفت‌سازی با دانگل انجام نشد. دوباره تلاش کنید یا آن را در تنظیمات بلوتوث گوشی جفت کنید (رمز معمولاً 1234 یا 0000 است).");
                        }
                    } else if (!connected && !connecting) {
                        refreshDevices();
                    }
                }
            }
        };

        try {
            IntentFilter stateFilter = new IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED);
            ContextCompat.registerReceiver(this, btStateReceiver, stateFilter, ContextCompat.RECEIVER_EXPORTED);

            IntentFilter discoveryFilter = new IntentFilter();
            discoveryFilter.addAction(BluetoothDevice.ACTION_FOUND);
            discoveryFilter.addAction(BluetoothAdapter.ACTION_DISCOVERY_STARTED);
            discoveryFilter.addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED);
            discoveryFilter.addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED);
            ContextCompat.registerReceiver(this, discoveryReceiver, discoveryFilter, ContextCompat.RECEIVER_EXPORTED);
            receiversRegistered = true;
        } catch (Exception ignored) {
            receiversRegistered = false;
        }
    }

    private void unregisterReceivers() {
        if (!receiversRegistered) return;
        try {
            unregisterReceiver(btStateReceiver);
        } catch (Exception ignored) {
        }
        try {
            unregisterReceiver(discoveryReceiver);
        } catch (Exception ignored) {
        }
        receiversRegistered = false;
    }

    // ---------------------------------------------------------------- permissions / bluetooth state

    private String[] requiredPermissions() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return new String[]{
                    Manifest.permission.BLUETOOTH_CONNECT,
                    Manifest.permission.BLUETOOTH_SCAN
            };
        }
        return new String[]{Manifest.permission.ACCESS_FINE_LOCATION};
    }

    private boolean hasBtPermissions() {
        for (String p : requiredPermissions()) {
            if (ContextCompat.checkSelfPermission(this, p) != PackageManager.PERMISSION_GRANTED) {
                return false;
            }
        }
        return true;
    }

    private void askPermissions() {
        permissionAsked = true;
        ActivityCompat.requestPermissions(this, requiredPermissions(), REQ_BT_PERMISSIONS);
    }

    private boolean permissionsPermanentlyDenied() {
        if (!permissionAsked) return false;
        for (String p : requiredPermissions()) {
            if (ContextCompat.checkSelfPermission(this, p) != PackageManager.PERMISSION_GRANTED
                    && !ActivityCompat.shouldShowRequestPermissionRationale(this, p)) {
                return true;
            }
        }
        return false;
    }

    private void handlePermissionAction() {
        if (permissionsPermanentlyDenied()) {
            openAppSettings();
        } else {
            askPermissions();
        }
    }

    private void openAppSettings() {
        try {
            Intent intent = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS);
            intent.setData(Uri.parse("package:" + getPackageName()));
            startActivity(intent);
        } catch (Exception e) {
            openBluetoothSettings();
        }
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, @NonNull String[] permissions,
                                           @NonNull int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == REQ_BT_PERMISSIONS) {
            updateConnectUi();
            if (hasBtPermissions()) {
                if (btAdapter != null && !btAdapter.isEnabled()) {
                    requestEnableBt();
                } else {
                    ui.postDelayed(this::tryAutoConnect, 250);
                }
            } else if (permissionsPermanentlyDenied()) {
                showWarn("دسترسی بلوتوث رد شده است. برای اتصال به دانگل، آن را از تنظیمات برنامه فعال کنید.",
                        "تنظیمات برنامه", WARN_PERMISSION);
            }
        }
    }

    private boolean isBtOn() {
        try {
            return btAdapter != null && btAdapter.isEnabled();
        } catch (Exception e) {
            return false;
        }
    }

    private void requestEnableBt() {
        if (btAdapter == null) return;
        try {
            enableBtLauncher.launch(new Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE));
        } catch (Exception e) {
            openBluetoothSettings();
        }
    }

    private void openBluetoothSettings() {
        try {
            startActivity(new Intent(Settings.ACTION_BLUETOOTH_SETTINGS));
        } catch (Exception e) {
            try {
                startActivity(new Intent(Settings.ACTION_SETTINGS));
            } catch (Exception ignored) {
            }
        }
    }

    /** @return true when bluetooth is on and permission is granted */
    private boolean ensureReadyForConnection() {
        if (btAdapter == null) {
            showConnectError("این دستگاه از بلوتوث پشتیبانی نمی‌کند.");
            return false;
        }
        if (!hasBtPermissions()) {
            handlePermissionAction();
            return false;
        }
        if (!isBtOn()) {
            requestEnableBt();
            return false;
        }
        return true;
    }

    // ---------------------------------------------------------------- connect UI

    private void setStatusDot(String colorHex) {
        try {
            statusDot.setBackgroundTintList(
                    ColorStateList.valueOf(Color.parseColor(colorHex)));
        } catch (Exception ignored) {
        }
    }

    private void showWarn(String text, String actionLabel, int action) {
        btWarnText.setText(text);
        warnAction = action;
        if (actionLabel == null || action == WARN_NONE) {
            btnWarnAction.setVisibility(View.GONE);
        } else {
            btnWarnAction.setVisibility(View.VISIBLE);
            btnWarnAction.setText(actionLabel);
        }
        btOffCard.setVisibility(View.VISIBLE);
    }

    private void updateScanButton() {
        boolean ready = isBtOn() && hasBtPermissions();
        btnScan.setEnabled(ready && !discovering);
        btnRefresh.setEnabled(ready && !discovering);
        btnScan.setText(discovering ? "در حال جستجوی دانگل‌ها…" : "جستجوی دانگل‌های نزدیک");
    }

    private void updateConnectUi() {
        if (connected) {
            screenConnect.setVisibility(View.GONE);
            bottomNav.setVisibility(View.VISIBLE);
            btnDisconnect.setVisibility(View.VISIBLE);
            statusText.setText("متصل");
            setStatusDot("#22C55E");
            headerSubtitle.setText(TextUtils.isEmpty(deviceName) ? "همراه هوشمند تشخیص خودرو" : deviceName);
            applyTabVisibility();
            updatePulse();
            return;
        }

        screenConnect.setVisibility(View.VISIBLE);
        screenDashboard.setVisibility(View.GONE);
        screenCodes.setVisibility(View.GONE);
        bottomNav.setVisibility(View.GONE);
        btnDisconnect.setVisibility(View.GONE);
        statusText.setText("قطع");
        setStatusDot("#94A3B8");
        headerSubtitle.setText("همراه هوشمند تشخیص خودرو");

        if (btAdapter == null) {
            showWarn("این دستگاه از بلوتوث پشتیبانی نمی‌کند.", null, WARN_NONE);
        } else if (!hasBtPermissions()) {
            showWarn("برای اتصال به دانگل، به مجوز دسترسی بلوتوث نیاز است.", "اعطای دسترسی", WARN_PERMISSION);
        } else if (!isBtOn()) {
            showWarn("بلوتوث گوشی خاموش است. برای اتصال به دانگل، بلوتوث را روشن کنید.", "روشن کردن", WARN_ENABLE_BT);
        } else {
            btOffCard.setVisibility(View.GONE);
            warnAction = WARN_NONE;
        }
        updateScanButton();
        refreshDevices();
        updatePulse();
    }

    private void showConnectError(String message) {
        connectError.setText(message);
        connectError.setVisibility(View.VISIBLE);
        btnDiagnostics.setVisibility(View.VISIBLE);
    }

    private void hideConnectError() {
        connectError.setVisibility(View.GONE);
        btnDiagnostics.setVisibility(View.GONE);
    }

    /** Short human-readable conclusion, so a screenshot alone explains the failure. */
    private String verdictFor(String log) {
        if (TextUtils.isEmpty(log)) return "لاگی ثبت نشده است.";
        if (log.contains("با همین پروتکل ادامه")) return "پروتکل خودرو پیدا شد و اتصال باید کامل شود.";
        if (log.contains("OBD-II پاسخ ندادند")) return "دانگل سالم است، اما خودرو به هیچ پروتکل OBD-II پاسخ نداد (مشکل از دانگل یا ناسازگاری خودرو).";
        if (log.contains("دانگل پاسخ داد: خیر")) return "دانگل به دستورات AT پاسخ نداد (مشکل دانگل یا انتخاب دستگاه).";
        if (log.contains("no_ecu")) return "دانگل وصل شد، اما ECU خودرو پاسخ نداد.";
        return "اتصال نیمه‌کاره ماند؛ لاگ زیر را بررسی کنید.";
    }

    private void showDiagnosticsDialog() {
        StringBuilder sb = new StringBuilder();
        sb.append("دستگاه: ").append(TextUtils.isEmpty(pendingName) ? "—" : pendingName)
                .append(" (").append(TextUtils.isEmpty(pendingMac) ? "—" : pendingMac).append(")\n");
        sb.append("اندروید: ").append(Build.VERSION.RELEASE)
                .append(" (API ").append(Build.VERSION.SDK_INT).append(")\n");
        sb.append("بلوتوث روشن: ").append(isBtOn() ? "بله" : "خیر")
                .append(" | مجوز: ").append(hasBtPermissions() ? "دارد" : "ندارد").append("\n");
        sb.append("وضعیت: ").append(connected ? "متصل" : connecting ? "در حال اتصال" : "قطع").append("\n\n");

        String log = client == null ? "" : client.getTrafficLog();
        sb.append("نتیجه: ").append(verdictFor(log)).append("\n\n");
        sb.append(TextUtils.isEmpty(log) ? "لاگی ثبت نشده است." : log);

        final String text = sb.toString();
        TextView content = new TextView(this);
        content.setText(text);
        content.setTextSize(11f);
        content.setTypeface(Typeface.MONOSPACE);
        content.setTextColor(getColor(R.color.cd_text));
        content.setTextDirection(View.TEXT_DIRECTION_LTR);
        content.setTextIsSelectable(true);
        content.setPadding(dp(16), dp(12), dp(16), dp(12));

        ScrollView scroll = new ScrollView(this);
        scroll.addView(content);

        new MaterialAlertDialogBuilder(this)
                .setTitle("لاگ تشخیصی اتصال")
                .setView(scroll)
                .setPositiveButton("بستن", null)
                .setNeutralButton("کپی", (dialog, which) -> {
                    ClipboardManager clipboard = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
                    if (clipboard != null) {
                        clipboard.setPrimaryClip(ClipData.newPlainText("ParsDiag log", text));
                        Toast.makeText(this, "لاگ کپی شد", Toast.LENGTH_SHORT).show();
                    }
                })
                .show();
    }

    private void showLoading(String title, String subtitle) {
        loadingTitle.setText(title);
        loadingSubtitle.setText(subtitle);
        loadingOverlay.setVisibility(View.VISIBLE);
        updatePulse();
    }

    private void hideLoading() {
        loadingOverlay.setVisibility(View.GONE);
        updatePulse();
    }

    private void updatePulse() {
        if (statusDot == null) return;
        if (connecting) {
            if (pulseAnimator == null) {
                pulseAnimator = ValueAnimator.ofFloat(1f, 0.25f);
                pulseAnimator.setDuration(650);
                pulseAnimator.setRepeatCount(ValueAnimator.INFINITE);
                pulseAnimator.setRepeatMode(ValueAnimator.REVERSE);
                pulseAnimator.addUpdateListener(a -> statusDot.setAlpha((float) a.getAnimatedValue()));
            }
            if (!pulseAnimator.isStarted()) pulseAnimator.start();
        } else {
            if (pulseAnimator != null) {
                pulseAnimator.cancel();
                pulseAnimator = null;
            }
            statusDot.setAlpha(1f);
        }
    }

    // ---------------------------------------------------------------- auto connect

    private void tryAutoConnect() {
        if (connected || connecting) {
            Log.d(TAG, "auto-connect skipped: connected=" + connected + " connecting=" + connecting);
            return;
        }
        if (btAdapter == null || !hasBtPermissions() || !isBtOn()) {
            Log.d(TAG, "auto-connect skipped: adapter=" + (btAdapter != null)
                    + " permission=" + hasBtPermissions() + " btOn=" + isBtOn());
            return;
        }
        String lastMac = prefs.getString(KEY_LAST_MAC, null);
        if (TextUtils.isEmpty(lastMac)) {
            Log.d(TAG, "auto-connect: no saved dongle, starting scan");
            startScanInternal();
            return;
        }
        BluetoothDevice saved = findBondedByAddress(lastMac);
        if (saved != null) {
            Log.i(TAG, "auto-connect: using saved dongle " + lastMac);
            connectToDevice(saved, true);
        } else {
            Log.w(TAG, "auto-connect: saved dongle not bonded any more: " + lastMac);
            showConnectError("دانگل قبلی در فهرست دستگاه‌های جفت‌شده پیدا نشد. لطفاً دانگل را از فهرست زیر انتخاب یا دوباره جفت کنید.");
            startScanInternal();
        }
    }

    private BluetoothDevice findBondedByAddress(String address) {
        try {
            Set<BluetoothDevice> bonded = btAdapter.getBondedDevices();
            if (bonded != null) {
                for (BluetoothDevice d : bonded) {
                    if (address.equalsIgnoreCase(safeAddress(d))) return d;
                }
            }
        } catch (Exception ignored) {
        }
        return null;
    }

    // ---------------------------------------------------------------- device list / discovery

    private boolean isLikelyElm(BluetoothDevice device) {
        String name = safeName(device).toUpperCase(Locale.US);
        if (name.isEmpty()) return false;
        String[] tokens = {"ELM", "OBD", "V-LINK", "VLINK", "V LINK", "VGATE", "KONNWEI",
                "VEEPEAK", "OBDLINK", "SCANTOOL", "BAFX", "327", "CARISTA", "TORQUE"};
        for (String t : tokens) {
            if (name.contains(t)) return true;
        }
        return false;
    }

    private List<BluetoothDevice> getBondedSorted() {
        List<BluetoothDevice> list = new ArrayList<>();
        try {
            Set<BluetoothDevice> bonded = btAdapter.getBondedDevices();
            if (bonded != null) list.addAll(bonded);
        } catch (Exception ignored) {
        }
        Collections.sort(list, (a, b) -> {
            boolean la = isLikelyElm(a);
            boolean lb = isLikelyElm(b);
            if (la != lb) return la ? -1 : 1;
            return safeName(a).compareToIgnoreCase(safeName(b));
        });
        return list;
    }

    private BluetoothDevice findBestBondedDevice() {
        List<BluetoothDevice> bonded = getBondedSorted();
        for (BluetoothDevice d : bonded) {
            if (isLikelyElm(d)) return d;
        }
        return null;
    }

    private void refreshDevices() {
        if (connected || connecting) return;
        if (deviceListContainer == null) return;
        deviceListContainer.removeAllViews();

        if (btAdapter == null) {
            deviceHint.setText("بلوتوث در این دستگاه در دسترس نیست.");
            return;
        }
        if (!hasBtPermissions()) {
            deviceHint.setText("برای مشاهده دستگاه‌ها، ابتدا دسترسی بلوتوث را فعال کنید.");
            return;
        }
        if (!isBtOn()) {
            deviceHint.setText("برای مشاهده دستگاه‌ها، بلوتوث گوشی را روشن کنید.");
            return;
        }

        Set<String> bondedAddresses = new HashSet<>();
        List<BluetoothDevice> list = new ArrayList<>();
        for (BluetoothDevice d : getBondedSorted()) {
            list.add(d);
            bondedAddresses.add(safeAddress(d));
        }
        for (BluetoothDevice d : foundDevices.values()) {
            String addr = safeAddress(d);
            if (!TextUtils.isEmpty(addr) && !bondedAddresses.contains(addr)) {
                list.add(d);
            }
        }

        if (list.isEmpty()) {
            deviceHint.setText(discovering
                    ? "در حال جستجوی دانگل‌های نزدیک… (چند لحظه صبر کنید)"
                    : "دستگاه جفت‌شده‌ای پیدا نشد. دانگل ELM327 را در تنظیمات بلوتوث گوشی جفت کنید و دوباره تلاش کنید.");
            return;
        }

        deviceHint.setText(discovering
                ? "در حال جستجوی دانگل‌های نزدیک… دستگاه مورد نظر را انتخاب کنید."
                : "دانگل ELM327 خود را از فهرست زیر انتخاب کنید.");

        LayoutInflater inflater = LayoutInflater.from(this);
        for (BluetoothDevice d : list) {
            View item = inflater.inflate(R.layout.item_device, deviceListContainer, false);
            TextView name = item.findViewById(R.id.deviceName);
            TextView info = item.findViewById(R.id.deviceInfo);
            TextView action = item.findViewById(R.id.deviceAction);

            String displayName = safeName(d);
            if (TextUtils.isEmpty(displayName)) displayName = "دستگاه بدون نام";
            String addr = safeAddress(d);
            boolean isBonded = bondedAddresses.contains(addr);
            boolean likely = isLikelyElm(d);

            name.setText(displayName);
            StringBuilder sb = new StringBuilder();
            sb.append(isBonded ? "جفت‌شده" : "دستگاه یافت‌شده");
            if (!TextUtils.isEmpty(addr)) sb.append(" • ").append(addr);
            if (likely) sb.append(" • ELM327");
            info.setText(sb.toString());
            action.setText("اتصال");
            action.setBackgroundTintList(ColorStateList.valueOf(getColor(R.color.cd_soft_blue)));

            item.setOnClickListener(v -> connectToDevice(d, false));
            deviceListContainer.addView(item);
        }
    }

    private void startScanInternal() {
        if (connected || connecting || btAdapter == null || !hasBtPermissions() || !isBtOn()) return;
        try {
            if (btAdapter.isDiscovering()) {
                btAdapter.cancelDiscovery();
                ui.postDelayed(this::beginDiscovery, 350);
            } else {
                beginDiscovery();
            }
        } catch (Exception e) {
            discovering = false;
            updateScanButton();
            deviceHint.setText("جستجوی دستگاه‌ها ممکن نشد. دسترسی بلوتوث را بررسی کنید.");
        }
    }

    private void beginDiscovery() {
        if (connected || connecting || btAdapter == null || !hasBtPermissions() || !isBtOn()) return;
        try {
            foundDevices.clear();
            boolean started = btAdapter.startDiscovery();
            discovering = started;
            if (!started) {
                deviceHint.setText("شروع جستجو ممکن نشد. دوباره تلاش کنید.");
            }
        } catch (Exception e) {
            discovering = false;
            deviceHint.setText("جستجوی دستگاه‌ها ممکن نشد. دسترسی بلوتوث را بررسی کنید.");
        }
        updateScanButton();
        refreshDevices();
    }

    private void onScanButtonTapped() {
        if (!ensureReadyForConnection()) return;
        hideConnectError();
        startScanInternal();
    }

    private void onConnectButtonTapped() {
        if (!ensureReadyForConnection()) return;
        hideConnectError();

        BluetoothDevice candidate = findBestBondedDevice();
        if (candidate != null) {
            connectToDevice(candidate, false);
            return;
        }

        List<BluetoothDevice> bonded = getBondedSorted();
        if (!bonded.isEmpty()) {
            deviceHint.setText("دستگاه مورد نظر را از فهرست زیر انتخاب کنید.");
            if (!discovering) startScanInternal();
        } else {
            showConnectError("دستگاه جفت‌شده‌ای پیدا نشد. ابتدا دانگل ELM327 را در تنظیمات بلوتوث گوشی جفت کنید (رمز معمولاً 1234 یا 0000 است) یا از دکمه «جستجوی دانگل‌های نزدیک» استفاده کنید.");
            if (!discovering) startScanInternal();
        }
    }

    private void connectToDevice(BluetoothDevice device, boolean auto) {
        if (connecting || connected) return;
        if (!hasBtPermissions()) {
            handlePermissionAction();
            return;
        }
        int bondState;
        try {
            bondState = device.getBondState();
        } catch (Exception e) {
            bondState = BluetoothDevice.BOND_BONDED;
        }
        if (bondState != BluetoothDevice.BOND_BONDED) {
            pendingBondDevice = device;
            pendingBondAuto = auto;
            try {
                if (btAdapter != null && btAdapter.isDiscovering()) {
                    btAdapter.cancelDiscovery();
                }
            } catch (Exception ignored) {
            }
            discovering = false;
            updateScanButton();
            if (bondState == BluetoothDevice.BOND_BONDING) {
                showConnectError("جفت‌سازی با دانگل در حال انجام است… لطفاً درخواست جفت‌سازی را تأیید کنید.");
                return;
            }
            try {
                boolean started = device.createBond();
                if (started) {
                    showConnectError("برای اتصال، جفت‌سازی با دانگل را تأیید کنید (رمز معمولاً 1234 یا 0000 است).");
                } else {
                    pendingBondDevice = null;
                    showConnectError("جفت‌سازی با این دستگاه ممکن نشد. آن را از تنظیمات بلوتوث گوشی جفت کنید و دوباره تلاش کنید.");
                }
            } catch (Exception e) {
                pendingBondDevice = null;
                showConnectError("جفت‌سازی با این دستگاه ممکن نشد. آن را از تنظیمات بلوتوث گوشی جفت کنید و دوباره تلاش کنید.");
            }
            return;
        }
        pendingBondDevice = null;
        try {
            if (btAdapter != null && btAdapter.isDiscovering()) {
                btAdapter.cancelDiscovery();
            }
        } catch (Exception ignored) {
        }
        discovering = false;
        updateScanButton();

        pendingMac = safeAddress(device);
        pendingName = safeName(device);
        if (TextUtils.isEmpty(pendingName)) pendingName = "دانگل OBD-II";
        Log.i(TAG, "connect requested: " + pendingName + " / " + pendingMac);
        manualDisconnect = false;
        connecting = true;
        final int attempt = ++connectAttempt;
        hideConnectError();

        showLoading(auto ? "اتصال خودکار به دانگل…" : "در حال اتصال به دانگل…",
                pendingName + "\n" + "در حال شناسایی ECU خودرو، لطفاً صبر کنید…");
        ui.postDelayed(() -> {
            if (connecting && !connected) {
                loadingSubtitle.setText(pendingName + "\n"
                        + "در حال شناسایی خودرو… اگر جستجوی خودکار ناموفق باشد همه پروتکل‌های OBD-II یکی‌یکی امتحان می‌شوند؛ این مرحله ممکن است تا ۲ دقیقه طول بکشد.");
            }
        }, 6000);

        client.connect(device, buildRequestedPids(), new Elm327Client.Callback() {
            @Override
            public void onConnected(String protocol, Set<Integer> supportedPids) {
                if (attempt != connectAttempt || isFinishing() || isDestroyed()) return;
                Log.i(TAG, "connected: protocol=" + protocol + " pids=" + (supportedPids == null ? 0 : supportedPids.size()));
                connecting = false;
                connected = true;
                deviceName = pendingName;
                prefs.edit()
                        .putString(KEY_LAST_MAC, pendingMac)
                        .putString(KEY_LAST_NAME, pendingName)
                        .apply();
                hideLoading();
                setupDashboard(protocol, supportedPids);
                startTripTicker();
                currentTab = TAB_DASHBOARD;
                bottomNav.setSelectedItemId(R.id.nav_dashboard);
                updateConnectUi();
                ui.postDelayed(() -> {
                    if (connected && !vinReceived) {
                        vinValue.setText("در دسترس نیست");
                    }
                }, 5500);
            }

            @Override
            public void onReadiness(Elm327Client.Readiness r) {
                if (attempt != connectAttempt || isFinishing() || isDestroyed() || !connected) return;
                lastReadiness = r;
                updateMilValue();
                if (currentTab == TAB_CODES) renderReadinessCard();
            }

            @Override
            public void onVin(String vin) {
                if (attempt != connectAttempt || isFinishing() || isDestroyed() || !connected) return;
                vinReceived = true;
                vinValue.setText(vin);
            }

            @Override
            public void onValue(int pid, double value) {
                if (attempt != connectAttempt || isFinishing() || isDestroyed() || !connected) return;
                updatePidValue(pid, value);
            }

            @Override
            public void onConnectionError(String message) {
                if (attempt != connectAttempt || isFinishing() || isDestroyed()) return;
                Log.w(TAG, "connection error: " + message);
                connecting = false;
                connected = false;
                hideLoading();
                resetDashboardState();
                showConnectError(message);
                updateConnectUi();
            }

            @Override
            public void onDisconnected() {
                if (attempt != connectAttempt || isFinishing() || isDestroyed()) return;
                Log.w(TAG, "disconnected from dongle");
                boolean wasConnected = connected;
                boolean manual = manualDisconnect;
                manualDisconnect = false;
                connected = false;
                connecting = false;
                hideLoading();
                resetDashboardState();
                if (wasConnected && !manual) {
                    showConnectError("ارتباط با دانگل قطع شد. لطفاً دوباره تلاش کنید.");
                }
                updateConnectUi();
            }
        });
    }

    private void resetDashboardState() {
        connected = false;
        codesLoaded = false;
        codesReading = false;
        codesClearing = false;
        lastCodes.clear();
        valueViews.clear();
        pidDefs.clear();
        stopTripTicker();
        lastReadiness = null;
        lastReport = null;
        lastFreezeFrame = null;
        freezeFrameRequested = false;
        lastNumeric.clear();
        for (ValueAnimator va : valueAnimators.values()) {
            try { va.cancel(); } catch (Exception ignored) {}
        }
        valueAnimators.clear();
        if (gaugeRpm != null) gaugeRpm.reset();
        if (gaugeSpeed != null) gaugeSpeed.reset();
        if (sparkline != null) sparkline.clear();
        updateMilValue();
        resetTrip();
        if (dashboardSections != null) dashboardSections.removeAllViews();
        if (codesContent != null) codesContent.removeAllViews();
        if (codesStatusRow != null) codesStatusRow.setVisibility(View.GONE);
        if (bottomNav != null) bottomNav.setSelectedItemId(R.id.nav_dashboard);
        currentTab = TAB_DASHBOARD;
    }

    // ---------------------------------------------------------------- dashboard

    private static class PidDef {
        final int pid;
        final String name;
        final String unit;

        PidDef(int pid, String name, String unit) {
            this.pid = pid;
            this.name = name;
            this.unit = unit;
        }
    }

    private static class Category {
        final String title;
        final int iconRes;
        final List<PidDef> pids = new ArrayList<>();

        Category(String title, int iconRes) {
            this.title = title;
            this.iconRes = iconRes;
        }
    }

    private List<Category> buildCatalog() {
        List<Category> cats = new ArrayList<>();

        Category engine = new Category("موتور و احتراق", R.drawable.ic_engine);
        engine.pids.add(new PidDef(0x0C, "دور موتور", "RPM"));
        engine.pids.add(new PidDef(0x04, "بار موتور", "٪"));
        engine.pids.add(new PidDef(0x05, "دمای مایع خنک‌کننده", "°C"));
        engine.pids.add(new PidDef(0x11, "وضعیت دریچه گاز", "٪"));
        engine.pids.add(new PidDef(0x0E, "زمان جرقه (Advance)", "°"));
        engine.pids.add(new PidDef(0x43, "بار مطلق موتور", "٪"));
        engine.pids.add(new PidDef(0x45, "دریچه گاز نسبی", "٪"));
        engine.pids.add(new PidDef(0x5C, "دمای روغن موتور", "°C"));
        engine.pids.add(new PidDef(0x1F, "زمان روشن بودن موتور", ""));
        engine.pids.add(new PidDef(0x30, "تعداد گرم شدن از آخرین پاک‌سازی", ""));
        cats.add(engine);

        Category air = new Category("هوا و تنفس", R.drawable.ic_air);
        air.pids.add(new PidDef(0x0B, "فشار منیفولد هوا", "kPa"));
        air.pids.add(new PidDef(0x0F, "دمای هوای ورودی", "°C"));
        air.pids.add(new PidDef(0x10, "دبی هوای ورودی (MAF)", "g/s"));
        air.pids.add(new PidDef(0x33, "فشار هوا (بارومتریک)", "kPa"));
        air.pids.add(new PidDef(0x46, "دمای محیط", "°C"));
        cats.add(air);

        Category emission = new Category("آلایندگی و سنسور اکسیژن", R.drawable.ic_air);
        emission.pids.add(new PidDef(0x3C, "دمای کاتالیست", "°C"));
        emission.pids.add(new PidDef(0x2D, "بازخورد EGR", "٪"));
        emission.pids.add(new PidDef(0x13, "ولتاژ سنسور اکسیژن ۱", "V"));
        emission.pids.add(new PidDef(0x14, "ولتاژ سنسور اکسیژن ۲", "V"));
        emission.pids.add(new PidDef(0x15, "ولتاژ سنسور اکسیژن ۳", "V"));
        emission.pids.add(new PidDef(0x16, "ولتاژ سنسور اکسیژن ۴", "V"));
        emission.pids.add(new PidDef(0x17, "ولتاژ سنسور اکسیژن ۵", "V"));
        emission.pids.add(new PidDef(0x18, "ولتاژ سنسور اکسیژن ۶", "V"));
        emission.pids.add(new PidDef(0x19, "ولتاژ سنسور اکسیژن ۷", "V"));
        emission.pids.add(new PidDef(0x1A, "ولتاژ سنسور اکسیژن ۸", "V"));
        emission.pids.add(new PidDef(0x1B, "ولتاژ سنسور اکسیژن ۹", "V"));
        emission.pids.add(new PidDef(0x32, "فشار مخزن EVAP", "Pa"));
        emission.pids.add(new PidDef(0x53, "فشار مطلق EVAP", "kPa"));
        cats.add(emission);

        Category fuel = new Category("سوخت", R.drawable.ic_fuel);
        fuel.pids.add(new PidDef(0x0A, "فشار سوخت", "kPa"));
        fuel.pids.add(new PidDef(0x23, "فشار ریل سوخت", "kPa"));
        fuel.pids.add(new PidDef(0x2F, "سطح سوخت", "٪"));
        fuel.pids.add(new PidDef(0x5E, "نرخ مصرف سوخت", "L/h"));
        fuel.pids.add(new PidDef(0x2E, "تصفیه کانیستر EVAP", "٪"));
        fuel.pids.add(new PidDef(0x06, "تصحیح سوخت کوتاه‌مدت (بانک ۱)", "٪"));
        fuel.pids.add(new PidDef(0x07, "تصحیح سوخت بلندمدت (بانک ۱)", "٪"));
        fuel.pids.add(new PidDef(0x08, "تصحیح سوخت کوتاه‌مدت (بانک ۲)", "٪"));
        fuel.pids.add(new PidDef(0x09, "تصحیح سوخت بلندمدت (بانک ۲)", "٪"));
        cats.add(fuel);

        Category elec = new Category("برق و باتری", R.drawable.ic_bolt);
        elec.pids.add(new PidDef(Elm327Client.PID_BATTERY_VOLTAGE, "ولتاژ باتری", "V"));
        elec.pids.add(new PidDef(0x42, "ولتاژ ماژول", "V"));
        cats.add(elec);

        Category trip = new Category("سفر و مسافت", R.drawable.ic_car);
        trip.pids.add(new PidDef(0x0D, "سرعت خودرو", "km/h"));
        trip.pids.add(new PidDef(0x31, "مسافت از آخرین پاک‌سازی", "km"));
        trip.pids.add(new PidDef(0x21, "مسافت با چراغ چک روشن", "km"));
        cats.add(trip);

        return cats;
    }

    private List<Integer> buildRequestedPids() {
        LinkedHashSet<Integer> set = new LinkedHashSet<>();
        set.add(Elm327Client.PID_BATTERY_VOLTAGE);
        for (Category c : buildCatalog()) {
            for (PidDef d : c.pids) {
                set.add(d.pid);
            }
        }
        return new ArrayList<>(set);
    }

    private void setupDashboard(String protocol, Set<Integer> supported) {
        valueViews.clear();
        pidDefs.clear();
        dashboardSections.removeAllViews();

        vinReceived = false;
        lastReadiness = null;
        lastReport = null;
        lastFreezeFrame = null;
        freezeFrameRequested = false;
        lastNumeric.clear();
        for (ValueAnimator va : valueAnimators.values()) {
            try { va.cancel(); } catch (Exception ignored) {}
        }
        valueAnimators.clear();
        if (gaugeRpm != null) gaugeRpm.reset();
        if (gaugeSpeed != null) gaugeSpeed.reset();
        if (sparkline != null) sparkline.clear();
        updateMilValue();
        resetTrip();
        heroCoolant.setText("—");
        heroBattery.setText("—");
        vinValue.setText("در حال خواندن…");
        protoValue.setText(TextUtils.isEmpty(protocol) ? "—" : protocol);
        pidCountValue.setText(faNum(String.valueOf(supported == null ? 0 : supported.size())) + " پارامتر");
        deviceNameValue.setText(TextUtils.isEmpty(deviceName) ? "—" : deviceName);

        Typeface boldFont = null;
        try {
            boldFont = ResourcesCompat.getFont(this, R.font.vazirmatn_bold);
        } catch (Exception ignored) {
        }

        for (Category cat : buildCatalog()) {
            List<PidDef> available = new ArrayList<>();
            for (PidDef d : cat.pids) {
                if (d.pid == Elm327Client.PID_BATTERY_VOLTAGE
                        || (supported != null && supported.contains(d.pid))) {
                    available.add(d);
                }
            }
            if (available.isEmpty()) continue;

            MaterialCardView card = new MaterialCardView(this);
            LinearLayout.LayoutParams cardLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            cardLp.topMargin = dp(10);
            card.setLayoutParams(cardLp);
            card.setCardBackgroundColor(getColor(R.color.cd_surface));
            card.setRadius(dp(20));
            card.setCardElevation(0f);
            card.setStrokeColor(getColor(R.color.cd_border));
            card.setStrokeWidth(dp(1));

            LinearLayout inner = new LinearLayout(this);
            inner.setOrientation(LinearLayout.VERTICAL);
            inner.setPadding(dp(15), dp(14), dp(15), dp(8));

            LinearLayout headerRow = new LinearLayout(this);
            headerRow.setOrientation(LinearLayout.HORIZONTAL);
            headerRow.setGravity(Gravity.CENTER_VERTICAL);

            ImageView icon = new ImageView(this);
            LinearLayout.LayoutParams iconLp = new LinearLayout.LayoutParams(dp(20), dp(20));
            icon.setLayoutParams(iconLp);
            icon.setImageResource(cat.iconRes);
            headerRow.addView(icon);

            TextView title = new TextView(this);
            LinearLayout.LayoutParams titleLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            titleLp.setMarginStart(dp(8));
            title.setLayoutParams(titleLp);
            title.setText(cat.title);
            title.setTextColor(getColor(R.color.cd_text));
            title.setTextSize(14f);
            if (boldFont != null) title.setTypeface(boldFont);
            headerRow.addView(title);

            inner.addView(headerRow);

            View divider = new View(this);
            LinearLayout.LayoutParams divLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(1));
            divLp.topMargin = dp(10);
            divider.setLayoutParams(divLp);
            divider.setBackgroundColor(getColor(R.color.cd_border));
            inner.addView(divider);

            Typeface mediumFont = null;
            try {
                mediumFont = ResourcesCompat.getFont(this, R.font.vazirmatn_medium);
            } catch (Exception ignored) {
            }

            for (PidDef def : available) {
                pidDefs.put(def.pid, def);
                LinearLayout row = new LinearLayout(this);
                row.setOrientation(LinearLayout.HORIZONTAL);
                row.setGravity(Gravity.CENTER_VERTICAL);
                row.setPadding(0, dp(9), 0, dp(9));

                TextView name = new TextView(this);
                LinearLayout.LayoutParams nameLp = new LinearLayout.LayoutParams(
                        0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
                name.setLayoutParams(nameLp);
                name.setText(def.name);
                name.setTextColor(Color.parseColor("#334155"));
                name.setTextSize(12f);
                row.addView(name);

                TextView value = new TextView(this);
                value.setText("—");
                value.setTextColor(getColor(R.color.cd_primary));
                value.setTextSize(13f);
                if (mediumFont != null) value.setTypeface(mediumFont);
                value.setGravity(Gravity.END);
                row.addView(value);

                valueViews.put(def.pid, value);
                inner.addView(row);
            }

            card.addView(inner);
            dashboardSections.addView(card);
        }
        animateDashboardIn();
    }

    private void animateDashboardIn() {
        View container = findViewById(R.id.dashboardContent);
        if (container == null) container = dashboardSections;
        if (container == null) return;
        int n = ((ViewGroup) container).getChildCount();
        for (int i = 0; i < n; i++) {
            View v = ((ViewGroup) container).getChildAt(i);
            if (!v.isAttachedToWindow()) continue;
            v.setAlpha(0f);
            v.setTranslationY(dp(18));
            v.animate()
                    .alpha(1f)
                    .translationY(0f)
                    .setStartDelay(i * 45L)
                    .setDuration(320)
                    .setInterpolator(new DecelerateInterpolator())
                    .start();
        }
    }

    private void updatePidValue(int pid, double value) {
        String formatted = formatValue(pid, value);
        PidDef def = pidDefs.get(pid);
        TextView rowValue = valueViews.get(pid);
        if (rowValue != null) {
            if (def != null && !TextUtils.isEmpty(def.unit)) {
                rowValue.setText(formatted + " " + def.unit);
            } else {
                rowValue.setText(formatted);
            }
        }
        switch (pid) {
            case 0x0C:
                if (gaugeRpm != null) gaugeRpm.setValue((float) value);
                break;
            case 0x0D:
                if (gaugeSpeed != null) gaugeSpeed.setValue((float) value);
                integrateTrip(value);
                break;
            case 0x05:
                animateText(heroCoolant, pid, value);
                break;
            case Elm327Client.PID_BATTERY_VOLTAGE:
                animateText(heroBattery, pid, value);
                break;
            case 0x5E:
                hasFuelRatePid = true;
                lastFuelRateLph = value;
                break;
            case 0x10:
                // Fallback fuel rate estimate from MAF (petrol, 14.7:1, 0.745 kg/L)
                if (!hasFuelRatePid) lastFuelRateLph = value * 0.3287;
                break;
            default:
                break;
        }
        if (pid == chartPid && sparkline != null) {
            sparkline.addSample((float) value);
        }
        lastNumeric.put(pid, value);
    }

    /** Smoothly counts a hero number from its previous value to the new one. */
    private void animateText(final TextView tv, final int pid, final double to) {
        if (tv == null) return;
        Double prevObj = lastNumeric.get(pid);
        if (prevObj == null || !tv.isAttachedToWindow() || Math.abs(prevObj - to) < 0.01) {
            tv.setText(formatValue(pid, to));
            return;
        }
        ValueAnimator old = valueAnimators.remove(pid);
        if (old != null) {
            try { old.cancel(); } catch (Exception ignored) {}
        }
        final double from = prevObj;
        ValueAnimator va = ValueAnimator.ofFloat((float) from, (float) to);
        va.setDuration(350);
        va.setInterpolator(new DecelerateInterpolator());
        va.addUpdateListener(a -> tv.setText(formatValue(pid, (float) a.getAnimatedValue())));
        valueAnimators.put(pid, va);
        va.start();
    }

    private void selectChart(int pid, float min, float max, String unit) {
        chartPid = pid;
        if (sparkline != null) {
            sparkline.configure(min, max, unit, getColor(R.color.cd_accent));
            Double last = lastNumeric.get(pid);
            if (last != null) sparkline.addSample(last.floatValue());
        }
    }

    // ---------------------------------------------------------------- trip computer

    private void resetTrip() {
        tripDistanceKm = 0;
        tripFuelL = 0;
        lastSpeedKmh = 0;
        lastFuelRateLph = 0;
        tripStartMs = SystemClock.elapsedRealtime();
        lastTripUpdateMs = 0;
        lastTripUiMs = 0;
        hasFuelRatePid = false;
        if (tripDistance != null) tripDistance.setText("۰٫۰ km");
        if (tripTime != null) tripTime.setText("۰۰:۰۰");
        if (tripAvgSpeed != null) tripAvgSpeed.setText("—");
        if (tripFuel != null) tripFuel.setText("—");
    }

    private void integrateTrip(double speed) {
        long now = SystemClock.elapsedRealtime();
        if (lastTripUpdateMs > 0 && lastSpeedKmh > 0) {
            double dtHours = (now - lastTripUpdateMs) / 3600000.0;
            if (dtHours > 0 && dtHours < 0.01) {
                tripDistanceKm += lastSpeedKmh * dtHours;
                tripFuelL += lastFuelRateLph * dtHours;
            }
        }
        lastSpeedKmh = speed;
        lastTripUpdateMs = now;
        updateTripUi(now);
    }

    private void updateTripUi(long now) {
        if (now - lastTripUiMs < 400) return;
        lastTripUiMs = now;
        long elapsedSec = Math.max(0, (now - tripStartMs) / 1000);
        if (tripTime != null) tripTime.setText(formatDuration(elapsedSec));
        if (tripDistance != null) {
            tripDistance.setText(faNum(String.format(Locale.US, "%.1f", tripDistanceKm)) + " km");
        }
        if (tripAvgSpeed != null) {
            double avg = elapsedSec > 0 ? tripDistanceKm / (elapsedSec / 3600.0) : 0;
            tripAvgSpeed.setText(faNum(String.format(Locale.US, "%.0f", avg)) + " km/h");
        }
        if (tripFuel != null) {
            if (lastFuelRateLph > 0 || tripFuelL > 0) {
                StringBuilder sb = new StringBuilder();
                sb.append(faNum(String.format(Locale.US, "%.1f", lastFuelRateLph))).append(" L/h");
                if (tripDistanceKm > 0.2 && tripFuelL > 0) {
                    sb.append(" • ")
                            .append(faNum(String.format(Locale.US, "%.1f", tripFuelL / tripDistanceKm * 100)))
                            .append(" L/100km");
                }
                tripFuel.setText(sb.toString());
            } else {
                tripFuel.setText("—");
            }
        }
    }

    private final Runnable tripTicker = new Runnable() {
        @Override
        public void run() {
            if (!connected || isFinishing() || isDestroyed()) return;
            updateTripUi(SystemClock.elapsedRealtime());
            ui.postDelayed(this, 1000);
        }
    };

    private void startTripTicker() {
        ui.removeCallbacks(tripTicker);
        ui.postDelayed(tripTicker, 1000);
    }

    private void stopTripTicker() {
        ui.removeCallbacks(tripTicker);
    }

    private void updateMilValue() {
        if (milValue == null) return;
        if (lastReadiness == null) {
            milValue.setText("—");
            milValue.setTextColor(getColor(R.color.cd_text));
            return;
        }
        if (lastReadiness.milOn) {
            milValue.setText("روشن");
            milValue.setTextColor(getColor(R.color.cd_danger));
        } else {
            milValue.setText("خاموش");
            milValue.setTextColor(getColor(R.color.cd_success));
        }
    }

    private String formatValue(int pid, double value) {
        switch (pid) {
            case 0x0C: // RPM
            case 0x0D: // speed
            case 0x05: // coolant
            case 0x0F: // intake air temp
            case 0x46: // ambient temp
            case 0x5C: // oil temp
                return faNum(String.format(Locale.US, "%.0f", value));
            case 0x04:
            case 0x11:
            case 0x2E:
            case 0x2F:
            case 0x43:
            case 0x45:
            case 0x0E:
                return faNum(String.format(Locale.US, "%.1f", value));
            case 0x06:
            case 0x07:
            case 0x08:
            case 0x09:
                return (value > 0.05 ? "+" : "") + faNum(String.format(Locale.US, "%.1f", value));
            case 0x0A:
            case 0x0B:
            case 0x33:
            case 0x23:
            case 0x21:
            case 0x31:
                return faNum(String.format(Locale.US, "%.0f", value));
            case 0x10:
            case 0x5E:
                return faNum(String.format(Locale.US, "%.2f", value));
            case 0x13:
            case 0x14:
            case 0x15:
            case 0x16:
            case 0x17:
            case 0x18:
            case 0x19:
            case 0x1A:
            case 0x1B:
            case 0x53:
                return faNum(String.format(Locale.US, "%.2f", value));
            case 0x2D:
                return faNum(String.format(Locale.US, "%.1f", value));
            case 0x30:
            case 0x32:
            case 0x3C:
                return faNum(String.format(Locale.US, "%.0f", value));
            case 0x42:
            case Elm327Client.PID_BATTERY_VOLTAGE:
                return faNum(String.format(Locale.US, "%.1f", value));
            case 0x1F:
                return formatDuration((long) value);
            default:
                return faNum(String.format(Locale.US, "%.1f", value));
        }
    }

    private String formatDuration(long seconds) {
        if (seconds < 0) seconds = 0;
        long h = seconds / 3600;
        long m = (seconds % 3600) / 60;
        long s = seconds % 60;
        String raw = h > 0
                ? String.format(Locale.US, "%d:%02d:%02d", h, m, s)
                : String.format(Locale.US, "%02d:%02d", m, s);
        return faNum(raw);
    }

    // ---------------------------------------------------------------- tabs

    private void applyTabVisibility() {
        if (!connected) {
            screenDashboard.setVisibility(View.GONE);
            screenCodes.setVisibility(View.GONE);
            return;
        }
        screenDashboard.setVisibility(currentTab == TAB_DASHBOARD ? View.VISIBLE : View.GONE);
        screenCodes.setVisibility(currentTab == TAB_CODES ? View.VISIBLE : View.GONE);
    }

    private void showTab(int tab) {
        if (!connected) return;
        boolean changed = currentTab != tab;
        currentTab = tab;
        applyTabVisibility();
        if (tab == TAB_CODES && (changed || !codesLoaded) && !codesReading && !codesClearing) {
            readCodes();
        }
    }

    // ---------------------------------------------------------------- fault codes

    private void showCodesStatus(String text) {
        codesStatusText.setText(text);
        codesStatusRow.setVisibility(View.VISIBLE);
    }

    private void hideCodesStatus() {
        codesStatusRow.setVisibility(View.GONE);
    }

    private void readCodes() {
        if (!connected || codesReading || codesClearing) return;
        codesReading = true;
        codesLoaded = false;
        showCodesStatus("در حال خواندن کدهای خطا از ECU…");
        btnReadCodes.setEnabled(false);
        btnReadCodesIcon.setEnabled(false);
        btnClearCodes.setEnabled(false);

        freezeFrameRequested = false;
        client.readAllCodes(new Elm327Client.DtcReportCallback() {
            @Override
            public void onReport(Elm327Client.DtcReport report) {
                codesReading = false;
                codesLoaded = true;
                hideCodesStatus();
                btnReadCodes.setEnabled(true);
                btnReadCodesIcon.setEnabled(true);
                lastReport = report;
                lastCodes.clear();
                lastCodes.addAll(report.stored);
                btnClearCodes.setEnabled(!report.stored.isEmpty());
                populateCodes(report.stored);
                appendExtraCodeSections(report.pending, report.permanent);
                renderReadinessCard();
                loadFreezeFrame();
            }

            @Override
            public void onError(String message) {
                codesReading = false;
                codesLoaded = false;
                hideCodesStatus();
                btnReadCodes.setEnabled(true);
                btnReadCodesIcon.setEnabled(true);
                lastCodes.clear();
                btnClearCodes.setEnabled(false);
                showCodesError(message);
            }
        });
    }

    private void appendExtraCodeSections(List<String> pending, List<String> permanent) {
        addExtraCodeSection("کدهای در انتظار (Pending)", "کد خطای در انتظار ثبت نشده است.",
                pending, Color.parseColor("#FDE68A"), Color.parseColor("#92400E"));
        addExtraCodeSection("کدهای دائمی (Permanent)", "کد خطای دائمی وجود ندارد.",
                permanent, Color.parseColor("#CBD5E1"), getColor(R.color.cd_muted));
    }

    private void addExtraCodeSection(String title, String emptyText, List<String> codes,
                                     int strokeColor, int titleColor) {
        TextView header = new TextView(this);
        header.setText(title);
        header.setTextColor(titleColor);
        header.setTextSize(12.5f);
        header.setPadding(dp(2), dp(14), dp(2), dp(2));
        try {
            Typeface bold = ResourcesCompat.getFont(this, R.font.vazirmatn_bold);
            if (bold != null) header.setTypeface(bold);
        } catch (Exception ignored) {
        }
        codesContent.addView(header);

        if (codes == null || codes.isEmpty()) {
            TextView empty = new TextView(this);
            empty.setText(emptyText);
            empty.setTextColor(getColor(R.color.cd_muted));
            empty.setTextSize(12f);
            empty.setPadding(dp(2), dp(4), dp(2), dp(4));
            codesContent.addView(empty);
            return;
        }
        for (String code : codes) {
            codesContent.addView(buildCodeCard(code));
        }
    }

    private void renderReadinessCard() {
        if (codesContent == null) return;
        View old = codesContent.findViewWithTag("readiness_card");
        if (old != null) codesContent.removeView(old);

        MaterialCardView card = buildBaseCard();
        card.setTag("readiness_card");

        LinearLayout ll = new LinearLayout(this);
        ll.setOrientation(LinearLayout.VERTICAL);
        ll.setPadding(dp(15), dp(14), dp(15), dp(14));

        TextView title = new TextView(this);
        title.setText("وضعیت آمادگی تست آلایندگی و چراغ چک");
        title.setTextColor(getColor(R.color.cd_primary));
        title.setTextSize(13f);
        try {
            Typeface bold = ResourcesCompat.getFont(this, R.font.vazirmatn_bold);
            if (bold != null) title.setTypeface(bold);
        } catch (Exception ignored) {
        }
        ll.addView(title);

        if (lastReadiness == null) {
            TextView na = new TextView(this);
            na.setText("این خودرو اطلاعات آمادگی (Mode 01 PID 01) را ارائه نمی‌دهد.");
            na.setTextColor(getColor(R.color.cd_muted));
            na.setTextSize(12f);
            na.setPadding(0, dp(8), 0, 0);
            ll.addView(na);
        } else {
            TextView mil = new TextView(this);
            mil.setText("چراغ چک موتور: " + (lastReadiness.milOn ? "روشن" : "خاموش")
                    + " • تعداد کدهای ذخیره‌شده: " + faNum(String.valueOf(lastReadiness.dtcCount)));
            mil.setTextColor(lastReadiness.milOn ? getColor(R.color.cd_danger) : getColor(R.color.cd_success));
            mil.setTextSize(12.5f);
            mil.setPadding(0, dp(8), 0, dp(4));
            ll.addView(mil);

            if (!lastReadiness.ready.isEmpty()) {
                ll.addView(buildMonitorRow("آماده", lastReadiness.ready, getColor(R.color.cd_success)));
            }
            if (!lastReadiness.notReady.isEmpty()) {
                ll.addView(buildMonitorRow("هنوز تکمیل نشده", lastReadiness.notReady, getColor(R.color.cd_warning)));
            }
            if (lastReadiness.ready.isEmpty() && lastReadiness.notReady.isEmpty()) {
                TextView none = new TextView(this);
                none.setText("این خودرو مانیتور آلایندگی استاندارد ارائه نمی‌دهد.");
                none.setTextColor(getColor(R.color.cd_muted));
                none.setTextSize(12f);
                none.setPadding(0, dp(4), 0, 0);
                ll.addView(none);
            }
        }
        card.addView(ll);
        codesContent.addView(card, 0);
    }

    private View buildMonitorRow(String label, List<String> names, int color) {
        TextView head = new TextView(this);
        head.setText(label + ": " + TextUtils.join("، ", names));
        head.setTextColor(color);
        head.setTextSize(12f);
        head.setLineSpacing(dp(2), 1f);
        head.setPadding(0, dp(4), 0, dp(2));
        return head;
    }

    private void loadFreezeFrame() {
        if (!connected || freezeFrameRequested) return;
        freezeFrameRequested = true;
        client.readFreezeFrame(frame -> {
            if (isFinishing() || isDestroyed() || !connected) return;
            lastFreezeFrame = frame;
            if (frame != null) {
                appendFreezeFrameCard(frame);
            }
        });
    }

    private void appendFreezeFrameCard(Elm327Client.FreezeFrame frame) {
        MaterialCardView card = buildBaseCard();
        card.setStrokeColor(Color.parseColor("#FDE68A"));

        LinearLayout ll = new LinearLayout(this);
        ll.setOrientation(LinearLayout.VERTICAL);
        ll.setPadding(dp(15), dp(14), dp(15), dp(14));

        TextView title = new TextView(this);
        title.setText("داده‌های لحظه ثبت خطا (Freeze Frame)");
        title.setTextColor(getColor(R.color.cd_primary));
        title.setTextSize(13f);
        try {
            Typeface bold = ResourcesCompat.getFont(this, R.font.vazirmatn_bold);
            if (bold != null) title.setTypeface(bold);
        } catch (Exception ignored) {
        }
        ll.addView(title);

        TextView dtc = new TextView(this);
        dtc.setText("کد ثبت‌شده: " + frame.dtc);
        dtc.setTextColor(getColor(R.color.cd_danger));
        dtc.setTextSize(12.5f);
        dtc.setPadding(0, dp(6), 0, dp(4));
        ll.addView(dtc);

        int[] order = {0x0C, 0x0D, 0x05, 0x04, 0x0B, 0x0F, 0x11};
        for (int pid : order) {
            Double v = frame.values.get(pid);
            if (v == null) continue;
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(0, dp(5), 0, dp(5));

            TextView name = new TextView(this);
            name.setLayoutParams(new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            name.setText(pidName(pid));
            name.setTextColor(Color.parseColor("#334155"));
            name.setTextSize(12f);
            row.addView(name);

            TextView val = new TextView(this);
            String unit = pidUnit(pid);
            val.setText(formatValue(pid, v) + (unit.isEmpty() ? "" : " " + unit));
            val.setTextColor(getColor(R.color.cd_primary));
            val.setTextSize(12.5f);
            row.addView(val);

            ll.addView(row);
        }
        card.addView(ll);
        codesContent.addView(card);
    }

    private static String pidName(int pid) {
        switch (pid) {
            case 0x0C: return "دور موتور";
            case 0x0D: return "سرعت خودرو";
            case 0x05: return "دمای مایع خنک‌کننده";
            case 0x04: return "بار موتور";
            case 0x0B: return "فشار منیفولد هوا";
            case 0x0F: return "دمای هوای ورودی";
            case 0x11: return "وضعیت دریچه گاز";
            default: return String.format(Locale.US, "PID %02X", pid);
        }
    }

    private static String pidUnit(int pid) {
        switch (pid) {
            case 0x0C: return "RPM";
            case 0x0D: return "km/h";
            case 0x05:
            case 0x0F: return "°C";
            case 0x04:
            case 0x11: return "٪";
            case 0x0B: return "kPa";
            default: return "";
        }
    }

    private void populateCodes(List<String> codes) {
        codesContent.removeAllViews();
        if (codes.isEmpty()) {
            codesContent.addView(buildEmptyCodesCard());
            return;
        }

        TextView summary = new TextView(this);
        summary.setText(faNum(String.valueOf(codes.size())) + " کد خطا در ECU ذخیره شده است");
        summary.setTextColor(getColor(R.color.cd_primary));
        summary.setTextSize(13f);
        summary.setPadding(dp(2), dp(4), dp(2), dp(4));
        Typeface bold = null;
        try {
            bold = ResourcesCompat.getFont(this, R.font.vazirmatn_bold);
        } catch (Exception ignored) {
        }
        if (bold != null) summary.setTypeface(bold);
        codesContent.addView(summary);

        for (String code : codes) {
            codesContent.addView(buildCodeCard(code));
        }
    }

    private MaterialCardView buildBaseCard() {
        MaterialCardView card = new MaterialCardView(this);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(9);
        card.setLayoutParams(lp);
        card.setCardBackgroundColor(getColor(R.color.cd_surface));
        card.setRadius(dp(18));
        card.setCardElevation(0f);
        card.setStrokeColor(getColor(R.color.cd_border));
        card.setStrokeWidth(dp(1));
        return card;
    }

    private View buildEmptyCodesCard() {
        MaterialCardView card = buildBaseCard();
        card.setStrokeColor(Color.parseColor("#BBF7D0"));
        card.setCardBackgroundColor(Color.parseColor("#F0FDF4"));

        LinearLayout ll = new LinearLayout(this);
        ll.setOrientation(LinearLayout.VERTICAL);
        ll.setGravity(Gravity.CENTER_HORIZONTAL);
        ll.setPadding(dp(20), dp(26), dp(20), dp(26));

        ImageView icon = new ImageView(this);
        icon.setLayoutParams(new LinearLayout.LayoutParams(dp(46), dp(46)));
        icon.setImageResource(R.drawable.ic_check_circle);
        ll.addView(icon);

        TextView title = new TextView(this);
        title.setText("هیچ کد خطایی یافت نشد");
        title.setTextColor(getColor(R.color.cd_text));
        title.setTextSize(15f);
        title.setGravity(Gravity.CENTER);
        title.setPadding(0, dp(12), 0, 0);
        try {
            title.setTypeface(ResourcesCompat.getFont(this, R.font.vazirmatn_bold));
        } catch (Exception ignored) {
        }
        ll.addView(title);

        TextView sub = new TextView(this);
        sub.setText("ECU خودرو در حال حاضر کد خطای ذخیره‌شده‌ای ندارد.");
        sub.setTextColor(getColor(R.color.cd_muted));
        sub.setTextSize(12f);
        sub.setGravity(Gravity.CENTER);
        sub.setPadding(0, dp(6), 0, 0);
        ll.addView(sub);

        card.addView(ll);
        return card;
    }

    private String describeCode(String code) {
        if (dtcDescriptions != null) {
            try {
                return dtcDescriptions.getString(code);
            } catch (MissingResourceException ignored) {
            } catch (Exception ignored) {
            }
        }
        return "توضیح فارسی این کد در بانک کدها موجود نیست.";
    }

    private String codeSystemLabel(String code) {
        if (TextUtils.isEmpty(code)) return "";
        char c = code.charAt(0);
        String sys;
        switch (c) {
            case 'P':
                sys = "پیشرانه";
                break;
            case 'C':
                sys = "شاسی";
                break;
            case 'B':
                sys = "بدنه";
                break;
            case 'U':
                sys = "شبکه";
                break;
            default:
                sys = "عمومی";
                break;
        }
        return sys + " • " + c;
    }

    private View buildCodeCard(String code) {
        MaterialCardView card = buildBaseCard();
        card.setStrokeColor(Color.parseColor("#FECACA"));

        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.TOP);
        row.setPadding(dp(13), dp(13), dp(13), dp(13));

        TextView badge = new TextView(this);
        badge.setText(code);
        badge.setTextColor(getColor(R.color.cd_danger));
        badge.setTextSize(14f);
        badge.setGravity(Gravity.CENTER);
        badge.setBackgroundResource(R.drawable.bg_code_badge);
        badge.setPadding(dp(10), dp(6), dp(10), dp(6));
        badge.setTextDirection(View.TEXT_DIRECTION_LTR);
        try {
            badge.setTypeface(ResourcesCompat.getFont(this, R.font.vazirmatn_bold));
        } catch (Exception ignored) {
        }
        row.addView(badge);

        LinearLayout textCol = new LinearLayout(this);
        textCol.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams colLp = new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        colLp.setMarginStart(dp(11));
        textCol.setLayoutParams(colLp);

        TextView desc = new TextView(this);
        desc.setText(describeCode(code));
        desc.setTextColor(getColor(R.color.cd_text));
        desc.setTextSize(13f);
        desc.setLineSpacing(dp(3), 1f);
        textCol.addView(desc);

        TextView sysLabel = new TextView(this);
        sysLabel.setText(codeSystemLabel(code));
        sysLabel.setTextColor(getColor(R.color.cd_muted));
        sysLabel.setTextSize(11f);
        sysLabel.setPadding(0, dp(5), 0, 0);
        textCol.addView(sysLabel);

        row.addView(textCol);
        card.addView(row);
        return card;
    }

    private void showCodesError(String message) {
        codesContent.removeAllViews();
        MaterialCardView card = buildBaseCard();
        card.setStrokeColor(Color.parseColor("#FECACA"));
        card.setCardBackgroundColor(Color.parseColor("#FEF2F2"));

        LinearLayout ll = new LinearLayout(this);
        ll.setOrientation(LinearLayout.VERTICAL);
        ll.setGravity(Gravity.CENTER_HORIZONTAL);
        ll.setPadding(dp(18), dp(20), dp(18), dp(20));

        ImageView icon = new ImageView(this);
        icon.setLayoutParams(new LinearLayout.LayoutParams(dp(36), dp(36)));
        icon.setImageResource(R.drawable.ic_warning);
        ll.addView(icon);

        TextView title = new TextView(this);
        title.setText("خواندن کدهای خطا ناموفق بود");
        title.setTextColor(getColor(R.color.cd_text));
        title.setTextSize(14f);
        title.setGravity(Gravity.CENTER);
        title.setPadding(0, dp(10), 0, 0);
        try {
            title.setTypeface(ResourcesCompat.getFont(this, R.font.vazirmatn_bold));
        } catch (Exception ignored) {
        }
        ll.addView(title);

        TextView msg = new TextView(this);
        msg.setText(message);
        msg.setTextColor(Color.parseColor("#92400E"));
        msg.setTextSize(12f);
        msg.setGravity(Gravity.CENTER);
        msg.setLineSpacing(dp(3), 1f);
        msg.setPadding(0, dp(6), 0, dp(14));
        ll.addView(msg);

        MaterialButton retry = new MaterialButton(this);
        retry.setText("تلاش دوباره");
        retry.setTextColor(Color.WHITE);
        retry.setTextSize(13f);
        retry.setBackgroundTintList(ColorStateList.valueOf(getColor(R.color.cd_primary)));
        retry.setCornerRadius(dp(12));
        retry.setOnClickListener(v -> readCodes());
        ll.addView(retry);

        card.addView(ll);
        codesContent.addView(card);
    }

    private void confirmClearCodes() {
        if (!connected || codesClearing || codesReading || lastCodes.isEmpty()) return;
        new MaterialAlertDialogBuilder(this)
                .setTitle("پاک کردن کدهای خطا از ECU")
                .setMessage("آیا مطمئن هستید؟ همه کدهای خطای ذخیره‌شده از حافظه ECU پاک می‌شوند.\n\nبرای انجام این عملیات سوئیچ خودرو باید باز باشد و بهتر است موتور روشن نباشد.")
                .setNegativeButton("انصراف", null)
                .setPositiveButton("بله، پاک کن", (dialog, which) -> clearCodes())
                .show();
    }

    private void clearCodes() {
        if (!connected || codesClearing || codesReading) return;
        codesClearing = true;
        codesLoaded = false;
        showCodesStatus("در حال پاک کردن کدهای خطا از ECU…");
        btnReadCodes.setEnabled(false);
        btnReadCodesIcon.setEnabled(false);
        btnClearCodes.setEnabled(false);

        client.clearCodes((success, message) -> {
            codesClearing = false;
            hideCodesStatus();
            btnReadCodes.setEnabled(true);
            btnReadCodesIcon.setEnabled(true);
            Toast.makeText(this, message, Toast.LENGTH_LONG).show();
            if (success) {
                lastCodes.clear();
                btnClearCodes.setEnabled(false);
                codesContent.removeAllViews();
                showCodesStatus("کدها پاک شدند؛ در حال بروزرسانی فهرست…");
                ui.postDelayed(() -> {
                    if (connected && !codesReading && !codesClearing) {
                        readCodes();
                    }
                }, 450);
            } else {
                btnClearCodes.setEnabled(!lastCodes.isEmpty());
                if (codesContent.getChildCount() == 0) {
                    showCodesError(message);
                }
            }
        });
    }

    // ---------------------------------------------------------------- helpers

    private int dp(int value) {
        return Math.round(getResources().getDisplayMetrics().density * value);
    }

    private static String safeName(BluetoothDevice device) {
        try {
            String n = device.getName();
            return n == null ? "" : n;
        } catch (Exception e) {
            return "";
        }
    }

    private static String safeAddress(BluetoothDevice device) {
        try {
            String a = device.getAddress();
            return a == null ? "" : a;
        } catch (Exception e) {
            return "";
        }
    }

    private static final char[] FA_DIGITS = {'۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'};

    static String faNum(String s) {
        if (s == null) return "";
        StringBuilder sb = new StringBuilder(s.length() + 2);
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c >= '0' && c <= '9') {
                sb.append(FA_DIGITS[c - '0']);
            } else if (c == '.') {
                sb.append('٫');
            } else {
                sb.append(c);
            }
        }
        return sb.toString();
    }
}
