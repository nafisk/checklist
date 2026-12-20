const prefix = 'checklist-static-' + self.registration.scope + '-';
const cacheName = prefix + '3';
const files = ['./','index.html','app.js','clock.js','model.js','style.css','icon.svg','manifest.webmanifest','192.png','512.png'];
const assets = new Set(files.map(path=>new URL(path,self.registration.scope).href));
self.addEventListener('install',e=>e.waitUntil(caches.open(cacheName).then(c=>
  c.addAll([...assets].map(url=>new Request(url,{cache:'reload'}))))));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(keys=>Promise.all(
  keys.filter(k=>k.startsWith(prefix) && k!==cacheName).map(k=>caches.delete(k))))));
self.addEventListener('fetch',e=>{
  if (e.request.method!=='GET' || !assets.has(e.request.url)) return;
  e.respondWith((async()=>{
    const cache=await caches.open(cacheName);
    let response;
    try { response=await fetch(e.request,{cache:'no-cache'}); }
    catch { return (await cache.match(e.request)) || Response.error(); }
    if(response.ok && !response.redirected) await cache.put(e.request,response.clone()).catch(()=>{});
    return response;
  })());
});
