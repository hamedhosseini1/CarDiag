'use strict';
// ParsDiag for Windows — Electron main process.
// Owns the window, the WiFi TCP bridge, Web Serial / Web Bluetooth device choosers
// (forwarded to the in-app Persian UI) and snapshot capture for the screenshot tool.

const { app, BrowserWindow, Menu, ipcMain, session, shell } = require('electron');
const path = require('node:path');
const fs = require('node:fs');
const net = require('node:net');
const pkg = require('./package.json');

const SNAPSHOT = process.env.PARSDIAG_SNAPSHOT === '1';
const SNAPSHOT_DIR = process.env.PARSDIAG_SNAPSHOT_DIR || path.join(__dirname, 'screenshots');

let mainWindow = null;

// ---------------------------------------------------------------------------
// Pending serial / Bluetooth chooser requests (one at a time)
// ---------------------------------------------------------------------------

let serialPending = null; // { callback, webContents, ports: [] }
let btPending = null;     // { callback, devices: [] }

function mapSerialPort(p) {
  return {
    portId: String(p.portId || ''),
    portName: String(p.portName || ''),
    displayName: String(p.displayName || ''),
    vendorId: p.vendorId || '',
    productId: p.productId || '',
    serialNumber: p.serialNumber || '',
    usbDriverName: p.usbDriverName || '',
  };
}

function mapBluetoothDevice(d) {
  return { deviceId: String(d.deviceId || ''), deviceName: String(d.deviceName || '') };
}

function installDeviceChooserHandlers(ses, win) {
  // --- Web Serial (classic Bluetooth SPP COM port, USB serial) ---
  ses.on('select-serial-port', (event, portList, webContents, callback) => {
    event.preventDefault();
    if (serialPending) {
      const old = serialPending.callback;
      serialPending = null;
      try { old(''); } catch (e) { /* ignore */ }
    }
    const ports = portList.map(mapSerialPort);
    serialPending = { callback, webContents, ports };
    if (!webContents.isDestroyed()) webContents.send('serial:ports', ports);
  });
  ses.on('serial-port-added', (_event, port) => {
    if (!serialPending) return;
    const mapped = mapSerialPort(port);
    if (!serialPending.ports.some((p) => p.portId === mapped.portId)) serialPending.ports.push(mapped);
    if (!serialPending.webContents.isDestroyed()) serialPending.webContents.send('serial:ports', serialPending.ports);
  });
  ses.on('serial-port-removed', (_event, port) => {
    if (!serialPending) return;
    serialPending.ports = serialPending.ports.filter((p) => p.portId !== port.portId);
    if (!serialPending.webContents.isDestroyed()) serialPending.webContents.send('serial:ports', serialPending.ports);
  });

  // --- Web Bluetooth (BLE ELM327 dongles) ---
  // Chromium fires this event repeatedly while it keeps scanning; every firing carries the
  // latest accumulated deviceList and a fresh callback. We forward the list to the app UI.
  win.webContents.on('select-bluetooth-device', (event, deviceList, callback) => {
    event.preventDefault();
    const devices = deviceList.map(mapBluetoothDevice).filter((d) => d.deviceId);
    btPending = { callback, devices };
    if (!win.isDestroyed()) win.webContents.send('bluetooth:devices', devices);
  });
}

function installPermissionHandlers(ses) {
  const allowed = new Set(['serial', 'bluetooth', 'usb', 'hid', 'fullscreen', 'clipboard-sanitized-write', 'media']);
  ses.setPermissionRequestHandler((_wc, permission, callback) => {
    callback(allowed.has(permission));
  });
  ses.setPermissionCheckHandler((_wc, permission) => allowed.has(permission));
  ses.setDevicePermissionHandler((details) => ['serial', 'bluetooth', 'usb', 'hid'].includes(details.deviceType));
}

// ---------------------------------------------------------------------------
// IPC: device chooser replies, WiFi TCP bridge, snapshots
// ---------------------------------------------------------------------------

