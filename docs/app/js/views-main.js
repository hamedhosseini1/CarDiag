(function (root) {
  'use strict';
  const CD = root.CD;
  const E = CD.esc, I = CD.icon, F = CD.FaFormat, V = (CD.Views = CD.Views || {});
  const Charts = CD.Charts;

  function samplesOf(st, pid) {
    return (st.history && st.history[pid]) || [];
  }

  // MARK: - Shared blocks

  V.sparkHTML = function (pid, samples) {
    return `<svg class="spark" viewBox="0 0 84 28" width="84" height="28" aria-hidden="true">${Charts.sparkInner(samples, pid)}</svg>`;
  };

  V.readyItems = function (r) {
    return (r.ready || []).map((text) => ({ text, ready: true }))
      .concat((r.notReady || []).map((text) => ({ text, ready: false })));
  };

  V.readinessBlock = function (st, mode) {
    const r = st.readiness;
    let inner;
    if (!r) {
      inner = `<p class="muted" style="margin:0;font-size:12.5px">${mode === 'codes'
        ? 'پس از اتصال به خودرو، وضعیت آمادگی مانیتورها اینجا نمایش داده می‌شود.'
        : 'در حال خواندن وضعیت آمادگی از ECU…'}</p>`;
    } else {
      const items = V.readyItems(r);
      if (!items.length) {
        inner = `<p class="muted" style="margin:0;font-size:12.5px">این خودرو مانیتور آلایندگی قابل خواندن گزارش نکرد.</p>`;
      } else {
        const note = mode === 'codes' && r.notReady.length
          ? `<p class="frame-desc" style="margin-bottom:10px">برای عبور از آزمون آلایندگی (معاینه فنی)، خودرو را در شرایط استاندارد (چرخهٔ رانندگی ترکیبی شهری و بزرگراهی) حرکت دهید تا همهٔ مانیتورها آماده شوند.</p>`
          : '';
        const ready = items.filter((i) => i.ready).map((i) => `<span class="mon-chip ready">${I('check', 13)} ${E(i.text)}</span>`).join('');
        const notReady = items.filter((i) => !i.ready).map((i) => `<span class="mon-chip notready">${I('activity', 13)} ${E(i.text)}</span>`).join('');
        inner = `${note}<div class="ready-cols">
            <div><h4>آماده (${F.num(items.filter((i) => i.ready).length)})</h4><div class="ready-chips">${ready || '<span class="mon-chip none">موردی نیست</span>'}</div></div>
            <div><h4>ناآماده (${F.num(items.filter((i) => !i.ready).length)})</h4><div class="ready-chips">${notReady || '<span class="mon-chip ready">' + I('check', 13) + ' همه آماده‌اند</span>'}</div></div>
          </div>`;
      }
    }
    return `<section class="card readiness-card">
      <div class="card-head">
        <div class="card-title">${I('leaf', 18)} ${mode === 'codes' ? 'وضعیت آمادگی مانیتورها و چراغ چک' : 'وضعیت آمادگی مانیتورهای آلایندگی'}</div>
        ${r && mode === 'codes' ? `<span class="pill ${r.milOn ? 'pill-red' : 'pill-green'}">${r.milOn ? 'چراغ چک: روشن' : 'چراغ چک: خاموش'}</span>` : ''}
        ${r && mode !== 'codes' ? `<span class="pill ${r.notReady.length ? 'pill-amber' : 'pill-green'}">${r.notReady.length ? F.num(r.notReady.length) + ' مورد ناآماده' : 'همه آماده‌اند'}</span>` : ''}
      </div>
      ${inner}
    </section>`;
  };

  // MARK: - Dashboard

  function statusHero(st) {
    const v = V.verdict(st);
    const r = st.readiness;
    const mil = r ? r.milOn : false;
    const c = V.countAll(st);
    const count = (n, cls, label, icon) => `<div><span>${label}</span><b class="${n > 0 ? cls : 'muted'}">${F.num(n)}</b></div>`;
    const subBits = [st.deviceName, st.protocolName, st.vin ? `VIN: ${st.vin}` : '', st.supported && st.supported.size ? `${F.num(st.supported.size)} PID` : ''].filter(Boolean);
    const tag = (label, val, tone) => `<span class="pill pill-${tone}">${label}: ${val}</span>`;
    return `<section class="status-card">
      <div class="status-main">
        <div class="status-verdict">
          <span class="verdict-dot ${v.tone}"></span>
          <div>
            <div class="status-title">${E(v.text)}</div>
            <div class="status-sub">${I('plug', 13)} ${E(subBits.join(' • '))}</div>
          </div>
        </div>
        <div class="status-tags">
          ${tag('چراغ چک موتور', mil ? 'روشن' : 'خاموش', mil ? 'red' : 'green')}
          ${tag('کد ذخیره‌شده', F.num(st.report ? st.report.stored.length : 0), st.report && st.report.stored.length ? 'red' : 'gray')}
          ${tag('کد در انتظار', F.num(st.report ? st.report.pending.length : 0), st.report && st.report.pending.length ? 'amber' : 'gray')}
          ${r ? tag('مانیتورهای ناآماده', F.num(r.notReady.length), r.notReady.length ? 'amber' : 'green') : ''}
          ${r ? `<span class="kv">تعداد کدهای گزارش‌شده توسط ECU: <strong>${F.num(r.dtcCount)}</strong></span>` : ''}
        </div>
        <div class="status-tags">
          <button class="btn btn-outline btn-sm" data-action="tab" data-tab="codes">${I('alert', 14)} ${st.report ? 'مشاهده کدهای خطا' : 'خواندن کدهای خطا'}</button>
        </div>
      </div>
      <div class="status-side">
        <div class="mil-box ${mil ? 'mil-on' : 'mil-off'}">
          <span class="mil-lamp">${I(mil ? 'alert' : 'check', 20)}</span>
          <div><strong>${mil ? 'چراغ چک موتور روشن است' : 'چراغ چک موتور خاموش است'}</strong><span>${r ? 'گزارش ECU در لحظه' : 'در انتظار پاسخ ECU'}</span></div>
        </div>
        <div class="code-mini">
          ${count(c.stored || 0, 'tone-red', 'ذخیره', '')}
          ${count(c.pending || 0, 'tone-amber', 'در انتظار', '')}
          ${count(c.permanent || 0, 'tone-violet', 'دائمی', '')}
        </div>
      </div>
    </section>`;
  }

  function gaugeGrid(st) {
    return `<section class="gauge-grid">${Charts.GAUGES.map((g) => {
      const val = st.values[g.pid];
      return `<div class="gauge-card ${g.cls}">
        <div class="gauge-head"><span class="gauge-ic">${I(g.icon, 16)}</span> ${g.title}</div>
        ${Charts.gaugeSVG(g, val == null ? null : val)}
        <div class="gauge-foot"><span>${F.num(g.min)}</span><span>${F.num(g.max)} ${g.unit}</span></div>
      </div>`;
    }).join('')}</section>`;
  }

  function chartCard(st) {
    const option = Charts.chartOption(st.chartPid);
    const samples = samplesOf(st, option.pid);
    const current = st.values[option.pid];
    const win = st.chartWindowSec;
    const chips = CD.ChartOptions.map((o) => `<button class="chip-btn ${o.pid === option.pid ? 'active' : ''}" data-action="chart-pid" data-pid="${o.pid}">${E(o.title)}</button>`).join('');
    const segs = [30, 60, 90].map((s) => `<button class="${s === win ? 'active' : ''}" data-action="chart-window" data-sec="${s}">${F.num(s)} ثانیه</button>`).join('');
    return `<section class="card chart-card">
      <div class="card-head" style="margin-bottom:8px">
        <div class="card-title">${I('activity', 18)} نمودار زنده <span class="chart-current" data-chart-current="${option.pid}">${current != null ? `${F.value(option.pid, current)} ${option.unit}` : ''}</span></div>
        <div class="chart-controls">
          <div class="chips" role="tablist" aria-label="پارامتر نمودار">${chips}</div>
          <div class="seg" role="group" aria-label="بازهٔ زمانی">${segs}</div>
        </div>
      </div>
      <div class="chart-body" data-chart-body>${Charts.chartSVG(option, samples, win)}</div>
      <div class="chart-foot">
        <span class="chart-live"><span class="live-dot"></span> جریان زنده از ECU</span>
        <span>${F.num(samples.length)} نمونه ذخیره‌شده</span>
      </div>
    </section>`;
  }

  function tripCard(st) {
    const t = st.trip;
    const avg = t.distanceKm > 0.05 && t.fuelLiters > 0 ? `${F.num((t.fuelLiters / t.distanceKm * 100).toFixed(1))}` : '—';
    const avgSpeed = t.movingTime > 1 ? F.num((t.distanceKm / (t.movingTime / 3600)).toFixed(0)) : F.num(0);
    const tile = (label, icon, attr, html) => `<div class="trip-tile">
        <div class="t-label">${I(icon, 14)} ${label}</div>
        <b data-trip="${attr}">${html}</b>
      </div>`;
    return `<section class="card trip-card">
      <div class="card-head" style="margin-bottom:2px"><div class="card-title">${I('car', 18)} کامپیوتر سفر <span class="muted" style="font-size:11.5px;font-weight:500">— محاسبه از دادهٔ زندهٔ خودرو</span></div>
        <button class="link-btn" data-action="reset-trip">${I('refresh', 13)} صفر کردن سفر</button></div>
      <div class="trip-grid">
        ${tile('مسافت طی‌شده', 'car', 'distance', `${F.num(t.distanceKm.toFixed(1))} <small>km</small>`)}
        ${tile('زمان سفر', 'activity', 'time', F.duration(t.time))}
        ${tile('میانگین سرعت', 'gauge', 'avgspeed', `${avgSpeed} <small>km/h</small>`)}
        ${tile('سوخت مصرف‌شده', 'fuel', 'fuel', `${F.num(t.fuelLiters.toFixed(2))} <small>L</small>`)}
        ${tile('مصرف میانگین', 'drop', 'per100', `${avg} <small>L/100km</small>`)}
      </div>
    </section>`;
  }

  function categoryCard(st, cat) {
    const rows = cat.pids.map((def) => {
      const val = st.values[def.pid];
      const unit = CD.PidCatalog.unit(def.pid) || def.unit || '';
      const samples = samplesOf(st, def.pid);
      return `<div class="pid-row">
        <div class="pid-name"><span class="pid-dot d-${cat.id}"></span><span>${E(def.name)}</span></div>
        <span class="pid-spark" data-spark="${def.pid}">${V.sparkHTML(def.pid, samples)}</span>
        <div class="pid-val"><b data-pid-value="${def.pid}">${val == null ? '—' : F.value(def.pid, val)}</b>${unit ? `<span class="unit">${E(unit)}</span>` : ''}</div>
      </div>`;
    }).join('');
    return `<section class="card cat-card">
      <div class="cat-head">
        <span class="cat-ic cat-${cat.id}">${I(cat.icon, 18)}</span>
        <h3>${E(cat.title)}</h3>
        <span class="cat-count">${F.num(cat.pids.length)} پارامتر</span>
      </div>
      <div class="pid-rows">${rows}</div>
    </section>`;
  }

  function categoriesSection(st) {
    const cats = CD.PidCatalog.availableCategories(st.supported);
    if (!cats.length) return '';
    let h1 = 0, h2 = 0;
    const col1 = [], col2 = [];
    for (const c of cats) {
      const h = c.pids.length * 46 + 62;
      if (h1 <= h2) { col1.push(c); h1 += h; } else { col2.push(c); h2 += h; }
    }
    const renderCol = (list) => `<div class="cat-col">${list.map((c) => categoryCard(st, c)).join('')}</div>`;
    return `<div class="section-title"><h2>پارامترهای خودرو</h2><span class="sub">فقط پارامترهای پشتیبانی‌شده توسط ECU شما نمایش داده می‌شوند</span></div>
      <div class="cat-grid">${renderCol(col1)}${renderCol(col2)}</div>`;
  }

  V.dashboard = function (st) {
    return `<div class="page">
      ${statusHero(st)}
      ${gaugeGrid(st)}
      ${chartCard(st)}
      ${tripCard(st)}
      ${categoriesSection(st)}
      ${V.readinessBlock(st, 'dashboard')}
      <div class="app-foot">داده‌ها مستقیماً از ECU خودرو خوانده می‌شوند • برای مشاهدهٔ همهٔ پاسخ‌های دانگل، «لاگ تشخیصی» را باز کنید.</div>
    </div>`;
  };

  // MARK: - Codes tab

  function dtcCard(code, desc) {
    return `<div class="dtc-card">
      <span class="dtc-code ltr">${E(code)}</span>
      <span class="dtc-desc">${E(desc)}</span>
      <span class="dtc-sys">${E(CD.DtcBank.systemLabel(code))}</span>
    </div>`;
  }

  function dtcSection(kind, title, mode, icon, desc, codes, emptyText, bank) {
    const body = codes && codes.length
      ? `<div class="dtc-list">${codes.map((c) => dtcCard(c, bank.describe(c))).join('')}</div>`
      : `<div class="empty-state">${I('check', 16)} ${E(emptyText)}</div>`;
    return `<section class="card dtc-section ${kind}">
      <div class="dtc-section-head">
        <h3>${I(icon, 17)} ${title} <span class="mode-tag">${mode}</span></h3>
        <span class="dtc-section-count">${F.num(codes ? codes.length : 0)} کد</span>
      </div>
      <p class="dtc-section-sub">${desc}</p>
      ${body}
    </section>`;
  }

  function freezeCard(frame) {
    const order = [0x04, 0x05, 0x0B, 0x0C, 0x0D, 0x0F, 0x11];
    const keys = order.filter((p) => frame.values && frame.values[p] != null);
    if (!keys.length) return '';
    return `<section class="card freeze-card">
      <div class="card-head">
        <div class="card-title">${I('thermo', 18)} داده‌های لحظهٔ ثبت خطا (Freeze Frame)</div>
        <span class="dtc-pill">${E(frame.dtc)}</span>
      </div>
      <p class="frame-desc">وضعیت خودرو در لحظه‌ای که کد خطای <b class="ltr">${E(frame.dtc)}</b> ثبت شده است:</p>
      <div class="frame-grid">${keys.map((p) => `<div class="frame-tile"><span>${E(CD.PidCatalog.name(p))}</span><b>${F.value(p, frame.values[p])}</b> <small>${E(CD.PidCatalog.unit(p))}</small></div>`).join('')}</div>
    </section>`;
  }

  V.codes = function (st) {
    const r = st.report;
    const hasClearable = !!(r && ((r.stored && r.stored.length) || (r.pending && r.pending.length)));
    let sub = 'خواندن، توضیح فارسی و پاک کردن کدهای خطا';
    if (st.lastCodesRead) sub = `آخرین خواندن: ${F.num(st.lastCodesRead.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }))} • ECU: ${st.protocolName || '—'}`;
    const busy = st.codesLoading || st.clearing;
    const errorBanner = st.codesError ? `<div class="banner error">${I('alert', 20)}<div style="flex:1"><div class="banner-title">خواندن یا پاک کردن کدها ناموفق بود</div><p>${E(st.codesError)}</p></div></div>` : '';

    let content;
    if (st.codesLoading && !r) {
      content = `<div class="card loading-state"><span class="spinner"></span><span>در حال خواندن کدهای خطا از ECU…</span></div>
        ${V.readinessBlock(st, 'codes')}`;
    } else if (r) {
      const tile = (cls, icon, title, desc, n) => `<div class="sum-tile ${cls}">
          <span class="sum-ic">${I(icon, 21)}</span>
          <div class="sum-info"><div class="sum-label">${title}</div><div class="sum-desc">${desc}</div></div>
          <span class="sum-num" style="${n > 0 ? '' : 'color:#94A3B8'}">${F.num(n)}</span>
        </div>`;
      content = `${errorBanner}
        <div class="code-summary">
          ${tile('red', 'alert', 'کدهای ذخیره‌شده', 'Stored — چراغ چک را روشن می‌کنند', r.stored.length)}
          ${tile('amber', 'activity', 'کدهای در انتظار', 'Pending — در یک چرخهٔ رانندگی تأیید می‌شوند', r.pending.length)}
          ${tile('violet', 'info', 'کدهای دائمی', 'Permanent — تا رفع کامل مشکل باقی می‌مانند', r.permanent.length)}
        </div>
        ${dtcSection('stored', 'کدهای ذخیره‌شده (Stored)', 'Mode 03', 'alert', 'کدهایی که ECU در حافظهٔ اصلی نگه داشته و معمولاً چراغ چک موتور را روشن می‌کنند.', r.stored, 'هیچ کد خطای ذخیره‌شده‌ای وجود ندارد.', st.dtcBank)}
        ${dtcSection('pending', 'کدهای در انتظار (Pending)', 'Mode 07', 'activity', 'کدهایی که در یک چرخهٔ رانندگی رخ داده‌اند و پس از تکرار در چرخهٔ بعدی به کد ذخیره‌شده تبدیل می‌شوند.', r.pending, 'کد در انتظاری ثبت نشده است.', st.dtcBank)}
        ${dtcSection('permanent', 'کدهای دائمی (Permanent)', 'Mode 0A', 'info', 'کدهایی که تا رفع واقعی مشکل در حافظهٔ دائمی ECU باقی می‌مانند و با پاک کردن کدها حذف نمی‌شوند.', r.permanent, 'کد دائمی ثبت نشده است.', st.dtcBank)}
        ${st.freezeFrame ? freezeCard(st.freezeFrame) : ''}
        ${V.readinessBlock(st, 'codes')}`;
    } else {
      content = `${errorBanner}
        <div class="card loading-state" style="padding:34px 24px">
          <span class="sum-ic" style="background:var(--cyan-soft);color:var(--cyan-dark);width:62px;height:62px;border-radius:18px">${I('alert', 28)}</span>
          <strong style="font-size:16px;color:var(--ink)">هنوز کد خطایی خوانده نشده است</strong>
          <p style="margin:0;max-width:560px;text-align:center;line-height:1.95;font-size:12.5px;color:var(--muted)">با زدن دکمهٔ «خواندن کدها»، برنامه کدهای ذخیره‌شده (Stored)، در انتظار (Pending) و دائمی (Permanent) را از ECU می‌خواند، توضیح فارسی هر کد را نشان می‌دهد و در صورت وجود، داده‌های لحظهٔ ثبت خطا (Freeze Frame) را نیز می‌خواند.</p>
          <button class="btn btn-primary" data-action="read-codes">${I('refresh', 16)} خواندن کدهای خطا</button>
        </div>
        ${V.readinessBlock(st, 'codes')}`;
    }

    return `<div class="page">
      <div class="page-head">
        <div><h1 class="page-title">کدهای خطا</h1><p class="page-sub">${E(sub)}</p></div>
        <div class="page-actions">
          ${st.clearing ? `<span class="muted" style="display:inline-flex;align-items:center;gap:8px;font-size:12px"><span class="spinner" style="width:16px;height:16px;border-width:2px"></span> در حال پاک کردن…</span>` : ''}
          <button class="btn btn-outline" data-action="read-codes" ${busy ? 'disabled' : ''}>${I('refresh', 16)} ${st.codesLoading ? 'در حال خواندن…' : 'خواندن کدها'}</button>
          <button class="btn btn-danger" data-action="ask-clear" ${(busy || !hasClearable) ? 'disabled' : ''}>${I('trash', 16)} پاک کردن کدها</button>
        </div>
      </div>
      ${content}
      <div class="app-foot">پاک کردن کدها راه‌حل نیست؛ ابتدا علت هر کد را برطرف کنید. کدهای دائمی (Permanent) با فرمان پاک کردن حذف نمی‌شوند.</div>
    </div>`;
  };

  // MARK: - Modals

  V.modal = function (st) {
    if (!st.modal) return '';
    if (st.modal === 'log') {
      const log = (st.trafficLog || '').trim();
      return `<div class="modal-backdrop" data-backdrop="1">
        <div class="modal modal-log" role="dialog" aria-modal="true" aria-label="لاگ تشخیصی">
          <div class="modal-head">
            <div><h3>${I('activity', 19)} لاگ تشخیصی</h3><p>همهٔ دستورها و پاسخ‌های رد و بدل‌شده میان ParsDiag و دانگل ELM327 (برای عیب‌یابی اتصال)</p></div>
            <button class="modal-close" data-action="close-modal" aria-label="بستن">${I('close', 18)}</button>
          </div>
          <div class="log-body" id="log-body">${log ? `<pre id="log-pre">${E(log)}</pre>` : `<div class="log-empty">هنوز ترافیکی ثبت نشده است. پس از تلاش برای اتصال، دستورهای AT و پاسخ‌های دانگل اینجا نمایش داده می‌شوند.</div>`}</div>
          <div class="modal-foot">
            <button class="btn btn-ghost btn-sm" data-action="clear-log">${I('trash', 14)} پاک کردن لاگ</button>
            <span class="spacer"></span>
            <div class="foot-actions">
              <button class="btn btn-outline" data-action="copy-log">${I('copy', 15)} کپی لاگ</button>
              <button class="btn btn-primary" data-action="close-modal">${I('check', 15)} بستن</button>
            </div>
          </div>
        </div>
      </div>`;
    }
    if (st.modal === 'settings') {
      const sel = (id, cur, opts) => `<select class="input select" data-setting="${id}">${opts.map(([v, t]) => `<option value="${v}" ${String(cur) === String(v) ? 'selected' : ''}>${t}</option>`).join('')}</select>`;
      const feats = [
        ['gauge', 'داشبورد زنده و گیج‌های گرافیکی'],
        ['activity', 'نمودار لحظه‌ای با بازهٔ زمانی'],
        ['alert', 'خواندن و پاک کردن کدهای خطا'],
        ['car', 'کامپیوتر سفر و مصرف سوخت'],
        ['copy', 'لاگ تشخیصی کامل فرمان‌ها و پاسخ‌ها'],
        ['plug', 'بلوتوث کلاسیک، BLE، وای‌فای و حالت نمایشی'],
      ];
      return `<div class="modal-backdrop" data-backdrop="1">
        <div class="modal modal-settings" role="dialog" aria-modal="true" aria-label="تنظیمات">
          <div class="modal-head">
            <div><h3>${I('settings', 19)} تنظیمات</h3><p>تنظیمات نمایش و ارتباط — روی همین رایانه ذخیره می‌شوند</p></div>
            <button class="modal-close" data-action="close-modal" aria-label="بستن">${I('close', 18)}</button>
          </div>
          <div class="modal-body">
            <div class="about-box">
              <img src="assets/icon.png" alt="" />
              <div><h3>ParsDiag <span class="pill pill-cyan" style="margin-inline-start:5px">نسخهٔ ${F.num(st.version || '1.0.0')} وب‌اپ</span></h3>
              <p>دستیار تشخیصی OBD-II فارسی برای دانگل‌های استاندارد ELM327 • مجوز GPL-3.0</p></div>
            </div>
            <div class="about-feats" style="margin-bottom:6px">
              ${feats.map(([ic, t]) => `<div class="about-feat">${I(ic, 16)} <span>${t}</span></div>`).join('')}
            </div>
            <div class="setting-row">
              <div><h4>بازهٔ زمانی پیش‌فرض نمودار</h4><p>مقدار اولیهٔ محور زمان در نمودار زندهٔ داشبورد</p></div>
              ${sel('chartWindow', st.chartWindowSec, [[30, '۳۰ ثانیه'], [60, '۶۰ ثانیه'], [90, '۹۰ ثانیه']])}
            </div>
            <div class="setting-row">
              <div><h4>سرعت پیش‌فرض پورت سریال</h4><p>برای دانگل‌های بلوتوث کلاسیک معمولاً ۳۸۴۰۰ kbps کافی است</p></div>
              ${sel('baud', st.serial.baudRate, [[38400, '۳۸۴۰۰ baud'], [115200, '۱۱۵۲۰۰ baud'], [9600, '۹۶۰۰ baud']])}
            </div>
            <div class="setting-row">
              <div><h4>پروتکل ذخیره‌شدهٔ خودرو</h4><p>در اتصال بعدی، اول با همین پروتکل (${st.lastWorkingProtocolLabel || 'بدون ذخیره'}) ارتباط برقرار می‌شود</p></div>
              <button class="btn btn-outline btn-sm" data-action="reset-protocol">${I('refresh', 14)} پاک کردن پروتکل ذخیره‌شده</button>
            </div>
            <p class="hint" style="margin:10px 2px 0">این برنامه هیچ داده‌ای را به اینترنت ارسال نمی‌کند؛ همهٔ پردازش‌ها روی همین دستگاه انجام می‌شود. ParsDiag نرم‌افزار آزاد است (GPL-3.0) و بدون هیچ ضمانتی ارائه می‌شود.</p>
          </div>
          <div class="modal-foot">
            <span class="spacer"></span>
            <div class="foot-actions"><button class="btn btn-primary" data-action="close-modal">${I('check', 15)} بستن</button></div>
          </div>
        </div>
      </div>`;
    }
    if (st.modal === 'confirm-clear') {
      return `<div class="modal-backdrop" data-backdrop="1">
        <div class="modal modal-confirm" role="dialog" aria-modal="true" aria-label="پاک کردن کدهای خطا">
          <div class="confirm-body">
            <span class="confirm-icon">${I('trash', 22)}</span>
            <div>
              <h3>پاک کردن کدهای خطا؟</h3>
              <p>آیا مطمئن هستید؟ با این کار کدهای خطای ذخیره‌شده و در انتظار از حافظهٔ ECU پاک می‌شوند و چراغ چک خاموش می‌شود. اطلاعات لحظهٔ ثبت خطا (Freeze Frame) نیز از بین می‌رود. برای رفع واقعی مشکل، ابتدا علت هر کد را برطرف کنید.</p>
              <ul>
                <li>${I('info', 14)} کدهای دائمی (Permanent) با این فرمان حذف نمی‌شوند.</li>
                <li>${I('info', 14)} پس از پاک کردن، ممکن است کدها تا چند چرخهٔ رانندگی برنگردند.</li>
                <li>${I('info', 14)} اگر علت خطا رفع نشده باشد، کدها دوباره ثبت می‌شوند.</li>
              </ul>
            </div>
          </div>
          <div class="confirm-foot">
            <button class="btn btn-ghost" data-action="close-modal">انصراف</button>
            <button class="btn btn-danger" data-action="confirm-clear">${I('trash', 15)} بله، پاک کن</button>
          </div>
        </div>
      </div>`;
    }
    return '';
  };

  V.toasts = function (st) {
    return (st.toasts || []).map((t) => `<div class="toast ${t.ok ? 'ok' : 'err'}">${I(t.ok ? 'check' : 'alert', 16)} ${E(t.text)}</div>`).join('');
  };

  V.chrome = function (st) {
    const header = V.header(st);
    let body;
    if (st.view === 'connecting') body = V.connectingPage(st);
    else if (st.view === 'connected') body = st.tab === 'codes' ? V.codes(st) : V.dashboard(st);
    else body = V.connectPage(st);
    return { header, body };
  };
})(typeof window !== 'undefined' ? window : globalThis);
