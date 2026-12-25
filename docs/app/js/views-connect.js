(function (root) {
  'use strict';
  const CD = root.CD;
  const E = CD.esc, I = CD.icon, F = CD.FaFormat, P = CD.PidCatalog;
  const V = (CD.Views = CD.Views || {});
  V.E = E; V.I = I; V.F = F; V.P = P;
  V.TRACKED = [0x0C, 0x0D, 0x05, 0x04, 0x11, 0x0B, -1];

  V.countAll = function (st) {
    const r = st.report;
    const stored = r ? r.stored.length : null;
    const pending = r ? r.pending.length : null;
    const permanent = r ? r.permanent.length : null;
    const total = r ? stored + pending : 0;
    return { stored, pending, permanent, total };
  };

  V.verdict = function (st) {
    if (st.report && (st.report.stored.length + st.report.pending.length) > 0) {
      return { text: 'اتصال برقرار است؛ کد خطا نیاز به بررسی دارد', tone: 'amber' };
    }
    if (st.report) return { text: 'اتصال سالم است؛ کد خطایی گزارش نشد', tone: 'green' };
    return { text: 'اتصال برقرار است؛ در حال خواندن کدهای خطا…', tone: 'green' };
  };

  V.stageText = function (sec) {
    if (sec <= 1) return 'باز کردن کانال ارتباطی با دانگل…';
    if (sec <= 4) return 'شناسایی دانگل ELM327…';
    if (sec <= 9) return 'جستجوی پروتکل خودرو (CAN / KWP / ISO)…';
    if (sec <= 15) return 'در حال تلاش روی پروتکل‌های جایگزین…';
    return 'خواندن اطلاعات ECU و کدهای خطا…';
  };

  // MARK: - Top bar

  V.header = function (st) {
    const connected = st.view === 'connected';
    let tabs = '';
    if (connected) {
      const c = V.countAll(st);
      const badge = c.total > 0 ? `<span class="badge">${F.num(c.total)}</span>` : '';
      tabs = `<nav class="nav-tabs" aria-label="بخش‌ها">
        <button class="nav-tab ${st.tab === 'dashboard' ? 'active' : ''}" data-action="tab" data-tab="dashboard">${I('gauge', 16)} داشبورد</button>
        <button class="nav-tab ${st.tab === 'codes' ? 'active' : ''}" data-action="tab" data-tab="codes">${I('alert', 16)} کدهای خطا${badge}</button>
      </nav>`;
    }
    let actions = '';
    if (st.view === 'connecting') {
      actions = `<span class="conn-chip connecting"><span class="dot"></span> در حال اتصال…</span>`;
    } else if (connected) {
      actions = `<span class="conn-chip ${st.isDemo ? 'demo' : ''}"><span class="dot"></span> ${st.isDemo ? 'حالت نمایشی' : 'متصل'}</span>
        <button class="top-btn" data-action="open-log" title="لاگ تشخیصی" aria-label="لاگ تشخیصی">${I('activity', 15)} <span>لاگ تشخیصی</span></button>
        <button class="icon-btn" data-action="open-settings" title="تنظیمات" aria-label="تنظیمات">${I('settings', 19)}</button>
        <button class="top-btn danger" data-action="disconnect">${I('plug', 15)} قطع اتصال</button>`;
    } else {
      actions = `<span class="conn-chip idle"><span class="dot"></span> آمادهٔ اتصال</span>`;
    }
    return `<a class="brand" href="../" title="بازگشت به صفحهٔ اصلی ParsDiag" style="text-decoration:none;color:inherit">
        <img class="brand-logo" src="assets/icon.png" alt="" />
        <div class="brand-text"><span class="brand-title">ParsDiag</span><span class="brand-sub">تشخیص هوشمند OBD-II</span></div>
      </a>
      ${tabs}
      <div class="top-spacer"></div>
      <div class="top-actions">${actions}</div>`;
  };

  // MARK: - Connect page

  function serialSection(st) {
    const s = st.serial;
    let picker = '';
    if (s.picking) {
      let body;
      if (s.ports.length) {
        body = s.ports.map((p) => {
          const name = p.displayName || p.portName || 'پورت سریال';
          const metaBits = [];
          if (p.displayName && p.portName) metaBits.push(p.portName);
          if (p.vendorId && p.productId) metaBits.push(`VID:${p.vendorId} PID:${p.productId}`);
          const meta = metaBits.join(' • ');
          return `<button class="port-row" data-action="serial-choose" data-port-id="${E(p.portId)}">
            <span class="p-main"><span class="port-name">${E(name)}</span>${meta ? `<span class="port-meta">${E(meta)}</span>` : ''}</span>
            <span class="port-pick">اتصال ${I('plug', 14)}</span>
          </button>`;
        }).join('');
      } else {
        body = `<div class="pick-note"><span class="spinner"></span> در حال دریافت فهرست پورت‌های سریال…</div>`;
      }
      picker = `<div class="pick-panel">
        <div class="pick-head"><span>پورت مربوط به دانگل را انتخاب کنید</span><button class="link-btn" data-action="serial-cancel">انصراف</button></div>
        ${body}
        <p class="hint">اگر پورت جدیدی ظاهر شد، فهرست به‌طور خودکار به‌روز می‌شود. پورت‌های USB/بلوتوث معمولاً با نام «USB Serial» یا «Standard Serial over Bluetooth link» دیده می‌شوند.</p>
      </div>`;
    }
    return `<div class="method-card featured">
      <div class="method-head">
        <div class="method-icon bt">${I('bluetooth', 24)}</div>
        <div><h3>بلوتوث کلاسیک (SPP)</h3><p class="method-sub">پیشنهادشده برای دانگل‌های ELM327 کلاسیک</p></div>
        <span class="pill pill-cyan">سازگار با دانگل شما</span>
      </div>
      <p class="method-desc">دانگل USB/سریال یا پورت مجازی بلوتوث کلاسیک را وصل کنید؛ سپس روی «انتخاب پورت سریال» بزنید و پورت مربوط به دانگل (مثل <span class="mono ltr">COM3</span> یا <span class="mono ltr">/dev/cu.*</span>) را انتخاب کنید. Web Serial در Chrome/Edge نسخهٔ دسکتاپ پشتیبانی می‌شود.</p>
      <div class="method-row">
        <label class="field-inline">سرعت پورت
          <select class="input select" id="serial-baud" aria-label="سرعت پورت سریال">
            ${[38400, 115200, 9600].map((b) => `<option value="${b}" ${s.baudRate === b ? 'selected' : ''}>${F.num(b)} baud</option>`).join('')}
          </select>
        </label>
        <span class="hint">معمولاً ${F.num(38400)} baud کافی است.</span>
      </div>
      <div class="method-actions">
        <button class="btn btn-primary" data-action="pick-serial" ${s.picking ? 'disabled' : ''}>${I('plug', 16)} ${s.picking ? 'در حال انتخاب پورت…' : 'انتخاب پورت سریال و اتصال'}</button>
      </div>
      ${picker}
      <p class="hint">اگر پورت پیدا نشد، اتصال دانگل را بررسی کنید و در صورت نیاز صفحه را دوباره بارگذاری کنید. (این مسیر برای پورت‌های سریال/USB یا بلوتوث کلاسیک با پورت مجازی است؛ دانگل‌های BLE از کارت روبه‌رو وصل می‌شوند.)</p>
    </div>`;
  }

  function wifiSection(st) {
    return `<div class="method-card">
      <div class="method-head">
        <div class="method-icon wifi">${I('wifi', 24)}</div>
        <div><h3>دانگل وای‌فای (WiFi)</h3><p class="method-sub">آداپتورهای ELM327 با رابط Wi-Fi</p></div>
        <span class="pill pill-gray">TCP</span>
      </div>
      <p class="method-desc">لپ‌تاپ را به شبکهٔ وای‌فای دانگل وصل کنید و IP و پورت آداپتور را وارد کنید. نشانی رایج: <span class="mono ltr">192.168.0.10:35000</span> یا <span class="mono ltr">192.168.4.1:35000</span>.</p>
      <div class="method-row two">
        <label class="field"><span>نشانی IP آداپتور</span><input class="input ltr" id="wifi-host" dir="ltr" value="${E(st.wifi.host)}" placeholder="192.168.0.10" spellcheck="false" autocomplete="off" /></label>
        <label class="field"><span>پورت</span><input class="input ltr" id="wifi-port" dir="ltr" value="${E(st.wifi.port)}" placeholder="35000" inputmode="numeric" spellcheck="false" autocomplete="off" /></label>
      </div>
      <p class="hint" style="color:#9A3412;background:#FFF7ED;border:1px solid #FED7AA;border-radius:10px;padding:8px 10px">اتصال مستقیم TCP به دانگل وای‌فای در مرورگر ممکن نیست؛ برای این روش از نسخهٔ نصب‌شدهٔ ParsDiag (اندروید، مک یا ویندوز) استفاده کنید. در وب‌اپ از حالت نمایشی، Web Bluetooth یا Web Serial استفاده کنید.</p>
      <div class="method-actions"><button class="btn btn-primary" data-action="connect-wifi" disabled>${I('plug', 16)} اتصال به وای‌فای (فقط نسخهٔ نصب‌شده)</button></div>
    </div>`;
  }

  function bleSection(st) {
    const b = st.ble;
    let scan = '';
    if (b.scanning) {
      const rows = b.devices.map((d) => `<button class="ble-row" data-action="ble-choose" data-id="${E(d.deviceId)}">
          <span class="port-name">${E(d.deviceName || 'دستگاه بدون نام')}</span>
          <span class="port-pick">اتصال ${I('bluetooth', 14)}</span>
        </button>`).join('');
      scan = `<div class="pick-panel">
        <div class="pick-head"><span>${b.devices.length ? 'دانگل BLE خود را انتخاب کنید' : 'در حال جستجوی دانگل‌های BLE…'}</span><button class="link-btn" data-action="ble-cancel">انصراف</button></div>
        ${b.devices.length ? `<div class="ble-list">${rows}</div>` : `<div class="pick-note"><span class="spinner"></span> دانگل را روشن و نزدیک لپ‌تاپ نگه دارید و چند ثانیه صبر کنید…</div>`}
      </div>`;
    }
    return `<div class="method-card">
      <div class="method-head">
        <div class="method-icon ble">${I('bluetooth', 24)}</div>
        <div><h3>بلوتوث کم‌مصرف (BLE)</h3><p class="method-sub">دانگل‌هایی مثل Vgate iCar Pro BLE یا Veepeak BLE</p></div>
        <span class="pill pill-violet">BLE</span>
      </div>
      <p class="method-desc">دانگل‌های کلاسیک SPP (مثل OBDII) در حالت BLE دیده نمی‌شوند و باید از «بلوتوث کلاسیک» وصل شوند. برای دانگل‌های BLE روی «جستجوی دانگل» بزنید.</p>
      <div class="method-actions"><button class="btn btn-primary" data-action="connect-ble" ${b.scanning ? 'disabled' : ''}>${I('bluetooth', 16)} ${b.scanning ? 'در حال جستجو…' : 'جستجوی دانگل BLE'}</button></div>
      ${scan}
      <p class="hint">بلوتوث دستگاه باید روشن باشد؛ مرورگر در اولین اتصال اجازهٔ دسترسی به بلوتوث را می‌خواهد (Web Bluetooth در Chrome/Edge پشتیبانی می‌شود).</p>
    </div>`;
  }

  function demoSection() {
    return `<div class="method-card">
      <div class="method-head">
        <div class="method-icon demo">${I('play', 24)}</div>
        <div><h3>حالت نمایشی</h3><p class="method-sub">بدون دانگل و خودرو</p></div>
        <span class="pill pill-green">همیشه در دسترس</span>
      </div>
      <p class="method-desc">همهٔ بخش‌های برنامه — داشبورد زنده، نمودار، کدهای خطا، قاب منجمد و لاگ تشخیصی — را با یک خودروی شبیه‌سازی‌شده امتحان کنید.</p>
      <div class="method-actions"><button class="btn btn-dark" data-action="demo">${I('play', 16)} ورود به حالت نمایشی</button></div>
    </div>`;
  }

  function savedStrip(st) {
    const s = st.savedDevice;
    if (!s) return '';
    const ic = s.kind === 'wifi' ? 'wifi' : s.kind === 'ble' ? 'bluetooth' : s.kind === 'demo' ? 'play' : 'bluetooth';
    let sub;
    if (s.kind === 'wifi') sub = `وای‌فای • ${s.host}:${s.port}`;
    else if (s.kind === 'serial') sub = `سریال/USB • ${s.portName || 'پورت سریال'} • ${F.num(s.baudRate || 38400)} baud`;
    else if (s.kind === 'ble') sub = 'بلوتوث کم‌مصرف (BLE)';
    else sub = 'خودروی شبیه‌سازی‌شده';
    return `<div class="saved-strip">
      <div class="saved-info"><span class="saved-icon">${I(ic, 20)}</span><div><strong>آخرین اتصال: ${E(s.name || '')}</strong><span>${E(sub)}</span></div></div>
      <button class="btn btn-outline btn-sm" data-action="quick-connect">${I('refresh', 14)} اتصال سریع</button>
    </div>`;
  }

  V.connectPage = function (st) {
    const banner = st.failure ? `<div class="banner error">
        ${I('alert', 20)}
        <div style="flex:1"><div class="banner-title">اتصال برقرار نشد</div><p>${E(st.failure)}</p></div>
        ${st.hasRetry ? `<div class="banner-action"><button class="btn btn-outline btn-sm" data-action="retry">${I('refresh', 14)} تلاش دوباره</button></div>` : ''}
      </div>` : '';
    return `${banner}
      <section class="connect-hero">
        <div class="hero-copy">
          <span class="hero-eyebrow">${I('gauge', 14)} تشخیص هوشمند خودرو</span>
          <h1>اتصال به خودرو</h1>
          <p>دانگل ELM327 خود را وصل کنید تا پروتکل ECU به‌صورت خودکار شناسایی شود؛ سپس داشبورد زندهٔ پارامترها، نمودار لحظه‌ای، کدهای خطا، قاب منجمد و لاگ تشخیصی را یک‌جا ببینید.</p>
          <div class="hero-steps">
            <span class="hero-step"><b>۱</b> اتصال به دانگل ELM327</span>
            <span class="hero-step"><b>۲</b> شناسایی خودکار پروتکل و ECU</span>
            <span class="hero-step"><b>۳</b> داشبورد، کدهای خطا و لاگ</span>
          </div>
        </div>
        <div class="hero-art"><span class="ring"></span><span class="ring r2"></span>${I('gauge', 78)}</div>
      </section>
      ${savedStrip(st)}
      <div class="section-head"><h2>روش اتصال</h2><span class="sub">یکی از راه‌های زیر را انتخاب کنید</span></div>
      <div class="method-grid">
        ${serialSection(st)}
        ${wifiSection(st)}
        ${bleSection(st)}
        ${demoSection()}
      </div>
      <div class="card banner info" style="margin:18px 0 0">
        ${I('info', 20)}
        <div style="flex:1"><div class="banner-title">راهنمای سریع</div>
          <p style="color:#0C4A6E">دانگل را به پریز OBD-II خودرو (زیر داشبورد) وصل کنید و سوئیچ را باز کنید. در وب‌اپ می‌توانید از حالت نمایشی، Web Serial (پورت USB/سریال) یا Web Bluetooth (دانگل BLE) استفاده کنید؛ اتصال WiFi فقط در نسخه‌های نصب‌شده ممکن است. بدون دانگل هم می‌توانید حالت نمایشی را امتحان کنید.</p>
        </div>
      </div>
      <div class="app-foot">ParsDiag ۱٫۰٫۰ • وب‌اپ • مجوز GPL-3.0 • سازگار با دانگل‌های استاندارد ELM327 نسخهٔ ۱٫۵ و ۲٫۱</div>`;
  };

  // MARK: - Connecting page

  V.connectingPage = function (st) {
    const sec = st.connectSeconds;
    const pct = Math.min(94, 8 + sec * 7);
    const lines = String(st.connectLog || '').split('\n').filter(Boolean).slice(-5);
    const logHtml = lines.length
      ? lines.map((l, i) => `<div class="ln${i < lines.length - 1 ? ' ln-dim' : ''}">${E(l)}</div>`).join('')
      : `<div class="ln ln-dim">در انتظار پاسخ دانگل…</div>`;
    return `<div class="connecting-wrap"><div class="connecting-card">
      <div class="radar"><span class="ring"></span><span class="ring r2"></span><span class="core">${I(st.isDemo ? 'play' : 'bluetooth', 34)}</span></div>
      <h2>${st.isDemo ? 'در حال آماده‌سازی خودروی نمایشی…' : 'در حال اتصال به خودرو…'}</h2>
      <p class="connect-stage" id="connect-stage">${V.stageText(sec)}</p>
      <div class="connect-progress"><div class="bar" id="connect-bar" style="width:${pct}%"></div></div>
      <p class="connect-elapsed" id="connect-elapsed">${F.num(sec)} ثانیه گذشته</p>
      <div class="connect-log" id="connect-log">${logHtml}</div>
      <button class="btn btn-outline" data-action="cancel-connect">${I('close', 16)} انصراف از اتصال</button>
    </div></div>`;
  };
})(typeof window !== 'undefined' ? window : globalThis);
