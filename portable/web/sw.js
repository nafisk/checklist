const cacheName = 'checklist-static-v1';
const files = ['./','index.html','app.js','model.js','style.css','icon.svg','manifest.webmanifest','192.png','512.png'];
const assets = new Set(files.map(path=>new URL(path,self.registration.scope).href));
self.addEventListener('install',e=>e.waitUntil(caches.open(cacheName).then(c=>c.addAll(files))));
self.addEventListener('fetch',e=>{
  if(e.request.method==='GET' && assets.has(e.request.url))
    e.respondWith(caches.open(cacheName).then(async c=>(await c.match(e.request)) || fetch(e.request)));
});
