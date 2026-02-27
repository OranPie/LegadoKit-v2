import Foundation

enum JSBridgePrelude {
    static let script = #"""
(function(g) {
  if (g.__legadoBridgeReady) {
    return;
  }
  g.__legadoBridgeReady = true;

  const state = {
    kv: {},
    sourceVariable: '',
    sourceKey: '',
    sourceTag: '',
    loginInfo: '',
    loginHeader: '',
    bookVariable: '{}',
    cookieMap: {}
  };
  try {
    state.kv = parseObj(toStr(g.__swift_kv_map_json || '{}'), {});
  } catch (_) {}
  try {
    state.cookieMap = parseObj(toStr(g.__swift_cookie_map_json || '{}'), {});
  } catch (_) {}
  state.loginInfo = toStr(g.__swift_login_info || state.loginInfo);
  state.loginHeader = toStr(g.__swift_login_header || state.loginHeader);
  try {
    const headerMap = parseObj(state.loginHeader, {});
    const cookie = toStr(headerMap.Cookie || headerMap.cookie || '');
    if (cookie) {
      state.cookieMap[toStr(g.__swift_source_key || state.sourceKey)] = cookie;
    }
  } catch (_) {}
  g.__legadoBridgeState = state;
  if (typeof g.content_url === 'undefined') {
    g.content_url = '';
  }

  function toStr(v) {
    if (v === null || v === undefined) return '';
    return String(v);
  }

  function parseObj(text, fallback) {
    try {
      const parsed = JSON.parse(toStr(text));
      if (parsed && typeof parsed === 'object') return parsed;
      return fallback;
    } catch (_) {
      return fallback;
    }
  }

  function formatTime(ms) {
    const d = new Date(Number(ms) || 0);
    const pad = (n) => String(n).padStart(2, '0');
    return d.getFullYear() + '/' + pad(d.getMonth() + 1) + '/' + pad(d.getDate()) + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
  }

  function getOrCreateDeviceId() {
    const existing = toStr(state.kv.__device_id || '');
    if (existing) return existing;
    const base = toStr(g.__swift_source_key || state.sourceKey || 'legado');
    let hash = 0;
    for (let i = 0; i < base.length; i++) {
      hash = ((hash << 5) - hash + base.charCodeAt(i)) | 0;
    }
    const generated = 'swift-' + Math.abs(hash).toString(16) + '-' + Date.now().toString(16);
    state.kv.__device_id = generated;
    return generated;
  }

  g.source = (g.source && typeof g.source === 'object') ? g.source : {};
  g.source.getVariable = function() {
    if (!state.sourceVariable) {
      state.sourceVariable = toStr(g.__swift_source_variable || '');
    }
    return state.sourceVariable;
  };
  g.source.setVariable = function(v) {
    state.sourceVariable = toStr(v);
    return true;
  };
  g.source.getKey = function() {
    return toStr(g.__swift_source_key || state.sourceKey);
  };
  g.source.getTag = function() {
    return toStr(g.__swift_source_tag || state.sourceTag);
  };
  g.source.getLoginInfo = function() {
    return state.loginInfo;
  };
  g.source.putLoginInfo = function(v) {
    state.loginInfo = toStr(v);
    return true;
  };
  g.source.getLoginInfoMap = function() {
    return parseObj(state.loginInfo || '{}', {});
  };
  g.source.removeLoginInfo = function() {
    state.loginInfo = '';
    return true;
  };
  g.source.getLoginHeader = function() {
    return state.loginHeader;
  };
  g.source.getLoginHeaderMap = function() {
    return parseObj(state.loginHeader || '{}', {});
  };
  g.source.putLoginHeader = function(v) {
    state.loginHeader = toStr(v);
    try {
      const map = parseObj(state.loginHeader, {});
      const cookie = toStr(map.Cookie || map.cookie || '');
      if (cookie) {
        state.cookieMap[toStr(g.__swift_source_key || state.sourceKey)] = cookie;
      }
    } catch (_) {}
    return true;
  };
  g.source.removeLoginHeader = function() {
    delete state.cookieMap[toStr(g.__swift_source_key || state.sourceKey)];
    state.loginHeader = '';
    return true;
  };

  const bookBridgeFlag = toStr(g.__swift_enable_book_bridge);
  const enableBookBridge = !(bookBridgeFlag === '0' || bookBridgeFlag.toLowerCase() === 'false');
  if (enableBookBridge) {
    g.book = (g.book && typeof g.book === 'object') ? g.book : {};
    g.book.getVariable = function(key) {
      if (!state.bookVariable) {
        state.bookVariable = toStr(g.__swift_book_variable || '{}');
      }
      const map = parseObj(state.bookVariable, {});
      return toStr(map[toStr(key)] || '');
    };
    g.book.setUseReplaceRule = function(_) {
      return true;
    };
  } else {
    g.book = null;
  }

  g.cookie = (g.cookie && typeof g.cookie === 'object') ? g.cookie : {};
  g.cookie.getCookie = function(tag) {
    return toStr(state.cookieMap[toStr(tag)] || '');
  };
  g.cookie.getKey = function(tag, key) {
    const raw = toStr(state.cookieMap[toStr(tag)] || '');
    if (!raw || !key) return '';
    const pairs = raw.split(';');
    for (let i = 0; i < pairs.length; i++) {
      const part = pairs[i].trim();
      const idx = part.indexOf('=');
      if (idx <= 0) continue;
      const k = part.slice(0, idx).trim();
      if (k === toStr(key)) return part.slice(idx + 1).trim();
    }
    return '';
  };
  g.cookie.setCookie = function(tag, value) {
    state.cookieMap[toStr(tag)] = toStr(value);
    return true;
  };
  g.cookie.removeCookie = function(tag) {
    delete state.cookieMap[toStr(tag)];
    return true;
  };

  g.java = (g.java && typeof g.java === 'object') ? g.java : {};
  const nativeAjax = (typeof g.java.ajax === 'function') ? g.java.ajax.bind(g.java) : null;
  const nativeConnect = (typeof g.java.connect === 'function') ? g.java.connect.bind(g.java) : null;
  g.java.get = function(key) {
    return toStr(state.kv[toStr(key)] || '');
  };
  g.java.put = function(key, value) {
    state.kv[toStr(key)] = toStr(value);
    return true;
  };
  g.java.base64Encode = function(input) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
    const str = toStr(input);
    let utf8 = '';
    try {
      utf8 = encodeURIComponent(str).replace(/%([0-9A-F]{2})/g, function(_, p1) {
        return String.fromCharCode(parseInt(p1, 16));
      });
    } catch (e) {
      utf8 = str;
    }
    let out = '';
    let i = 0;
    while (i < utf8.length) {
      const c1 = utf8.charCodeAt(i++) & 0xff;
      const c2 = i < utf8.length ? (utf8.charCodeAt(i++) & 0xff) : NaN;
      const c3 = i < utf8.length ? (utf8.charCodeAt(i++) & 0xff) : NaN;
      const e1 = c1 >> 2;
      const e2 = ((c1 & 3) << 4) | ((c2 || 0) >> 4);
      const e3 = isNaN(c2) ? 64 : (((c2 & 15) << 2) | ((c3 || 0) >> 6));
      const e4 = isNaN(c3) ? 64 : (c3 & 63);
      out += chars.charAt(e1) + chars.charAt(e2) + chars.charAt(e3) + chars.charAt(e4);
    }
    return out;
  };
  g.java.hexDecodeToString = function(input) {
    const raw = toStr(input).trim();
    if (!raw) return '';

    function b64Decode(str) {
      const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
      let bits = 0;
      let bitLen = 0;
      const bytes = [];
      for (let i = 0; i < str.length; i++) {
        const ch = str.charAt(i);
        if (ch === '=') break;
        const idx = chars.indexOf(ch);
        if (idx < 0) continue;
        bits = (bits << 6) | idx;
        bitLen += 6;
        while (bitLen >= 8) {
          bitLen -= 8;
          bytes.push((bits >> bitLen) & 0xff);
          bits = bits & ((1 << bitLen) - 1);
        }
      }
      const bin = bytes.map(function(b) { return String.fromCharCode(b); }).join('');
      try {
        return decodeURIComponent(bin.split('').map(function(ch) {
          let hex = ch.charCodeAt(0).toString(16);
          if (hex.length < 2) hex = '0' + hex;
          return '%' + hex;
        }).join(''));
      } catch (e) {
        return bin;
      }
    }

    if (raw.startsWith('data:')) {
      const comma = raw.indexOf(',');
      if (comma > 0) {
        const meta = raw.slice(0, comma).toLowerCase();
        let payload = raw.slice(comma + 1);
        const opt = payload.indexOf(',{');
        if (opt > 0) payload = payload.slice(0, opt);
        if (meta.indexOf(';base64') >= 0) {
          const decoded = b64Decode(payload);
          state.kv.__last_hex_decoded_preview = decoded.slice(0, 240);
          return decoded;
        }
        try {
          const decoded = decodeURIComponent(payload);
          state.kv.__last_hex_decoded_preview = decoded.slice(0, 240);
          return decoded;
        } catch (e) {
          state.kv.__last_hex_decoded_preview = payload.slice(0, 240);
          return payload;
        }
      }
    }

    const clean = raw.replace(/\s+/g, '');
    if (/^[0-9a-fA-F]+$/.test(clean) && clean.length % 2 === 0) {
      const bytes = [];
      for (let i = 0; i + 1 < clean.length; i += 2) {
        const code = parseInt(clean.slice(i, i + 2), 16);
        if (!Number.isNaN(code)) {
          bytes.push(code);
        }
      }
      const bin = bytes.map(function(b) { return String.fromCharCode(b); }).join('');
      try {
        const decoded = decodeURIComponent(bin.split('').map(function(ch) {
          let hex = ch.charCodeAt(0).toString(16);
          if (hex.length < 2) hex = '0' + hex;
          return '%' + hex;
        }).join(''));
        state.kv.__last_hex_decoded_preview = decoded.slice(0, 240);
        return decoded;
      } catch (e) {
        state.kv.__last_hex_decoded_preview = bin.slice(0, 240);
        return bin;
      }
    }
    state.kv.__last_hex_decoded_preview = raw.slice(0, 240);
    return raw;
  };
  g.java.timeFormat = function(ts) {
    return formatTime(ts);
  };
  g.java.getCookie = function(tag, key) {
    const t = toStr(tag || g.__swift_source_key || state.sourceKey);
    const raw = toStr(state.cookieMap[t] || '');
    if (!raw) {
      return '';
    }
    if (!key) {
      return raw;
    }
    const cookieKey = toStr(key);
    const pairs = raw.split(';');
    for (let i = 0; i < pairs.length; i++) {
      const part = pairs[i].trim();
      const idx = part.indexOf('=');
      if (idx <= 0) continue;
      const k = part.slice(0, idx).trim();
      if (k === cookieKey) {
        return part.slice(idx + 1).trim();
      }
    }
    return '';
  };
  g.java.ajax = function(url) {
    if (!nativeAjax) return '';
    try {
      const out = nativeAjax(url);
      const text = toStr(out);
      state.kv.__last_ajax_url = toStr(url);
      state.kv.__last_ajax_len = String(text.length);
      state.kv.__last_ajax_preview = text.slice(0, 240);
      if (toStr(url).indexOf('/catalog') >= 0) {
        state.kv.__last_catalog_url = toStr(url);
        state.kv.__last_catalog_preview = text.slice(0, 600);
      }
      return text;
    } catch (e) {
      state.kv.__last_ajax_url = toStr(url);
      state.kv.__last_ajax_error = toStr(e && e.message ? e.message : e);
      return '';
    }
  };
  g.java.connect = function(url, header) {
    if (!nativeConnect) return { body: '', url: toStr(url), code: -1, headers: {} };
    try {
      const out = nativeConnect(url, header);
      state.kv.__last_connect_url = toStr(url);
      state.kv.__last_connect_preview = toStr(out && out.body ? out.body : '').slice(0, 240);
      return out;
    } catch (e) {
      state.kv.__last_connect_url = toStr(url);
      state.kv.__last_connect_error = toStr(e && e.message ? e.message : e);
      return { body: '', url: toStr(url), code: -1, headers: {} };
    }
  };
  g.java.log = function() {};
  g.java.toast = function() {};
  g.java.longToast = function() {};
  g.java.deviceID = function() { return getOrCreateDeviceId(); };
  g.java.androidId = function() { return getOrCreateDeviceId(); };
  g.java.createSymmetricCrypto = function() { return {}; };
  g.java.startBrowser = function() { return ''; };
  g.java.startBrowserAwait = function() {
    return {
      body: function() { return ''; }
    };
  };
  g.java.startBrowserDp = function() { return ''; };
  g.java.showReadingBrowser = function() { return ''; };
  g.java.qread = function() { return ''; };
})(globalThis);
"""#
}
