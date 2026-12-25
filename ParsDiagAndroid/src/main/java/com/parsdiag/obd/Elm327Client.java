package com.parsdiag.obd;

import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothSocket;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Lightweight ELM327 Bluetooth (SPP) client.
 * Handles connection, adapter initialisation, live PID polling and DTC read/clear.
 */
public class Elm327Client {

    private static final String TAG = "ParsDiagElm";

    public static final int PID_BATTERY_VOLTAGE = -1;
    private static final UUID SPP_UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB");

    public interface Callback {
        void onConnected(String protocol, Set<Integer> supportedPids);
        void onVin(String vin);
        void onValue(int pid, double value);
        void onConnectionError(String message);
        void onDisconnected();
        default void onReadiness(Readiness r) {
        }
    }

    public interface CodesCallback {
        void onCodes(List<String> codes);
        void onError(String message);
    }

    public interface ClearCallback {
        void onResult(boolean success, String message);
    }

    public interface ReadinessCallback {
        void onResult(Readiness r);
    }

    /** Emission readiness monitors + MIL state from mode 01 PID 01. */
    public static class Readiness {
        public boolean milOn;
        public int dtcCount;
        public final List<String> ready = new ArrayList<>();
        public final List<String> notReady = new ArrayList<>();
    }

    public static class DtcReport {
        public final List<String> stored = new ArrayList<>();
        public final List<String> pending = new ArrayList<>();
        public final List<String> permanent = new ArrayList<>();
    }

    public interface DtcReportCallback {
        void onReport(DtcReport report);
        void onError(String message);
    }

    /** Snapshot of the parameters at the moment the DTC was stored (mode 02). */
    public static class FreezeFrame {
        public String dtc;
        public final Map<Integer, Double> values = new LinkedHashMap<>();
    }

    public interface FreezeFrameCallback {
        void onResult(FreezeFrame frame);
    }

    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final AtomicBoolean pollingBusy = new AtomicBoolean(false);
    private final AtomicBoolean paused = new AtomicBoolean(false);
    private final AtomicBoolean running = new AtomicBoolean(false);
    private final AtomicLong connectToken = new AtomicLong();
    private ScheduledExecutorService scheduler;

    private BluetoothSocket socket;
    private InputStream input;
    private OutputStream output;
    private Callback callback;
    private final Set<Integer> activePids = new LinkedHashSet<>();
    private List<Integer> requestedPids = new ArrayList<>();

    // Dedicated reader thread: BluetoothSocket.available() is unreliable on several
    // Android stacks, so we always consume the stream with a blocking read.
    private final Object rxLock = new Object();
    private final StringBuilder rxBuffer = new StringBuilder();

    // Small rolling log of the ELM conversation, shown in the in-app diagnostics dialog.
    private static final int MAX_TRAFFIC_LOG = 160;
    private final Deque<String> trafficLog = new ArrayDeque<>();
    private volatile boolean readerActive = false;
    private volatile int readerGeneration = 0;

    // Remembers the protocol that answered last time, so re-connects skip the
    // long automatic search (cheap clones often fail ATSP0 but work when the
    // protocol is selected explicitly).
    private static volatile int lastWorkingProtocol = -1;

    private static final Pattern VOLTAGE_PATTERN = Pattern.compile("(\\d+(?:\\.\\d+)?)\\s*V", Pattern.CASE_INSENSITIVE);
    private static final Pattern VIN_PATTERN = Pattern.compile("[A-HJ-NPR-Z0-9]{17}");

    // ------------------------------------------------------------------
    // Connection
    // ------------------------------------------------------------------

    public void connect(BluetoothDevice device, List<Integer> pids, Callback cb) {
        clearTrafficLog();
        String name;
        String address;
        try {
            name = device.getName();
            address = device.getAddress();
        } catch (Exception e) {
            name = "";
            address = "";
        }
        addLog("شروع اتصال به " + (name == null ? "" : name) + " (" + address + ")");
        running.set(false);
        stopPolling();
        this.callback = cb;
        this.requestedPids = new ArrayList<>(pids);
        final List<Integer> pidsForAttempt = new ArrayList<>(pids);
        final long token = connectToken.incrementAndGet();
        io.execute(() -> doConnect(device, pidsForAttempt, cb, token));
    }

    /** Cancel an in-progress connection attempt (e.g. user pressed cancel). */
    public void cancelConnect() {
        connectToken.incrementAndGet();
        running.set(false);
        stopPolling();
        closeSocket();
    }

