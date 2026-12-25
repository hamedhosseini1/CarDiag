(function (root) {
  'use strict';
  const CD = (root.CD = root.CD || {});

  /// Battery voltage is not a standard OBD PID; it is read with the adapter's ATRV command.
  const PID_BATTERY_VOLTAGE = -1;

  function def(pid, name, unit) { return { pid, name, unit }; }

  /// The parameter catalog shown on the dashboard, mirroring the Android/Mac app.
  const categories = [
    { id: 'engine', title: 'موتور و احتراق', icon: 'wrench', pids: [
      def(0x0C, 'دور موتور', 'RPM'),
      def(0x04, 'بار موتور', '٪'),
      def(0x05, 'دمای مایع خنک‌کننده', '°C'),
      def(0x11, 'وضعیت دریچه گاز', '٪'),
      def(0x0E, 'زمان جرقه (Advance)', '°'),
      def(0x43, 'بار مطلق موتور', '٪'),
      def(0x45, 'دریچه گاز نسبی', '٪'),
      def(0x5C, 'دمای روغن موتور', '°C'),
      def(0x1F, 'زمان روشن بودن موتور', ''),
      def(0x30, 'تعداد گرم شدن از آخرین پاک‌سازی', ''),
    ] },
    { id: 'air', title: 'هوا و تنفس', icon: 'wind', pids: [
      def(0x0B, 'فشار منیفولد هوا', 'kPa'),
      def(0x0F, 'دمای هوای ورودی', '°C'),
      def(0x10, 'دبی هوای ورودی (MAF)', 'g/s'),
      def(0x33, 'فشار هوا (بارومتریک)', 'kPa'),
      def(0x46, 'دمای محیط', '°C'),
    ] },
    { id: 'emission', title: 'آلایندگی و سنسور اکسیژن', icon: 'leaf', pids: [
      def(0x3C, 'دمای کاتالیست', '°C'),
      def(0x2D, 'بازخورد EGR', '٪'),
      def(0x13, 'ولتاژ سنسور اکسیژن ۱', 'V'),
      def(0x14, 'ولتاژ سنسور اکسیژن ۲', 'V'),
      def(0x15, 'ولتاژ سنسور اکسیژن ۳', 'V'),
      def(0x16, 'ولتاژ سنسور اکسیژن ۴', 'V'),
      def(0x17, 'ولتاژ سنسور اکسیژن ۵', 'V'),
      def(0x18, 'ولتاژ سنسور اکسیژن ۶', 'V'),
      def(0x19, 'ولتاژ سنسور اکسیژن ۷', 'V'),
      def(0x1A, 'ولتاژ سنسور اکسیژن ۸', 'V'),
      def(0x1B, 'ولتاژ سنسور اکسیژن ۹', 'V'),
      def(0x32, 'فشار مخزن EVAP', 'Pa'),
      def(0x53, 'فشار مطلق EVAP', 'kPa'),
    ] },
    { id: 'fuel', title: 'سوخت', icon: 'fuel', pids: [
      def(0x0A, 'فشار سوخت', 'kPa'),
      def(0x23, 'فشار ریل سوخت', 'kPa'),
      def(0x2F, 'سطح سوخت', '٪'),
      def(0x5E, 'نرخ مصرف سوخت', 'L/h'),
      def(0x2E, 'تصفیه کانیستر EVAP', '٪'),
      def(0x06, 'تصحیح سوخت کوتاه‌مدت (بانک ۱)', '٪'),
      def(0x07, 'تصحیح سوخت بلندمدت (بانک ۱)', '٪'),
      def(0x08, 'تصحیح سوخت کوتاه‌مدت (بانک ۲)', '٪'),
      def(0x09, 'تصحیح سوخت بلندمدت (بانک ۲)', '٪'),
    ] },
    { id: 'electrical', title: 'برق و باتری', icon: 'bolt', pids: [
      def(PID_BATTERY_VOLTAGE, 'ولتاژ باتری', 'V'),
      def(0x42, 'ولتاژ ماژول', 'V'),
    ] },
    { id: 'trip', title: 'سفر و مسافت', icon: 'car', pids: [
      def(0x0D, 'سرعت خودرو', 'km/h'),
      def(0x31, 'مسافت از آخرین پاک‌سازی', 'km'),
      def(0x21, 'مسافت با چراغ چک روشن', 'km'),
    ] },
  ];

  const requestedSet = new Set();
  const requestedPids = [];
  function addRequested(p) { if (!requestedSet.has(p)) { requestedSet.add(p); requestedPids.push(p); } }
  addRequested(PID_BATTERY_VOLTAGE);
  for (const c of categories) for (const d of c.pids) addRequested(d.pid);

  function pidDef(pid) {
    for (const c of categories) {
      const found = c.pids.find((d) => d.pid === pid);
      if (found) return found;
    }
    return null;
  }

  function name(pid) {
    if (pid === PID_BATTERY_VOLTAGE) return 'ولتاژ باتری';
    switch (pid) {
      case 0x0C: return 'دور موتور';
      case 0x0D: return 'سرعت خودرو';
      case 0x05: return 'دمای مایع خنک‌کننده';
      case 0x04: return 'بار موتور';
      case 0x0B: return 'فشار منیفولد هوا';
      case 0x0F: return 'دمای هوای ورودی';
      case 0x11: return 'وضعیت دریچه گاز';
      default: {
        const d = pidDef(pid);
        if (d) return d.name;
        return 'PID ' + (pid & 0xFF).toString(16).toUpperCase().padStart(2, '0');
      }
    }
  }

  function unit(pid) {
    if (pid === PID_BATTERY_VOLTAGE) return 'V';
    switch (pid) {
      case 0x0C: return 'RPM';
      case 0x0D: return 'km/h';
      case 0x05: case 0x0F: return '°C';
      case 0x04: case 0x11: return '٪';
      case 0x0B: return 'kPa';
      default: {
        const d = pidDef(pid);
        return d ? d.unit : '';
      }
    }
  }

  function availableCategories(supported) {
    const out = [];
    for (const c of categories) {
      const pids = c.pids.filter((d) => d.pid === PID_BATTERY_VOLTAGE || (supported && supported.has(d.pid)));
      if (pids.length) out.push({ id: c.id, title: c.title, icon: c.icon, pids });
    }
    return out;
  }

  const chartOptions = [
    { pid: 0x0C, title: 'دور موتور', unit: 'RPM', min: 0, max: 8000 },
    { pid: 0x0D, title: 'سرعت', unit: 'km/h', min: 0, max: 240 },
    { pid: 0x05, title: 'دمای آب', unit: '°C', min: 0, max: 140 },
    { pid: 0x04, title: 'بار موتور', unit: '٪', min: 0, max: 100 },
    { pid: 0x11, title: 'دریچه گاز', unit: '٪', min: 0, max: 100 },
    { pid: 0x0B, title: 'فشار منیفولد', unit: 'kPa', min: 0, max: 255 },
  ];

  CD.PID_BATTERY_VOLTAGE = PID_BATTERY_VOLTAGE;
  CD.PidCatalog = { categories, requestedPids, pidDef, name, unit, availableCategories };
  CD.ChartOptions = chartOptions;
})(typeof window !== 'undefined' ? window : globalThis);
