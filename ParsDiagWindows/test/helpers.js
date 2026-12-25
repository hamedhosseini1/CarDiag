'use strict';
const path = require('node:path');
const fs = require('node:fs');

function loadCore() {
  const dir = path.join(__dirname, '..', 'renderer', 'js');
  for (const f of ['protocol.js', 'formatters.js', 'dtc-bank.js', 'pids.js', 'simulator.js', 'transports.js', 'client.js']) {
    delete require.cache[require.resolve(path.join(dir, f))];
    require(path.join(dir, f));
  }
  return globalThis.CD;
}

function loadDtcBank() {
  const CD = loadCore();
  const text = fs.readFileSync(path.join(__dirname, '..', 'renderer', 'data', 'codes_fa.properties'), 'utf8');
  return CD.DtcBank.fromText(text);
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitFor(cond, timeoutMs, label) {
  const deadline = Date.now() + (timeoutMs || 5000);
  while (Date.now() < deadline) {
    if (cond()) return true;
    await sleep(15);
  }
  throw new Error('waitFor timed out: ' + (label || ''));
}

module.exports = { loadCore, loadDtcBank, sleep, waitFor };