    private void doConnect(BluetoothDevice device, List<Integer> requested, final Callback cb, long token) {
        try {
            if (token != connectToken.get()) return;
            closeSocket();
            running.set(false);
            activePids.clear();

            BluetoothAdapter adapter = BluetoothAdapter.getDefaultAdapter();
            if (adapter != null && adapter.isDiscovering()) {
                adapter.cancelDiscovery();
            }

            Log.i(TAG, "connect: opening RFCOMM to " + device.getAddress());
            addLog("باز کردن کانال RFCOMM…");
            BluetoothSocket sock = null;
            try {
                sock = device.createRfcommSocketToServiceRecord(SPP_UUID);
                socket = sock;
                sock.connect();
            } catch (IOException first) {
                Log.w(TAG, "secure RFCOMM failed: " + first.getMessage());
                closeQuietly(sock);
                sock = null;
                if (token != connectToken.get()) throw new IOException("cancelled");
                try {
                    sock = device.createInsecureRfcommSocketToServiceRecord(SPP_UUID);
                    socket = sock;
                    sock.connect();
                } catch (IOException second) {
                    Log.w(TAG, "insecure RFCOMM failed: " + second.getMessage());
                    closeQuietly(sock);
                    sock = null;
                    if (token != connectToken.get()) throw new IOException("cancelled");
                    // Last resort for older SPP clones: RFCOMM channel 1 (hidden API via reflection)
                    try {
                        java.lang.reflect.Method m = device.getClass().getMethod("createRfcommSocket", int.class);
                        sock = (BluetoothSocket) m.invoke(device, 1);
                        socket = sock;
                        sock.connect();
                    } catch (Exception third) {
                        closeQuietly(sock);
                        throw new IOException("read failed, socket might closed or timeout", third);
                    }
                }
            }
            if (token != connectToken.get()) {
                closeSocket();
                return;
            }
            socket = sock;
            input = socket.getInputStream();
            output = socket.getOutputStream();
            startReader();
            sleep(250);
            addLog("کانال بلوتوث برقرار شد؛ شروع شناسایی دانگل.");

            // Initialise ELM327
            String atz = sendCommand("ATZ", 4500);
            if (!looksLikeElm(atz)) {
                sleep(350);
                atz = sendCommand("ATZ", 6000);
            }
            if (token != connectToken.get()) {
                closeSocket();
                return;
            }
            boolean adapterResponded = looksLikeElm(atz);
            String ati = sendCommand("ATI", 1500);
            adapterResponded = adapterResponded || looksLikeElm(ati);
            addLog("دانگل پاسخ داد: " + (adapterResponded ? "بله" : "خیر"));
            if (!adapterResponded) {
                addLog("ATZ: " + atz.trim() + " | ATI: " + ati.trim());
            }
            sendCommand("ATE0", 1200);
            sendCommand("ATL0", 800);
            // Spaces ON: the response parser expects byte groups separated by spaces.
            // (ATS0 turns spaces off and makes every "41 xx ..." line unparsable.)
            sendCommand("ATS1", 800);
            sendCommand("ATH0", 800);
            String atDesc = sendCommand("AT@1", 1200);
            addLog("شناسه دانگل (AT@1): " + atDesc.trim());
            // Adaptive timing plus a longer per-message timeout. K-line ECUs
            // (ISO 9141 / KWP) answer much slower than CAN ones.
            sendCommand("ATAT1", 600);
            sendCommand("ATST64", 600);
            String voltage = sendCommand("ATRV", 1200);
            addLog("ولتاژ پریز OBD (ATRV): " + voltage.trim());

            // First query may trigger the automatic protocol search. Slow K-line cars
            // (ISO 9141 / KWP) can take well over 7 seconds for this first answer.
            Set<Integer> supported = new HashSet<>();
            byte[] pid00 = null;

            int saved = lastWorkingProtocol;
            if (saved > 0) {
                addLog("پروتکل موفق قبلی: " + saved + " (" + protocolLabel(saved) + ")");
                sendCommand("ATSP" + saved, 1200);
                if (saved == 3 || saved == 4 || saved == 5) {
                    sendCommand("ATKW0", 600);
                }
                pid00 = parseMode01(sendCommand("0100", 9000), 0x00);
                if (pid00 != null) {
                    addLog("اتصال با همان پروتکل قبلی برقرار شد.");
                }
            }

            if (pid00 == null) {
                sendCommand("ATSP0", 1500);
                String autoResponse = sendCommand("0100", 15000);
                pid00 = parseMode01(autoResponse, 0x00);
                if (pid00 == null) {
                    String up = autoResponse.toUpperCase(Locale.US);
                    addLog("جستجوی خودکار پروتکل ناموفق بود"
                            + (up.contains("UNABLE TO CONNECT") ? " (UNABLE TO CONNECT)" : "")
                            + "؛ شروع تلاش دستی روی پروتکل‌های OBD-II…");
                    pid00 = tryManualProtocols(token);
                }
            }
            if (pid00 == null) {
                String protocol = sendCommand("ATDPN", 1200);
                addLog("پروتکل انتخاب‌شده (ATDPN): " + protocol.trim());
                addLog(adapterResponded
                        ? "دانگل پاسخ می‌دهد اما ECU خودرو به هیچ پروتکل OBD-II پاسخ نداد."
                        : "دانگل به دستورات AT پاسخ نداد.");
                throw new IOException(adapterResponded ? "no_ecu" : "no_adapter");
            }
            parseSupported(pid00, 0x00, supported);

            if (supported.contains(0x20)) {
                byte[] pid20 = queryMode01Raw(0x20, 4000);
                if (pid20 != null) {
                    parseSupported(pid20, 0x20, supported);
                }
            }
            if (supported.contains(0x40)) {
                byte[] pid40 = queryMode01Raw(0x40, 4000);
                if (pid40 != null) {
                    parseSupported(pid40, 0x40, supported);
                }
            }

            String protocol = readProtocolName();
            int protocolNumber = readProtocolNumber();
            if (protocolNumber > 0) {
                lastWorkingProtocol = protocolNumber;
            }
            addLog("پروتکل خودرو: " + protocol + " | تعداد PID پشتیبانی‌شده: " + supported.size());

            activePids.clear();
            for (Integer pid : requested) {
                if (pid == PID_BATTERY_VOLTAGE || supported.contains(pid)) {
                    activePids.add(pid);
                }
            }

            if (token != connectToken.get()) {
                closeSocket();
                return;
            }
            running.set(true);
            final Set<Integer> supportedCopy = new HashSet<>(supported);
            mainHandler.post(() -> {
                if (token == connectToken.get() && callback == cb) {
                    cb.onConnected(protocol, supportedCopy);
                }
            });

            // Emission readiness monitors + MIL status (mode 01 PID 01)
            try {
                Readiness readiness = parseReadiness(sendCommand("0101", 3000));
                if (readiness != null) {
                    mainHandler.post(() -> {
                        if (token == connectToken.get() && callback == cb) {
                            cb.onReadiness(readiness);
                        }
                    });
                }
            } catch (Exception ignored) {
            }

            // VIN is optional; read with headers enabled then restore headers off
            String vin = readVin();
            if (vin != null) {
                mainHandler.post(() -> {
                    if (token == connectToken.get() && callback == cb) {
                        cb.onVin(vin);
                    }
                });
            }

            startPolling();
        } catch (Exception e) {
            running.set(false);
            closeSocket();
            String msg = friendlyError(e);
            Log.w(TAG, "connect failed: " + e.getClass().getSimpleName() + " / " + e.getMessage());
            addLog("خطای اتصال: " + msg + " [" + e.getClass().getSimpleName() + ": " + e.getMessage() + "]");
            mainHandler.post(() -> {
                if (token == connectToken.get() && cb != null) {
                    cb.onConnectionError(msg);
                }
            });
        }
    }

    public void clearTrafficLog() {
        synchronized (trafficLog) {
            trafficLog.clear();
        }
    }

    private void addLog(String line) {
        if (line == null) return;
        synchronized (trafficLog) {
            trafficLog.addLast(line);
            while (trafficLog.size() > MAX_TRAFFIC_LOG) {
                trafficLog.removeFirst();
            }
        }
    }

    public String getTrafficLog() {
        synchronized (trafficLog) {
            StringBuilder sb = new StringBuilder();
            for (String line : trafficLog) {
                sb.append(line).append('\n');
            }
            return sb.toString().trim();
        }
    }

