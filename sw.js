/* 운동 루틴 기록장: 인터넷이 없어도 열리게 앱 파일을 기기에 담아 둔다. */
var V = 'workout-1';
var SHELL = ['./', './manifest.webmanifest', './icons/icon-192.png', './icons/icon-512.png'];
self.addEventListener('install', function(e){
  e.waitUntil(caches.open(V).then(function(c){ return c.addAll(SHELL); }).then(function(){ return self.skipWaiting(); }));
});
self.addEventListener('activate', function(e){
  e.waitUntil(caches.keys().then(function(ks){ return Promise.all(ks.filter(function(k){ return k !== V; }).map(function(k){ return caches.delete(k); })); }).then(function(){ return self.clients.claim(); }));
});
function keep(req, res){
  if (res && (res.ok || res.type === 'opaque')){ var copy = res.clone(); caches.open(V).then(function(c){ c.put(req, copy); }).catch(function(){}); }
  return res;
}
self.addEventListener('fetch', function(e){
  var r = e.request; if (r.method !== 'GET') return;
  var u; try { u = new URL(r.url); } catch (err){ return; }
  var same = u.origin === self.location.origin;
  if (r.mode === 'navigate'){
    /* 화면 파일: 새 버전을 먼저 받아 보고, 3초 안에 안 오면 담아 둔 것으로 연다 */
    e.respondWith(new Promise(function(done){
      var settled = false;
      function fromCache(){ return caches.match('./', { ignoreSearch:true }).then(function(c){ return c || caches.match(r, { ignoreSearch:true }); }); }
      var timer = setTimeout(function(){ fromCache().then(function(c){ if (c && !settled){ settled = true; done(c); } }); }, 3000);
      fetch(r).then(function(res){
        clearTimeout(timer);
        if (res && res.ok){ var copy = res.clone(); caches.open(V).then(function(c){ c.put('./', copy); }).catch(function(){}); }
        if (!settled){ settled = true; done(res); }
      }).catch(function(){
        clearTimeout(timer);
        fromCache().then(function(c){ if (!settled){ settled = true; done(c || new Response('인터넷에 연결한 뒤 다시 열어 주세요.', { status:503, headers:{ 'Content-Type':'text/plain; charset=utf-8' } })); } });
      });
    }));
    return;
  }
  if (same || u.hostname === 'cdn.jsdelivr.net'){
    e.respondWith(caches.match(r).then(function(c){ return c || fetch(r).then(function(res){ return keep(r, res); }); }));
  }
});
