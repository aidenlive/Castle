import Foundation

/// The script Find video injects at document start into every frame, in the page's own content world
/// (it has to wrap the page's `fetch` and `XMLHttpRequest`). WKWebView does not expose network requests
/// to the app, so the page reports what it loads: URLs that look like media, with the content type when
/// the response shows it, plus MSE and EME use. `StreamSniffer` decides what is a stream; the script only
/// thins the traffic. It never changes what the page does.
///
/// Messages to `webkit.messageHandlers.castle`: `{ t, url?, ct?, ks?, page, ua }` where `t` is
/// `req` (a request or response), `media` (a media element's source), `mse` (MediaSource attached; `url`
/// is the manifest fetched last), `eme` (a DRM key system was requested; `ks` names it).
enum FindVideoScript {
    static let handlerName = "castle"

    static let source = #"""
    (function () {
      if (window.__castleFindVideo) { return; }
      window.__castleFindVideo = true;
      var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.castle;
      if (!handler) { return; }
      var post = handler.postMessage.bind(handler);
      var seen = Object.create(null);
      var lastManifest = null;
      var MEDIA_PATH = /\.(m3u8|mpd|mp4|m4v|mov|webm|mkv|mp3|m4a|aac|flac|wav)(?:$|[?#;])/i;
      var MANIFEST_PATH = /\.(m3u8|mpd)(?:$|[?#;])/i;
      var MEDIA_TYPE = /mpegurl|dash\+xml|^video\/|^audio\//i;
      var MANIFEST_TYPE = /mpegurl|dash\+xml/i;

      function abs(u) {
        try { return new URL(String(u), document.baseURI).href; } catch (e) { return null; }
      }
      function send(kind, url, ct, extra) {
        var key = kind + '|' + (url || '') + '|' + (ct || '');
        if (seen[key]) { return; }
        seen[key] = 1;
        var msg = { t: kind, url: url || null, ct: ct || null, page: location.href, ua: navigator.userAgent };
        if (extra) { for (var k in extra) { msg[k] = extra[k]; } }
        try { post(msg); } catch (e) {}
      }
      function report(rawUrl, ct) {
        var url = abs(rawUrl);
        if (!url || url.indexOf('blob:') === 0 || url.indexOf('data:') === 0) { return; }
        var path = url.split('#')[0];
        var type = ct ? String(ct).split(';')[0].trim() : '';
        if (MANIFEST_PATH.test(path) || MANIFEST_TYPE.test(type)) { lastManifest = url; }
        if (MEDIA_PATH.test(path) || MEDIA_TYPE.test(type)) { send('req', url, type); }
      }
      function sniffText(url, text) {
        if (typeof text !== 'string') { return; }
        var head = text.slice(0, 512).replace(/^﻿?\s*/, '');
        if (head.indexOf('#EXTM3U') === 0) { report(url, 'application/vnd.apple.mpegurl'); }
        else if (/^<(\?xml[^>]*>\s*)?<([a-z]+:)?MPD[\s>]/i.test(head)) { report(url, 'application/dash+xml'); }
      }

      // fetch: the request, then the response's real URL and content type.
      var origFetch = window.fetch;
      if (origFetch) {
        window.fetch = function (input, init) {
          var reqUrl = (input && typeof input === 'object' && 'url' in input) ? input.url : input;
          report(reqUrl, null);
          var p = origFetch.apply(this, arguments);
          try {
            p.then(function (r) {
              try {
                var ct = r.headers && r.headers.get('content-type');
                report(r.url || reqUrl, ct);
                if (ct && MANIFEST_TYPE.test(ct) === false && /text|octet|^$/i.test(ct) && r.clone) {
                  var len = Number(r.headers.get('content-length') || '0');
                  if (len > 0 && len < 262144) { r.clone().text().then(function (t) { sniffText(r.url || reqUrl, t); }, function () {}); }
                }
              } catch (e) {}
            }, function () {});
          } catch (e) {}
          return p;
        };
      }

      // XMLHttpRequest: the URL at open, the content type and body (manifest sniff) at load.
      var XHR = window.XMLHttpRequest;
      if (XHR && XHR.prototype) {
        var origOpen = XHR.prototype.open;
        XHR.prototype.open = function (method, url) {
          try { this.__castleUrl = url; report(url, null); } catch (e) {}
          try {
            this.addEventListener('load', function () {
              try {
                var u = this.responseURL || this.__castleUrl;
                report(u, this.getResponseHeader('content-type'));
                if (this.responseType === '' || this.responseType === 'text') { sniffText(u, this.responseText); }
              } catch (e) {}
            });
          } catch (e) {}
          return origOpen.apply(this, arguments);
        };
      }

      // Media elements: `src` assignments, play(), and any element that starts playing.
      var MediaProto = window.HTMLMediaElement && window.HTMLMediaElement.prototype;
      function fromElement(el) {
        try {
          var s = el.currentSrc || el.src;
          if (!s) { return; }
          if (s.indexOf('blob:') === 0) { send('mse', lastManifest, null); return; }
          var u = abs(s);
          if (u) { send('media', u, null); }
        } catch (e) {}
      }
      if (MediaProto) {
        var srcDesc = Object.getOwnPropertyDescriptor(MediaProto, 'src');
        if (srcDesc && srcDesc.set && srcDesc.configurable) {
          Object.defineProperty(MediaProto, 'src', {
            configurable: true, enumerable: srcDesc.enumerable,
            get: srcDesc.get,
            set: function (v) {
              try {
                if (typeof v === 'string' && v.indexOf('blob:') !== 0) { var u = abs(v); if (u) { send('media', u, null); } }
              } catch (e) {}
              return srcDesc.set.call(this, v);
            }
          });
        }
        var origPlay = MediaProto.play;
        if (origPlay) {
          MediaProto.play = function () { fromElement(this); return origPlay.apply(this, arguments); };
        }
      }
      ['play', 'playing', 'loadedmetadata'].forEach(function (name) {
        document.addEventListener(name, function (e) {
          if (e.target && (e.target.tagName === 'VIDEO' || e.target.tagName === 'AUDIO')) { fromElement(e.target); }
        }, true);
      });

      // MSE: a MediaSource attached to an element. The stream is the manifest fetched just before.
      var origCreate = window.URL && window.URL.createObjectURL;
      if (origCreate) {
        window.URL.createObjectURL = function (obj) {
          try {
            var MS = window.MediaSource || window.ManagedMediaSource || window.WebKitMediaSource;
            if (MS && obj instanceof MS) { send('mse', lastManifest, null, { n: Date.now() }); }
          } catch (e) {}
          return origCreate.apply(this, arguments);
        };
      }

      // EME: the page asked for a DRM key system. Castle offers nothing from a protected page.
      if (navigator.requestMediaKeySystemAccess) {
        var origRmksa = navigator.requestMediaKeySystemAccess.bind(navigator);
        navigator.requestMediaKeySystemAccess = function (keySystem) {
          send('eme', null, null, { ks: String(keySystem) });
          return origRmksa.apply(null, arguments);
        };
      }
      if (window.WebKitMediaKeys) {
        var OrigKeys = window.WebKitMediaKeys;
        var Wrapped = function (keySystem) { send('eme', null, null, { ks: String(keySystem) }); return new OrigKeys(keySystem); };
        Wrapped.prototype = OrigKeys.prototype;
        Wrapped.isTypeSupported = OrigKeys.isTypeSupported;
        window.WebKitMediaKeys = Wrapped;
      }
      ['encrypted', 'webkitneedkey'].forEach(function (name) {
        document.addEventListener(name, function () { send('eme', null, null, { ks: name }); }, true);
      });

      // Loads that bypass fetch/XHR hooks (players created before this frame's hooks, <video> preload).
      try {
        if (window.PerformanceObserver) {
          new PerformanceObserver(function (list) {
            list.getEntries().forEach(function (entry) { report(entry.name, null); });
          }).observe({ type: 'resource', buffered: true });
        }
      } catch (e) {}
    })();
    """#
}