    /**
     * Cheap "ELM327 v2.1" clones frequently fail the automatic protocol search
     * (ATSP0 answers "UNABLE TO CONNECT" and ATDPN stays "A0") even though the
     * car is perfectly OBD-II compliant. Selecting every protocol manually,
     * with the K-line init parameters used by non-US cars, fixes most of them.
     */
    private byte[] tryManualProtocols(long token) {
        addLog("— تست دستی همه پروتکل‌های OBD-II —");
        safeCommand("ATD", 1500);
        safeCommand("ATE0", 800);
        safeCommand("ATL0", 600);
        safeCommand("ATS1", 600);
        safeCommand("ATH0", 600);
        safeCommand("ATAT1", 600);
        safeCommand("ATST64", 600);

        // CAN first (fast and most common), then KWP, ISO 9141, J1850.
        int[] protocols = {6, 7, 8, 9, 5, 3, 4, 1, 2};
        for (int p : protocols) {
            if (token != connectToken.get()) return null;
            byte[] data = probeProtocol(p);
            if (data != null) {
                addLog("پروتکل " + p + " (" + protocolLabel(p) + ") پاسخ داد؛ با همین پروتکل ادامه می‌دهیم.");
                lastWorkingProtocol = p;
                return data;
            }
        }

        addLog("هیچ‌کدام از پروتکل‌های OBD-II پاسخ ندادند.");
        addLog("تلاش نهایی با جستجوی خودکار و تایمینگ کندتر…");
        safeCommand("ATAT2", 600);
        safeCommand("ATST96", 600);
        safeCommand("ATSP0", 1500);
        byte[] data = parseMode01(safeCommand("0100", 22000), 0x00);
        if (data != null) {
            addLog("جستجوی خودکار در تلاش دوم موفق شد.");
        }
        return data;
    }

    private byte[] probeProtocol(int p) {
        boolean kline = (p == 3 || p == 4 || p == 5);
        String sp = safeCommand("ATSP" + p, 1500);
        if (sp.toUpperCase(Locale.US).contains("?")) {
            addLog("پروتکل " + p + " (" + protocolLabel(p) + "): این دانگل پشتیبانی نمی‌کند");
            return null;
        }
        if (kline) {
            // Many non-US ECUs use non-standard keyword bytes; without ATKW0 the
            // ELM rejects a perfectly valid handshake.
            safeCommand("ATKW0", 600);
            safeCommand("ATSW00", 600);
            safeCommand("ATST64", 600);
        }

        byte[] data = request0100(kline ? 6000 : 3500);
        if (data != null) return data;

        if (p == 3) {
            // Alternative ISO 9141 init address used by several European/Asian ECUs.
            safeCommand("ATIB10", 600);
            data = request0100(6000);
            if (data != null) {
                addLog("ISO 9141 با آدرس init 0x10 پاسخ داد.");
                return data;
            }
            // Explicit 5-baud slow init with headers on, so the raw handshake
            // bytes are visible: an answer here proves an ECU exists on the K-line.
            logInitHandshake("ATSI", "ISO 9141 / آدرس 0x10");
            data = request0100(6000);
            if (data != null) {
                addLog("ISO 9141 پس از init دستی پاسخ داد.");
                return data;
            }
        } else if (p == 4) {
            safeCommand("ATIIA10", 600);
            data = request0100(6000);
            if (data != null) {
                addLog("KWP 5-baud با آدرس init 0x10 پاسخ داد.");
                return data;
            }
            logInitHandshake("ATSI", "KWP 5-baud / آدرس 0x10");
            data = request0100(6000);
            if (data != null) {
                addLog("KWP 5-baud پس از init دستی پاسخ داد.");
                return data;
            }
        } else if (p == 5) {
            logInitHandshake("ATFI", "KWP fast");
            data = request0100(6000);
            if (data != null) {
                addLog("KWP سریع پس از init دستی پاسخ داد.");
                return data;
            }
        }
        return null;
    }

    /** Runs an init command with headers on so the raw ECU handshake bytes are logged. */
    private void logInitHandshake(String cmd, String label) {
        safeCommand("ATH1", 600);
        String resp = safeCommand(cmd, 3000);
        String text = compact(resp);
        addLog("init " + label + ": " + (text.isEmpty() ? "(بدون پاسخ)" : text));
        safeCommand("ATH0", 600);
    }

    private static String compact(String s) {
        if (s == null) return "";
        String c = s.replace('\r', ' ').replace('\n', ' ').replaceAll("\\s+", " ").trim();
        return c.length() > 240 ? c.substring(0, 240) + "…" : c;
    }

    private byte[] request0100(long timeoutMs) {
        String resp = safeCommand("0100", timeoutMs);
        byte[] data = parseMode01(resp, 0x00);
        if (data != null) return data;
        // On slow K-line ECUs the very first request after the handshake is often
        // swallowed (the adapter only prints "BUS INIT"/"SEARCHING..."). One more
        // request then returns the real data.
        String up = resp == null ? "" : resp.toUpperCase(Locale.US);
        boolean retry = (up.contains("BUS INIT") || up.contains("SEARCHING") || up.trim().isEmpty())
                && !up.contains("UNABLE TO CONNECT");
        if (retry) {
            data = parseMode01(safeCommand("0100", timeoutMs), 0x00);
        }
        return data;
    }

    private String safeCommand(String cmd, long timeoutMs) {
        try {
            return sendCommand(cmd, timeoutMs);
        } catch (Exception e) {
            return "";
        }
    }

    private static String protocolLabel(int p) {
        switch (p) {
            case 1: return "J1850 PWM";
            case 2: return "J1850 VPW";
            case 3: return "ISO 9141-2";
            case 4: return "KWP 5-baud";
            case 5: return "KWP fast";
            case 6: return "CAN 11bit/500k";
            case 7: return "CAN 29bit/500k";
            case 8: return "CAN 11bit/250k";
            case 9: return "CAN 29bit/250k";
            default: return "protocol " + p;
        }
    }

    /** Protocol number currently selected in the adapter (ATDPN), 0 when unknown. */
    private int readProtocolNumber() {
        try {
            String dpn = sendCommand("ATDPN", 1200).toUpperCase(Locale.US).trim();
            for (int i = dpn.length() - 1; i >= 0; i--) {
                char c = dpn.charAt(i);
                if (c >= '0' && c <= '9') return c - '0';
                if (c >= 'A' && c <= 'C') return 10 + (c - 'A');
            }
        } catch (Exception ignored) {
        }
        return -1;
    }

    private static boolean looksLikeElm(String resp) {
        if (resp == null) return false;
        String s = resp.toUpperCase(Locale.US);
        return s.contains("ELM") || s.contains("OBD") || s.contains("OK") || s.contains("?");
    }

