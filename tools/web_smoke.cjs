// Run from the repository root with the release served under /ghost-thread/.
const { webkit, chromium, devices } = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const url = process.env.TEST_URL || 'http://127.0.0.1:8117/ghost-thread/';
const live = Boolean(process.env.TEST_URL);
const note = 'Tablet offline verification';
fs.mkdirSync('checks', { recursive: true });

async function ready(page) {
  await page.waitForSelector('flutter-view', { state: 'attached', timeout: 60000 });
  await page.waitForSelector('#ghost-splash', {state:'detached'});
  await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
  await page.waitForTimeout(1400);
}

async function test(engine) {
  const name = engine.name() + (live ? '-live' : '-offline');
  const browser = await engine.launch();
  const ctx = await browser.newContext({
    ...(engine === webkit ? { userAgent: devices['iPad Pro 11'].userAgent } : {}),
    viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true,
    deviceScaleFactor: 1, colorScheme: 'light'
  });
  const page = await ctx.newPage();
  const errors = [];
  page.on('pageerror', err => { errors.push(err.message); console.log(name, err.message); });
  page.on('console', msg => {if (['warning', 'error'].includes(msg.type())) console.log(name, msg.text().slice(0,250));});
  page.on('response', r => {if (r.status() >= 400) console.log(r.status(), r.url());});
  const snap = label => page.screenshot({path: 'checks/' + name + '-' + label + '.png', timeout: 8000});
  try {
    const first = await page.goto(url, {timeout: 60000});
    assert.equal(first.status(), 200);
    await ready(page);
    await snap('home');
    const info = await page.evaluate(async () => {
      const reg = await Promise.race([navigator.serviceWorker.ready, new Promise(r=>setTimeout(()=>r(null),35000))]);
      return [reg?.scope,document.querySelector('[rel="apple-touch-icon"]').href, document.documentElement.scrollWidth];
    });
    console.log(name,'worker scope, iPad icon, width',info);
    assert.deepEqual(info,[url,url+'icons/Icon-180.png',820]);
    await page.waitForFunction(() => !!navigator.serviceWorker.controller);
    const cached = await page.evaluate(async () => {
      const entries = ['index.html','main.dart.js','private_storage.js','canvaskit/canvaskit.wasm'];
      return Promise.all(entries.map(async path => (await caches.match(new URL(path, document.baseURI)))?.status));
    });
    assert.deepEqual(cached,[200,200,200,200]);
    const capture = page.getByRole('button',{name:/Capture a thought/i}).first();
    if (await capture.isVisible()) await capture.tap({timeout:4000});
    else await page.touchscreen.tap(755,1112);
    await page.waitForTimeout(650);
    await page.touchscreen.tap(225,170);
    await page.keyboard.type(note,{delay:30});
    await page.waitForTimeout(400);
    await snap('entry');
    const save = page.getByRole('button',{name:/Save thought/i}).first();
    if (await save.isVisible()) await save.tap({timeout:4000});
    else await page.touchscreen.tap(410,1138);
    await page.waitForTimeout(1500);
    await snap('saved');
    if (!live) {
      // Shut down our isolated loopback server. WebKit's emulated offline
      // switch can abort navigation before a service worker gets the event.
      const serverPid = Number(process.env.LOCAL_SERVER_PID);
      assert.ok(Number.isInteger(serverPid) && serverPid > 1);
      assert.equal(new URL(url).hostname, '127.0.0.1');
      process.kill(serverPid,'SIGTERM');
      await page.waitForTimeout(500);
      await assert.rejects(fetch(url, {signal: AbortSignal.timeout(2500)}));
      console.log(name, 'Server is unreachable. Opening a new URL from the offline cache.');
    } else if (engine === chromium) {
      await ctx.setOffline(true);
    }
    const nav = await page.goto(url + '?reopen=1',{waitUntil:'domcontentloaded',timeout:45000});
    assert.equal(nav.status(), 200);
    await ready(page);
    await snap('reopened');
    await page.setViewportSize({width:1180,height:820});
    await page.waitForTimeout(800);
    const screen = await snap('landscape');
    // Semantics alone survive a blank CanvasKit surface. Inspect actual pixels.
    const painted = await page.evaluate(async data => {
      const image = new Image();
      image.src = 'data:image/png;base64,' + data;
      await image.decode();
      const canvas = document.createElement('canvas');
      canvas.width = 256;
      canvas.height = 160;
      const ctx = canvas.getContext('2d');
      ctx.drawImage(image, 0, 0, 256, 160);
      return new Set(ctx.getImageData(0, 0, 256, 160).data).size;
    }, screen.toString('base64'));
    assert.ok(painted > 12, 'Blank screen after tablet rotation');
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth),1180);
    const tree = await page.locator('body').ariaSnapshot();
    console.log(name, tree.slice(0,1000));
    assert.ok(tree.includes(note), 'Saved text absent from accessibility tree after reopening');
    assert.deepEqual(errors,[]);
    console.log(name,'PASS: recovered saved note', (live && engine === webkit) ? 'online' : 'offline');
  } finally {await browser.close();}
}
(async () => {
  for (const engine of [webkit,chromium]) {
    if (process.env.ENGINE && engine.name() !== process.env.ENGINE) continue;
    try { await test(engine); }
    catch (e) { console.error(engine.name(),e); process.exitCode = 1; }
  }
})();
