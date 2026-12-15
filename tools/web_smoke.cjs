// Run from the repository root with the release served under /ghost-thread/.
const { webkit, chromium } = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const url = process.env.TEST_URL || 'http://127.0.0.1:8117/ghost-thread/';
const note = 'Tablet offline verification';
fs.mkdirSync('checks', { recursive: true });

async function ready(page) {
  await page.waitForSelector('flutter-view', { state: 'attached', timeout: 45000 });
  await page.waitForSelector('#ghost-splash', {state:'detached'});
  await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
  await page.waitForTimeout(1400);
}

async function test(engine) {
  const name = engine.name();
  const browser = await engine.launch();
  const ctx = await browser.newContext({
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
    await page.goto(url);
    await ready(page);
    await snap('home');
    const info = await page.evaluate(async () => {
      const reg = await Promise.race([navigator.serviceWorker.ready, new Promise(r=>setTimeout(()=>r(null),15000))]);
      return [reg?.scope,document.querySelector('[rel="apple-touch-icon"]').href, document.documentElement.scrollWidth];
    });
    console.log(name,'worker scope, iPad icon, width',info);
    assert.deepEqual(info,[url,url+'icons/Icon-180.png',820]);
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
    await ctx.setOffline(true);
    await page.reload({waitUntil:'domcontentloaded'});
    await ready(page);
    await snap('offline');
    await page.setViewportSize({width:1180,height:820});
    await page.waitForTimeout(800);
    await snap('landscape');
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth),1180);
    const tree = await page.locator('body').ariaSnapshot();
    console.log(name, tree.slice(0,1000));
    assert.ok(tree.includes(note), 'Saved text absent from accessibility tree after offline reload');
    assert.deepEqual(errors,[]);
    console.log(name,'PASS: saved note recovered offline');
  } finally {await browser.close();}
}
(async () => {
  for (const engine of [webkit,chromium]) {
    try { await test(engine); }
    catch (e) { console.error(engine.name(),e); process.exitCode = 1; }
  }
})();