    private String readProtocolName() {
        try {
            String dpn = sendCommand("ATDPN", 1200);
            String code = "";
            for (int i = dpn.length() - 1; i >= 0; i--) {
                char c = Character.toUpperCase(dpn.charAt(i));
                if ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'C')) {
                    code = String.valueOf(c);
                    break;
                }
            }
            switch (code) {
                case "1": return "SAE J1850 PWM";
                case "2": return "SAE J1850 VPW";
                case "3": return "ISO 9141-2";
                case "4": return "ISO 14230-4 (KWP 5 baud)";
                case "5": return "ISO 14230-4 KWP، سریع";
                case "6": return "ISO 15765-4 CAN، ۱۱ بیت، ۵۰۰ کیلوبیت";
                case "7": return "ISO 15765-4 CAN، ۲۹ بیت، ۵۰۰ کیلوبیت";
                case "8": return "ISO 15765-4 CAN، ۱۱ بیت، ۲۵۰ کیلوبیت";
                case "9": return "ISO 15765-4 CAN، ۲۹ بیت، ۲۵۰ کیلوبیت";
                case "A": return "SAE J1939 CAN";
                case "B": return "CAN USER1";
                case "C": return "CAN USER2";
                default: return "OBD-II";
            }
        } catch (Exception ignored) {
            return "OBD-II";
        }
    }

    private String readVin() {
        try {
            sendCommand("ATH1", 600);
            String resp = sendCommand("0902", 5000);
            sendCommand("ATH0", 600);
            String vin = parseVin(resp);
            if (vin != null && VIN_PATTERN.matcher(vin).matches()) {
                return vin;
            }
        } catch (Exception ignored) {
        }
        return null;
    }

    // ------------------------------------------------------------------
    // Polling
    // ------------------------------------------------------------------

    private void startPolling() {
        stopPolling();
        final long token = connectToken.get();
        scheduler = Executors.newSingleThreadScheduledExecutor();
        scheduler.scheduleWithFixedDelay(() -> {
            if (!running.get() || paused.get() || !pollingBusy.compareAndSet(false, true)) {
                return;
            }
            io.execute(() -> {
                try {
                    if (!running.get() || paused.get()) return;
                    for (Integer pid : new ArrayList<>(activePids)) {
                        if (!running.get() || paused.get()) return;
                        if (pid == PID_BATTERY_VOLTAGE) {
                            Double v = readBatteryVoltage();
                            if (v != null) {
                                final double val = v;
                                mainHandler.post(() -> {
                                    if (callback != null && running.get() && token == connectToken.get()) {
                                        callback.onValue(PID_BATTERY_VOLTAGE, val);
                                    }
                                });
                            }
                        } else {
                            byte[] data = queryMode01Raw(pid, 900);
                            if (data == null) continue;
                            Double val = decodePid(pid, data);
                            if (val == null) continue;
                            final double v = val;
                            mainHandler.post(() -> {
                                if (callback != null && running.get() && token == connectToken.get()) {
                                    callback.onValue(pid, v);
                                }
                            });
                        }
                    }
                } catch (Exception e) {
                    if (running.get()) {
                        handleLostConnection();
                    }
                } finally {
                    pollingBusy.set(false);
                }
            });
        }, 0, 200, TimeUnit.MILLISECONDS);
    }

    private void stopPolling() {
        if (scheduler != null) {
            scheduler.shutdownNow();
            scheduler = null;
        }
    }

    private void handleLostConnection() {
        if (running.compareAndSet(true, false)) {
            stopPolling();
            closeSocket();
            mainHandler.post(() -> {
                if (callback != null) callback.onDisconnected();
            });
        }
    }

    public void disconnect() {
        connectToken.incrementAndGet();
        boolean wasRunning = running.compareAndSet(true, false);
        stopPolling();
        io.execute(() -> {
            closeSocket();
            if (wasRunning) {
                mainHandler.post(() -> {
                    if (callback != null) callback.onDisconnected();
                });
            }
        });
    }

    public void shutdown() {
        connectToken.incrementAndGet();
        running.set(false);
        stopPolling();
        closeSocket();
        io.shutdownNow();
    }

    // ------------------------------------------------------------------
    // DTC read / clear
    // ------------------------------------------------------------------

    public void readCodes(CodesCallback cb) {
        paused.set(true);
        io.execute(() -> {
            try {
                if (!running.get()) {
                    mainHandler.post(() -> cb.onError("ارتباط با دانگل برقرار نیست."));
                    return;
                }
                try {
                    String resp = sendCommand("03", 5000);
                    String upper = resp.toUpperCase(Locale.US);
                    if (upper.contains("UNABLE TO CONNECT") || upper.contains("BUS ERROR")
                            || upper.contains("CAN ERROR") || upper.contains("STOPPED")
                            || upper.contains("FB ERROR") || upper.contains("DATA ERROR")) {
                        mainHandler.post(() -> cb.onError("ارتباط با ECU برقرار نشد. سوئیچ خودرو را باز کنید و دوباره تلاش کنید."));
                        return;
                    }
                    List<String> codes = parseDtcResponse(resp);
                    mainHandler.post(() -> cb.onCodes(codes));
                } catch (Exception e) {
                    String msg = friendlyError(e);
                    mainHandler.post(() -> cb.onError(msg));
                }
            } finally {
                paused.set(false);
            }
        });
    }

    public void clearCodes(ClearCallback cb) {
        paused.set(true);
        io.execute(() -> {
            try {
                if (!running.get()) {
                    mainHandler.post(() -> cb.onResult(false, "ارتباط با دانگل برقرار نیست."));
                    return;
                }
                try {
                    String resp = sendCommand("04", 5000);
                    String upper = resp.toUpperCase(Locale.US);
                    boolean ok = upper.replace(" ", "").contains("44");
                    if (upper.contains("UNABLE TO CONNECT") || upper.contains("BUS ERROR")
                            || upper.contains("CAN ERROR") || upper.contains("STOPPED")) {
                        mainHandler.post(() -> cb.onResult(false, "ارتباط با ECU برقرار نشد. سوئیچ خودرو را باز کنید و دوباره تلاش کنید."));
                        return;
                    }
                    if (ok) {
                        sleep(350);
                        mainHandler.post(() -> cb.onResult(true, "کدهای خطا با موفقیت از ECU پاک شدند."));
                    } else {
                        mainHandler.post(() -> cb.onResult(false, "ECU درخواست پاک کردن کدها را نپذیرفت. سوئیچ را باز و دوباره تلاش کنید."));
                    }
                } catch (Exception e) {
                    String msg = friendlyError(e);
                    mainHandler.post(() -> cb.onResult(false, msg));
                }
            } finally {
                paused.set(false);
            }
        });
    }

    /**
     * Reads stored (mode 03), pending (mode 07) and permanent (mode 0A) codes.
     * Pending/permanent are best-effort: adapters or ECUs that do not support
     * them simply return an empty list.
     */
    public void readAllCodes(DtcReportCallback cb) {
        paused.set(true);
        io.execute(() -> {
            try {
                if (!running.get()) {
                    mainHandler.post(() -> cb.onError("ارتباط با دانگل برقرار نیست."));
                    return;
                }
                DtcReport report = new DtcReport();
                try {
                    String storedResp = sendCommand("03", 5000);
                    if (isLinkError(storedResp)) {
                        mainHandler.post(() -> cb.onError("ارتباط با ECU برقرار نشد. سوئیچ خودرو را باز کنید و دوباره تلاش کنید."));
                        return;
                    }
                    report.stored.addAll(parseDtcResponse(storedResp, 0x43));
                } catch (Exception e) {
                    String msg = friendlyError(e);
                    mainHandler.post(() -> cb.onError(msg));
                    return;
                }
                report.pending.addAll(parseDtcResponse(safeCommand("07", 4000), 0x47));
                report.permanent.addAll(parseDtcResponse(safeCommand("0A", 4000), 0x4A));
                mainHandler.post(() -> cb.onReport(report));
            } catch (Exception e) {
                String msg = friendlyError(e);
                mainHandler.post(() -> cb.onError(msg));
            } finally {
                paused.set(false);
            }
        });
    }

    /** Reads the freeze-frame snapshot (mode 02, frame 0); null when none is stored. */
    public void readFreezeFrame(FreezeFrameCallback cb) {
        paused.set(true);
        io.execute(() -> {
            try {
                if (!running.get()) {
                    mainHandler.post(() -> cb.onResult(null));
                    return;
                }
                byte[] dtcData = parseMode02(safeCommand("020200", 4000), 0x02);
                if (dtcData == null || dtcData.length < 2) {
                    mainHandler.post(() -> cb.onResult(null));
                    return;
                }
                int a = dtcData[0] & 0xFF;
                int b = dtcData[1] & 0xFF;
                if (a == 0 && b == 0) {
                    mainHandler.post(() -> cb.onResult(null));
                    return;
                }
                FreezeFrame frame = new FreezeFrame();
                frame.dtc = decodeDtc(a, b);
                int[] pids = {0x04, 0x05, 0x0B, 0x0C, 0x0D, 0x0F, 0x11};
                for (int pid : pids) {
                    byte[] d = parseMode02(safeCommand(String.format(Locale.US, "02%02X00", pid), 3000), pid);
                    if (d == null) continue;
                    Double v = decodePid(pid, d);
                    if (v != null) frame.values.put(pid, v);
                }
                mainHandler.post(() -> cb.onResult(frame));
            } catch (Exception e) {
                mainHandler.post(() -> cb.onResult(null));
            } finally {
                paused.set(false);
            }
        });
    }

    private static boolean isLinkError(String resp) {
        String upper = resp == null ? "" : resp.toUpperCase(Locale.US);
        return upper.contains("UNABLE TO CONNECT") || upper.contains("BUS ERROR")
                || upper.contains("CAN ERROR") || upper.contains("STOPPED")
                || upper.contains("FB ERROR") || upper.contains("DATA ERROR");
    }

    // ------------------------------------------------------------------
    // Low level I/O
    // ------------------------------------------------------------------

    private String sendCommand(String cmd, long timeoutMs) throws IOException {
        if (output == null || input == null || socket == null) {
            throw new IOException("not_connected");
        }
        drainInput();
        Log.d(TAG, "TX " + cmd);
        addLog("→ " + cmd);
        output.write((cmd + "\r").getBytes(StandardCharsets.US_ASCII));
        output.flush();
        String response = readResponse(timeoutMs);
        String compact = response.replace("\r", " ").replace("\n", " ").trim();
        if (compact.length() > 300) compact = compact.substring(0, 300) + "…";
        Log.d(TAG, "RX " + response.replace("\r", "\\r").replace("\n", "\\n"));
        addLog("← " + (compact.isEmpty() ? "(بدون پاسخ)" : compact));
        return response;
    }

    private void drainInput() {
        synchronized (rxLock) {
            rxBuffer.setLength(0);
        }
    }

    private void startReader() {
        final InputStream in = input;
        if (in == null) return;
        readerActive = true;
        final int generation = ++readerGeneration;
        synchronized (rxLock) {
            rxBuffer.setLength(0);
        }
        Thread reader = new Thread(() -> {
            byte[] buf = new byte[512];
            try {
                while (readerActive && generation == readerGeneration) {
                    int n = in.read(buf);
                    if (n < 0) break;
                    if (n > 0 && readerActive && generation == readerGeneration) {
                        synchronized (rxLock) {
                            rxBuffer.append(new String(buf, 0, n, StandardCharsets.US_ASCII));
                            rxLock.notifyAll();
                        }
                    }
                }
            } catch (IOException e) {
                Log.d(TAG, "reader stopped: " + e.getMessage());
            } finally {
                synchronized (rxLock) {
                    rxLock.notifyAll();
                }
                if (readerActive && generation == readerGeneration) {
                    readerActive = false;
                    if (running.get()) {
                        handleLostConnection();
                    }
                }
            }
        }, "ParsDiag-ELM-reader");
        reader.setDaemon(true);
        reader.start();
    }

    private String readResponse(long timeoutMs) throws IOException {
        long deadline = System.currentTimeMillis() + timeoutMs;
        synchronized (rxLock) {
            while (true) {
                int prompt = rxBuffer.indexOf(">");
                if (prompt >= 0) {
                    String result = rxBuffer.substring(0, prompt);
                    rxBuffer.delete(0, prompt + 1);
                    return result;
                }
                long remaining = deadline - System.currentTimeMillis();
                if (remaining <= 0) {
                    String result = rxBuffer.toString();
                    rxBuffer.setLength(0);
                    return result;
                }
                try {
                    rxLock.wait(Math.min(remaining, 100));
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    break;
                }
                if (!readerActive && rxBuffer.indexOf(">") < 0) {
                    String result = rxBuffer.toString();
                    rxBuffer.setLength(0);
                    return result;
                }
            }
        }
        return "";
    }

    private byte[] queryMode01Raw(int pid, long timeoutMs) {
        try {
            String resp = sendCommand(String.format(Locale.US, "01%02X", pid), timeoutMs);
            return parseMode01(resp, pid);
        } catch (Exception e) {
            if (running.get()) {
                String msg = e.getMessage();
                if ("closed".equals(msg) || "not_connected".equals(msg)) {
                    handleLostConnection();
                }
            }
            return null;
        }
    }

    private Double readBatteryVoltage() {
        try {
            String resp = sendCommand("ATRV", 700);
            Matcher m = VOLTAGE_PATTERN.matcher(resp);
            if (m.find()) {
                double v = Double.parseDouble(m.group(1));
                if (v > 3.0 && v < 30.0) return v;
            }
        } catch (Exception ignored) {
        }
        return null;
    }

    private void closeSocket() {
        stopPolling();
        readerActive = false;
        readerGeneration++;
        synchronized (rxLock) {
            rxBuffer.setLength(0);
            rxLock.notifyAll();
        }
        input = null;
        output = null;
        if (socket != null) {
            closeQuietly(socket);
            socket = null;
        }
    }

    private static void closeQuietly(BluetoothSocket ignored) {
        try {
            if (ignored != null) ignored.close();
        } catch (Exception ignoredEx) {
        }
    }

    private static void sleep(long ms) {
        try {
            Thread.sleep(ms);
        } catch (InterruptedException ignored) {
            Thread.currentThread().interrupt();
        }
    }

    private static String friendlyError(Exception e) {
        String msg = e.getMessage() == null ? "" : e.getMessage();
        if (e instanceof SecurityException) {
            return "دسترسی بلوتوث داده نشده است. لطفاً دسترسی «دستگاه‌های نزدیک» را برای برنامه فعال کنید.";
        }
        if ("no_ecu".equals(msg)) {
            return "دانگل به گوشی وصل شد، اما ECU خودرو به هیچ‌یک از پروتکل‌های OBD-II پاسخ نداد. "
                    + "سوئیچ را باز کنید، از محکم بودن دانگل در پریز مطمئن شوید و دوباره تلاش کنید. "
                    + "اگر با برنامه دیگری (مثل Torque) هم وصل نشد، مشکل از دانگل یا ناسازگاری خودرو با OBD-II است.";
        }
        if ("no_adapter".equals(msg)) {
            return "دانگل به دستورات پاسخ نداد. مطمئن شوید دستگاه درست انتخاب شده و دانگل سالم است.";
        }
        if (msg.contains("read failed") || msg.contains("socket") || msg.contains("closed")) {
            return "اتصال به دانگل برقرار نشد. مطمئن شوید دانگل روشن است، جفت شده و در محدوده بلوتوث قرار دارد.";
        }
        return "اتصال به دانگل برقرار نشد. لطفاً اتصال دانگل و باز بودن سوئیچ خودرو را بررسی کنید و دوباره تلاش کنید.";
    }

    // ------------------------------------------------------------------
    // Parsing helpers
    // ------------------------------------------------------------------

    private static List<List<Integer>> parseHexLines(String resp) {
        List<List<Integer>> lines = new ArrayList<>();
        if (resp == null) return lines;
        String[] rawLines = resp.split("[\\r\\n]+");
        for (String raw : rawLines) {
            String s = raw.trim().toUpperCase(Locale.US);
            if (s.isEmpty()) continue;
            // ELM may print "SEARCHING..." or "BUS INIT: ..." on the same line
            s = s.replace("SEARCHING...", "").replace("SEARCHING", "").trim();
            if (s.isEmpty()) continue;
            int colon = s.indexOf(':');
            if (colon >= 0 && colon <= 4) {
                s = s.substring(colon + 1).trim();
            }
            if (s.isEmpty()) continue;
            String[] parts = s.split("\\s+");
            List<Integer> vals = new ArrayList<>();
            boolean ok = true;

            // Some adapters ignore "spaces on" and answer with one compact hex string,
            // e.g. "4100BE3FA813". Split even-length tokens into bytes as a fallback.
            if (parts.length == 1 && parts[0].matches("[0-9A-F]{4,}") && parts[0].length() % 2 == 0) {
                String compact = parts[0];
                for (int i = 0; i + 1 < compact.length(); i += 2) {
                    vals.add(Integer.parseInt(compact.substring(i, i + 2), 16));
                }
            } else {
                for (int i = 0; i < parts.length; i++) {
                    String p = parts[i];
                    if (p.matches("[0-9A-F]{2}")) {
                        vals.add(Integer.parseInt(p, 16));
                    } else if (i == 0 && p.matches("[0-9A-F]{3,8}")) {
                        // CAN header token (e.g. 7E8) - ignore
                    } else if (p.matches("[0-9A-F]{4,}") && p.length() % 2 == 0) {
                        for (int j = 0; j + 1 < p.length(); j += 2) {
                            vals.add(Integer.parseInt(p.substring(j, j + 2), 16));
                        }
                    } else {
                        ok = false;
                        break;
                    }
                }
            }
            if (ok && !vals.isEmpty()) lines.add(vals);
        }
        return lines;
    }

    static byte[] parseMode01(String resp, int pid) {
        for (List<Integer> line : parseHexLines(resp)) {
            for (int i = 0; i + 1 < line.size(); i++) {
                if (line.get(i) == 0x41 && line.get(i + 1) == pid) {
                    int start = i + 2;
                    int len = line.size() - start;
                    if (len <= 0) return new byte[0];
                    byte[] data = new byte[len];
                    for (int j = 0; j < len; j++) {
                        data[j] = (byte) (int) line.get(start + j);
                    }
                    return data;
                }
            }
        }
        return null;
    }

    /** Mode 01 PID 01: MIL status, stored DTC count and readiness monitors. */
    static Readiness parseReadiness(String resp) {
        byte[] d = parseMode01(resp, 0x01);
        if (d == null || d.length < 4) return null;
        Readiness r = new Readiness();
        int a = d[0] & 0xFF;
        int b = d[1] & 0xFF;
        int c = d[2] & 0xFF;
        int e = d[3] & 0xFF;
        r.milOn = (a & 0x80) != 0;
        r.dtcCount = a & 0x7F;

        addMonitor(r, "نقص احتراق (Misfire)", (b & 0x01) != 0, (c & 0x01) != 0);
        addMonitor(r, "سیستم سوخت", (b & 0x02) != 0, (c & 0x02) != 0);
        addMonitor(r, "اجزای جامع", (b & 0x04) != 0, (c & 0x04) != 0);
        addMonitor(r, "کاتالیست", (b & 0x08) != 0, (c & 0x08) != 0);
        addMonitor(r, "کاتالیست گرم‌شونده", (b & 0x10) != 0, (c & 0x10) != 0);
        addMonitor(r, "EVAP", (b & 0x20) != 0, (c & 0x20) != 0);
        addMonitor(r, "هوای ثانویه", (b & 0x40) != 0, (c & 0x40) != 0);
        addMonitor(r, "مبرد A/C", (b & 0x80) != 0, (c & 0x80) != 0);
        addMonitor(r, "سنسور اکسیژن", (e & 0x01) != 0, (e & 0x10) != 0);
        addMonitor(r, "هیتر سنسور اکسیژن", (e & 0x02) != 0, (e & 0x20) != 0);
        addMonitor(r, "EGR", (e & 0x04) != 0, (e & 0x40) != 0);
        return r;
    }

    private static void addMonitor(Readiness r, String name, boolean supported, boolean incomplete) {
        if (!supported) return;
        if (incomplete) {
            r.notReady.add(name);
        } else {
            r.ready.add(name);
        }
    }

    /** Mode 02 response: 42 <pid> <frame> <data...> */
    static byte[] parseMode02(String resp, int pid) {
        for (List<Integer> line : parseHexLines(resp)) {
            for (int i = 0; i + 2 < line.size(); i++) {
                if (line.get(i) == 0x42 && line.get(i + 1) == pid) {
                    int start = i + 3; // skip mode, pid and frame number
                    if (start >= line.size()) return new byte[0];
                    byte[] data = new byte[line.size() - start];
                    for (int j = 0; j < data.length; j++) {
                        data[j] = (byte) (int) line.get(start + j);
                    }
                    return data;
                }
            }
        }
        return null;
    }

    static void parseSupported(byte[] data, int base, Set<Integer> out) {
        if (data == null || data.length < 4) return;
        for (int i = 0; i < 32; i++) {
            int b = data[i / 8] & 0xFF;
            int bit = (b >> (7 - (i % 8))) & 1;
            if (bit == 1) {
                int pid = base + 1 + i;
                out.add(pid);
            }
        }
    }

    public static Double decodePid(int pid, byte[] d) {
        if (d == null) return null;
        try {
            switch (pid) {
                case 0x04: return d.length >= 1 ? (d[0] & 0xFF) * 100.0 / 255.0 : null;      // engine load %
                case 0x05: return d.length >= 1 ? (d[0] & 0xFF) - 40.0 : null;                // coolant °C
                case 0x06: return d.length >= 1 ? ((d[0] & 0xFF) - 128.0) * 100.0 / 128.0 : null; // STFT bank 1 %
                case 0x07: return d.length >= 1 ? ((d[0] & 0xFF) - 128.0) * 100.0 / 128.0 : null; // LTFT bank 1 %
                case 0x08: return d.length >= 1 ? ((d[0] & 0xFF) - 128.0) * 100.0 / 128.0 : null; // STFT bank 2 %
                case 0x09: return d.length >= 1 ? ((d[0] & 0xFF) - 128.0) * 100.0 / 128.0 : null; // LTFT bank 2 %
                case 0x0A: return d.length >= 1 ? (d[0] & 0xFF) * 3.0 : null;                 // fuel pressure kPa
                case 0x0B: return d.length >= 1 ? (double) (d[0] & 0xFF) : null;              // intake manifold kPa
                case 0x0C: return d.length >= 2 ? ((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) / 4.0 : null; // RPM
                case 0x0D: return d.length >= 1 ? (double) (d[0] & 0xFF) : null;              // speed km/h
                case 0x0E: return d.length >= 1 ? (d[0] & 0xFF) / 2.0 - 64.0 : null;          // timing advance °
                case 0x13: case 0x14: case 0x15: case 0x16: case 0x17:
                case 0x18: case 0x19: case 0x1A: case 0x1B:
                    return d.length >= 1 ? (d[0] & 0xFF) / 200.0 : null;                        // O2 sensor voltage V
                case 0x0F: return d.length >= 1 ? (d[0] & 0xFF) - 40.0 : null;                // intake air °C
                case 0x10: return d.length >= 2 ? ((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) / 100.0 : null; // MAF g/s
                case 0x11: return d.length >= 1 ? (d[0] & 0xFF) * 100.0 / 255.0 : null;       // throttle %
                case 0x1F: return d.length >= 2 ? ((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) : null; // run time s
                case 0x21: return d.length >= 2 ? ((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) : null; // dist MIL km
                case 0x23: return d.length >= 2 ? ((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) * 10.0 : null; // rail pressure kPa
                case 0x2D: return d.length >= 1 ? (d[0] & 0xFF) * 100.0 / 255.0 : null;       // EGR %
                case 0x2E: return d.length >= 1 ? (d[0] & 0xFF) * 100.0 / 255.0 : null;       // evap purge %
                case 0x2F: return d.length >= 1 ? (d[0] & 0xFF) * 100.0 / 255.0 : null;       // fuel level %
                case 0x30: return d.length >= 1 ? (double) (d[0] & 0xFF) : null;              // warm-ups since clear
                case 0x32: return d.length >= 2 ? (((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) / 4.0 - 8192.0) : null; // evap pressure Pa
                case 0x3C: return d.length >= 2 ? (((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) / 10.0 - 40.0) : null; // catalyst temp °C
                case 0x31: return d.length >= 2 ? ((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) : null; // dist since clear km
                case 0x33: return d.length >= 1 ? (double) (d[0] & 0xFF) : null;              // barometric kPa
                case 0x42: return d.length >= 2 ? ((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) / 1000.0 : null; // module voltage V
                case 0x43: return d.length >= 2 ? ((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) * 100.0 / 255.0 : null; // abs load %
                case 0x45: return d.length >= 1 ? (d[0] & 0xFF) * 100.0 / 255.0 : null;       // relative throttle %
                case 0x53: return d.length >= 2 ? ((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) / 200.0 : null; // abs evap pressure kPa
                case 0x46: return d.length >= 1 ? (d[0] & 0xFF) - 40.0 : null;                // ambient °C
                case 0x5C: return d.length >= 1 ? (d[0] & 0xFF) - 40.0 : null;                // oil temp °C
                case 0x5E: return d.length >= 2 ? ((d[0] & 0xFF) * 256.0 + (d[1] & 0xFF)) / 20.0 : null; // fuel rate L/h
                default: return null;
            }
        } catch (Exception e) {
            return null;
        }
    }

    public static List<String> parseDtcResponse(String resp) {
        return parseDtcResponse(resp, 0x43);
    }

    static List<String> parseDtcResponse(String resp, int modeByte) {
        LinkedHashSet<String> codes = new LinkedHashSet<>();
        List<Integer> payload = new ArrayList<>();
        for (List<Integer> line : parseHexLines(resp)) {
            if (line.isEmpty()) continue;
            int start = 0;
            if (line.get(0) != modeByte && line.size() > 1 && line.get(1) == modeByte) {
                // CAN line that still contains the ISO-TP length byte ("7E8 06 43 ...")
                start = 1;
            }
            if (line.get(start) == modeByte) {
                // New response (possibly a second ECU): flush previous payload
                appendDtcPairs(payload, codes);
                payload.clear();
                payload.addAll(line.subList(start + 1, line.size()));
            } else if (!payload.isEmpty()) {
                // Continuation line of a multi-line (ISO-TP) response
                payload.addAll(line);
            }
        }
        appendDtcPairs(payload, codes);
        return new ArrayList<>(codes);
    }

    private static void appendDtcPairs(List<Integer> payload, Set<String> codes) {
        for (int i = 0; i + 1 < payload.size(); i += 2) {
            int a = payload.get(i) & 0xFF;
            int b = payload.get(i + 1) & 0xFF;
            if (a == 0 && b == 0) continue;
            codes.add(decodeDtc(a, b));
        }
    }

    public static String decodeDtc(int a, int b) {
        char[] sys = {'P', 'C', 'B', 'U'};
        char letter = sys[(a >> 6) & 0x03];
        int d1 = (a >> 4) & 0x03;
        int d2 = a & 0x0F;
        int d3 = (b >> 4) & 0x0F;
        int d4 = b & 0x0F;
        return String.format(Locale.US, "%c%d%X%X%X", letter, d1, d2, d3, d4);
    }

    public static String parseVin(String resp) {
        // Group frames by CAN header (if headers are present)
        Map<String, List<int[]>> groups = new LinkedHashMap<>();
        List<int[]> headerless = new ArrayList<>();
        for (String raw : resp.split("[\\r\\n]+")) {
            String s = raw.trim().toUpperCase(Locale.US);
            if (s.isEmpty()) continue;
            String[] parts = s.split("\\s+");
            List<Integer> vals = new ArrayList<>();
            String header = null;
            boolean ok = true;
            for (int i = 0; i < parts.length; i++) {
                String p = parts[i];
                if (p.matches("[0-9A-F]{2}")) {
                    vals.add(Integer.parseInt(p, 16));
                } else if (i == 0 && p.matches("[0-9A-F]{3,8}")) {
                    header = p;
                } else {
                    ok = false;
                    break;
                }
            }
            if (!ok || vals.isEmpty()) continue;
            int[] arr = new int[vals.size()];
            for (int i = 0; i < arr.length; i++) arr[i] = vals.get(i);
            if (header != null) {
                groups.computeIfAbsent(header, k -> new ArrayList<>()).add(arr);
            } else {
                headerless.add(arr);
            }
        }

        for (List<int[]> frames : groups.values()) {
            String vin = extractVinFromFrames(frames);
            if (vin != null) return vin;
        }
        if (!headerless.isEmpty()) {
            // K-line / ISO 9141 style responses may still contain a 3 byte ECU header when ATH1 is on:
            // "48 6B 10 49 02 01 ..." -> strip the 3 byte header before ISO-TP parsing
            List<int[]> normalized = new ArrayList<>();
            for (int[] f : headerless) {
                if (f.length > 5 && f[0] != 0x49 && f[3] == 0x49 && f[4] == 0x02) {
                    int[] nf = new int[f.length - 3];
                    System.arraycopy(f, 3, nf, 0, nf.length);
                    normalized.add(nf);
                } else {
                    normalized.add(f);
                }
            }
            String vin = extractVinFromFrames(normalized);
            if (vin != null) return vin;
        }
        // Fallback: scan raw tokens for ASCII VIN after 49 02
        List<Integer> all = new ArrayList<>();
        for (List<int[]> frames : groups.values()) {
            for (int[] f : frames) for (int b : f) all.add(b);
        }
        for (int[] f : headerless) for (int b : f) all.add(b);
        String vin = extractAsciiAfterVinMarker(all);
        return vin;
    }

    private static String extractVinFromFrames(List<int[]> frames) {
        StringBuilder payload = new StringBuilder();
        List<Integer> payloadBytes = new ArrayList<>();
        boolean multiFrameStarted = false;
        int expectedLen = -1;

        for (int[] frame : frames) {
            if (frame.length == 0) continue;
            int pci = frame[0];
            int type = (pci >> 4) & 0x0F;
            if (type == 0) {
                // single frame
                int len = pci & 0x0F;
                for (int i = 1; i < frame.length && i - 1 < len; i++) payloadBytes.add(frame[i]);
                break;
            } else if (type == 1) {
                // first frame
                if (frame.length < 2) continue;
                expectedLen = ((pci & 0x0F) << 8) | (frame[1] & 0xFF);
                for (int i = 2; i < frame.length; i++) payloadBytes.add(frame[i]);
                multiFrameStarted = true;
            } else if (type == 2 && multiFrameStarted) {
                for (int i = 1; i < frame.length; i++) payloadBytes.add(frame[i]);
            }
            if (expectedLen > 0 && payloadBytes.size() >= expectedLen) break;
        }
        if (payloadBytes.isEmpty()) {
            for (int[] frame : frames) for (int b : frame) payloadBytes.add(b);
        }
        if (expectedLen > 0 && payloadBytes.size() > expectedLen) {
            payloadBytes = payloadBytes.subList(0, expectedLen);
        }
        return extractAsciiAfterVinMarker(payloadBytes);
    }

    private static String extractAsciiAfterVinMarker(List<Integer> bytes) {
        StringBuilder sb = new StringBuilder();
        boolean collecting = false;
        int i = 0;
        while (i < bytes.size() && sb.length() < 17) {
            int b = bytes.get(i);
            if (i + 1 < bytes.size() && b == 0x49 && bytes.get(i + 1) == 0x02) {
                collecting = true;
                i += 2;
                // Skip ISO-TP frame index / count bytes (0x00..0x05)
                while (i < bytes.size() && bytes.get(i) >= 0x00 && bytes.get(i) <= 0x05) i++;
                continue;
            }
            if (collecting) {
                if (b >= 0x30 && b <= 0x39) {
                    sb.append((char) b);
                    i++;
                    continue;
                }
                if (b >= 0x41 && b <= 0x5A) {
                    sb.append((char) b);
                    i++;
                    continue;
                }
                if (b >= 0x61 && b <= 0x7A) {
                    sb.append((char) (b - 32));
                    i++;
                    continue;
                }
                collecting = false;
            }
            i++;
        }
        if (sb.length() == 17) {
            String vin = sb.toString();
            if (VIN_PATTERN.matcher(vin).matches()) return vin;
        }
        return null;
    }
}
