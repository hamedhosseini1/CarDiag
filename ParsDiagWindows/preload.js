'use strict';
// ParsDiag for Windows — context-isolated bridge between the renderer and the main process.

const { contextBridge, ipcRenderer } = require('electron');
const path = require('node:path');
const fs = require('node:fs');
const pkg = require('./package.json');

function on(channel, cb) {
  if (typeof cb !== 'function') return () => {};
  const listener = (_event, payload) => cb(payload);
  ipcRenderer.on(channel, listener);
  return () => ipcRenderer.removeListener(channel, listener);
}

function readDtcText() {
  try {
    return fs.readFileSync(path.join(__dirname, 'renderer', 'data', 'codes_fa.properties'), 'utf8');
  } catch (e) {
    return '';
  }
}

contextBridge.exposeInMainWorld('parsdiag', {
  isElectron: true,
  platform: process.platform,
  version: pkg.version,
  snapshot: process.env.PARSDIAG_SNAPSHOT === '1',
  snapshotDevices: process.env.PARSDIAG_SNAPSHOT_DEVICES === '1',
  readDtcText,

  wifi: {
    connect: (host, port) => ipcRenderer.invoke('wifi:connect', { host, port }),
    write: (id, data) => ipcRenderer.send('wifi:write', { id, data }),
    close: (id) => ipcRenderer.send('wifi:close', { id }),
    onData: (cb) => on('wifi:data', cb),
    onClosed: (cb) => on('wifi:closed', cb),
    onError: (cb) => on('wifi:error', cb),
  },

  serial: {
    onPorts: (cb) => on('serial:ports', cb),
    choose: (portId) => ipcRenderer.send('serial:choose', String(portId || '')),
    cancel: () => ipcRenderer.send('serial:cancel'),
  },

  bluetooth: {
    onDevices: (cb) => on('bluetooth:devices', cb),
    choose: (id) => ipcRenderer.send('bluetooth:choose', String(id || '')),
    cancel: () => ipcRenderer.send('bluetooth:cancel'),
  },

  snapshotCapture: (name) => ipcRenderer.invoke('snapshot:capture', name),
  snapshotDone: () => ipcRenderer.send('snapshot:done'),
});