function installIpcHandlers() {
  ipcMain.on('serial:choose', (_event, portId) => {
    if (!serialPending) return;
    const { callback } = serialPending;
    serialPending = null;
    try { callback(String(portId || '')); } catch (e) { /* ignore */ }
  });
  ipcMain.on('serial:cancel', () => {
    if (!serialPending) return;
    const { callback } = serialPending;
    serialPending = null;
    try { callback(''); } catch (e) { /* ignore */ }
  });

  ipcMain.on('bluetooth:choose', (_event, deviceId) => {
    if (!btPending) return;
    const { callback } = btPending;
    btPending = null;
    try { callback(String(deviceId || '')); } catch (e) { /* ignore */ }
  });
  ipcMain.on('bluetooth:cancel', () => {
    if (!btPending) return;
    const { callback } = btPending;
    btPending = null;
    try { callback(''); } catch (e) { /* ignore */ }
  });

  // --- WiFi ELM327: a plain TCP socket kept in the main process ---
  ipcMain.handle('wifi:connect', (event, payload) => new Promise((resolve, reject) => {
    const host = String((payload && payload.host) || '').trim();
    const port = parseInt(payload && payload.port, 10);
    if (!host || !(port > 0 && port < 65536)) {
      reject(new Error('نشانی IP یا شمارهٔ پورت نامعتبر است.'));
      return;
    }
    const id = 'wifi-' + Date.now().toString(36) + '-' + Math.floor(Math.random() * 1e6).toString(36);
    const sender = event.sender;
    const socket = net.createConnection({ host, port });
    let settled = false;
    const timer = setTimeout(() => {
      if (settled) return;
      settled = true;
      wifiSessions.delete(id);
      try { socket.destroy(); } catch (e) { /* ignore */ }
      reject(new Error('timeout'));
    }, 8000);

    const entry = { socket, sender };
    socket.setNoDelay(true);

    socket.once('connect', () => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      wifiSessions.set(id, entry);
      resolve({ id });
    });
    socket.on('data', (buf) => {
      if (!sender.isDestroyed()) sender.send('wifi:data', { id, data: buf.toString('latin1') });
    });
    socket.on('error', (err) => {
      clearTimeout(timer);
      const message = (err && err.message) ? err.message : String(err || 'socket_error');
      if (!settled) {
        settled = true;
        reject(new Error(message));
        return;
      }
      if (!sender.isDestroyed()) sender.send('wifi:error', { id, message });
    });
    socket.on('close', () => {
      clearTimeout(timer);
      wifiSessions.delete(id);
      if (!sender.isDestroyed()) sender.send('wifi:closed', { id });
    });
  }));

  ipcMain.on('wifi:write', (_event, payload) => {
    const entry = wifiSessions.get(payload && payload.id);
    if (!entry) return;
    try { entry.socket.write(String(payload.data), 'latin1'); } catch (e) { /* ignore */ }
  });

  ipcMain.on('wifi:close', (_event, payload) => {
    const id = payload && payload.id;
    const entry = wifiSessions.get(id);
    if (!entry) return;
    wifiSessions.delete(id);
    try { entry.socket.destroy(); } catch (e) { /* ignore */ }
  });

  // --- Snapshot capture (dev screenshot tool) ---
  ipcMain.handle('snapshot:capture', async (event, name) => {
    if (!SNAPSHOT) return null;
    const safe = String(name || 'shot').replace(/[^a-zA-Z0-9_\-]/g, '_');
    const image = await event.sender.capturePage();
    fs.mkdirSync(SNAPSHOT_DIR, { recursive: true });
    const file = path.join(SNAPSHOT_DIR, safe + '.png');
    fs.writeFileSync(file, image.toPNG());
    return file;
  });
  ipcMain.on('snapshot:done', () => {
    if (!SNAPSHOT) return;
    setTimeout(() => app.quit(), 250);
  });
}

const wifiSessions = new Map();

// ---------------------------------------------------------------------------
// Window
// ---------------------------------------------------------------------------

function buildMenu() {
  if (process.platform !== 'darwin') {
    Menu.setApplicationMenu(null);
    return;
  }
  // On macOS keep a minimal menu so copy/paste, reload and devtools shortcuts work in dev.
  const template = [
    { role: 'appMenu' },
    { role: 'editMenu' },
    {
      label: 'View',
      submenu: [
        { role: 'reload' },
        { role: 'forceReload' },
        { role: 'toggleDevTools' },
        { type: 'separator' },
        { role: 'togglefullscreen' },
      ],
    },
    { role: 'windowMenu' },
  ];
  Menu.setApplicationMenu(Menu.buildFromTemplate(template));
}

function createWindow() {
  const win = new BrowserWindow({
    width: 1280,
    height: 860,
    useContentSize: true,
    minWidth: 1024,
    minHeight: 660,
    show: false,
    title: 'ParsDiag',
    backgroundColor: '#0B3B60',
    autoHideMenuBar: true,
    icon: path.join(__dirname, 'renderer', 'assets', 'icon.png'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false,
      spellcheck: false,
      backgroundThrottling: false,
    },
  });
  mainWindow = win;

  win.once('ready-to-show', () => {
    win.show();
    if (SNAPSHOT) win.focus();
  });

  // External links (if any are ever added) open in the system browser, never in the app.
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (/^https?:\/\//i.test(url)) shell.openExternal(url);
    return { action: 'deny' };
  });

  installDeviceChooserHandlers(win.webContents.session, win);

  // Allow Ctrl+Shift+I / F12 in development (packaged builds keep devtools available via shortcut too).
  win.webContents.on('before-input-event', (event, input) => {
    const devtools = (input.key === 'F12') || (input.control && input.shift && input.key.toLowerCase() === 'i');
    if (input.type === 'keyDown' && devtools) {
      win.webContents.toggleDevTools();
      event.preventDefault();
    }
  });

  const query = SNAPSHOT ? { snapshot: '1' } : {};
  win.loadFile(path.join(__dirname, 'renderer', 'index.html'), { query });

  win.on('closed', () => {
    if (mainWindow === win) mainWindow = null;
  });
}

// ---------------------------------------------------------------------------
// App lifecycle
// ---------------------------------------------------------------------------

if (process.platform === 'win32') app.setAppUserModelId('com.parsdiag.windows');

const gotLock = app.requestSingleInstanceLock();
if (!gotLock) {
  app.quit();
} else {
  app.on('second-instance', () => {
    if (mainWindow) {
      if (mainWindow.isMinimized()) mainWindow.restore();
      mainWindow.focus();
    }
  });

  app.whenReady().then(() => {
    const ses = session.defaultSession;
    installPermissionHandlers(ses);
    installIpcHandlers();
    buildMenu();
    createWindow();

    app.on('activate', () => {
      if (BrowserWindow.getAllWindows().length === 0) createWindow();
    });
  });

  app.on('window-all-closed', () => {
    for (const entry of wifiSessions.values()) {
      try { entry.socket.destroy(); } catch (e) { /* ignore */ }
    }
    wifiSessions.clear();
    try { app.clearRecentDocuments(); } catch (e) { /* ignore */ }
    if (process.platform !== 'darwin') app.quit();
  });
}

// Keep the linter quiet about unused `pkg` if it is not referenced elsewhere.
void pkg;
