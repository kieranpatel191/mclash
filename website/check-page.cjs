const { chromium } = require(process.env.PLAYWRIGHT_MODULE || 'playwright');
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

(async () => {
  const root = path.resolve(__dirname, '../dist/website');
  const version = fs.readFileSync(path.join(__dirname, 'VERSION'), 'utf8').trim();
  const output = process.env.CHECK_OUTPUT ? path.resolve(process.env.CHECK_OUTPUT) : path.resolve(__dirname, '../work/website-20261130', process.env.CHECK_URL ? 'public' : 'local');
  fs.mkdirSync(output, { recursive: true });
  const mime = {
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.webp': 'image/webp',
    '.json': 'application/json',
    '.js': 'text/javascript',
    '.css': 'text/css',
    '.html': 'text/html; charset=utf-8',
  };
  const server = http.createServer((req, res) => {
    const pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
    const file = path.resolve(root, `.${pathname === '/' ? '/index.html' : pathname}`);
    if (!file.startsWith(root + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) { res.writeHead(404); return res.end(); }
    res.setHeader('Content-Type', mime[path.extname(file)] || 'text/plain');
    fs.createReadStream(file).pipe(res);
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const base = process.env.CHECK_URL || `http://127.0.0.1:${server.address().port}/`;
  let browser;
  const results = [];
  try {
    const proxyServer = !base.startsWith('http://127.0.0.1') ? (process.env.HTTPS_PROXY || process.env.https_proxy || process.env.HTTP_PROXY || process.env.http_proxy) : '';
    const allowedWidths = process.env.CHECK_WIDTH ? new Set(process.env.CHECK_WIDTH.split(',').map(Number)) : null;
    browser = await chromium.launch({ headless: true, channel: 'chrome', ...(proxyServer ? { proxy: { server: proxyServer } } : {}) });
    for (const [width, height] of [[1440, 1000], [1920, 1080], [1024, 768], [768, 1024], [390, 844], [320, 568]]) {
      if (allowedWidths && !allowedWidths.has(width)) continue;
      const context = await browser.newContext({ viewport: { width, height }, permissions: ['clipboard-read', 'clipboard-write'] });
      const page = await context.newPage();
      const errors = [];
      page.on('pageerror', error => errors.push(error.message));
      page.on('response', response => { if (response.status() >= 400) errors.push(`${response.status()} ${response.url()}`); });
      for (const pathname of ['', 'guide.html', 'architecture.html']) {
        await page.goto(new URL(pathname, base).href, { waitUntil: 'networkidle' });
        await page.evaluate(async () => {
          for (const img of document.images) {
            if (img.loading === 'lazy') img.loading = 'eager';
            if (!img.complete) await new Promise((r) => { img.onload = r; img.onerror = r; });
          }
        });
        const state = await page.evaluate(() => {
          const headerBtn = document.querySelector('.header-download')?.getBoundingClientRect();
          const distorted = [...document.images]
            .filter(img => {
              const r = img.getBoundingClientRect();
              return r.width > 20 && r.height > 20 && getComputedStyle(img).opacity !== '0';
            })
            .map(img => {
              const r = img.getBoundingClientRect();
              const renderedRatio = r.width / r.height;
              const naturalRatio = img.naturalWidth / img.naturalHeight;
              return { src: img.getAttribute('src'), renderedRatio, naturalRatio, diff: Math.abs(renderedRatio - naturalRatio), h: r.height };
            })
            .filter(item => item.diff > 0.04);
          return {
            overflow: document.documentElement.scrollWidth > innerWidth,
            headerClipped: headerBtn ? (headerBtn.right > innerWidth || headerBtn.left < 0) : true,
            images: [...document.images].filter(img => img.getAttribute('src')).every(image => image.complete && image.naturalWidth > 0),
            distorted,
            version: document.querySelector('meta[name="app-version"]').content,
            downloads: [...document.querySelectorAll('[data-download]')].map(link => link.getAttribute('href')),
            brokenAnchors: [...document.querySelectorAll('a[href^="#"]')].filter(link => !document.getElementById(link.hash.slice(1))).map(link => link.hash),
          };
        });
        assert.equal(state.overflow, false, `${width} ${pathname}: overflow`);
        assert.equal(state.headerClipped, false, `${width} ${pathname}: header button clipped`);
        assert.equal(state.images, true, `${width} ${pathname}: broken images`);
        assert.deepEqual(state.distorted, [], `${width} ${pathname}: image aspect distortion ${JSON.stringify(state.distorted)}`);
        assert.equal(state.version, version.replace('-', '+'));
        assert(state.downloads.length >= 2, `${width} ${pathname}: expected dual-arch download links`);
        assert(state.downloads.some(url => url.endsWith(`/Mclash-${version}-macos-arm64.dmg`)));
        assert(state.downloads.some(url => url.endsWith(`/Mclash-${version}-macos-x64.dmg`)));
        assert.deepEqual(state.brokenAnchors, []);
        assert.deepEqual(errors, []);
        if (!pathname) {
          await page.waitForFunction(() => document.querySelector('canvas').dataset.ready === 'true');
          const pixels = await page.evaluate(async () => {
            const source = document.querySelector('canvas');
            const img = new Image(); img.src = source.toDataURL(); await img.decode();
            const canvas = document.createElement('canvas'); canvas.width = img.width; canvas.height = img.height;
            const ctx = canvas.getContext('2d'); ctx.drawImage(img, 0, 0);
            const data = ctx.getImageData(0, 0, img.width, img.height).data;
            let painted = 0, brand = 0, dark = 0, minX = img.width, maxX = 0, minY = img.height, maxY = 0;
            for (let i = 0; i < data.length; i += 4) {
              if (data[i + 3] > 100) painted++;
              if (data[i + 3] > 200 && data[i + 1] > 120 && data[i + 2] > 140 && data[i] < 165) brand++;
              if (data[i + 3] > 200 && data[i] < 65 && data[i + 1] < 70 && data[i + 2] < 70) {
                dark++; const x = i / 4 % img.width, y = Math.floor(i / 4 / img.width);
                minX = Math.min(minX, x); maxX = Math.max(maxX, x); minY = Math.min(minY, y); maxY = Math.max(maxY, y);
              }
            }
            const bounds = source.getBoundingClientRect();
            const tile = { left: minX / img.width * bounds.width, right: maxX / img.width * bounds.width, top: minY / img.height * bounds.height + bounds.top, bottom: maxY / img.height * bounds.height + bounds.top };
            const texts = [...document.querySelectorAll('.hero-content > *')].filter(el => getComputedStyle(el).display !== 'none').map(el => el.getBoundingClientRect());
            const overlap = texts.some(box => tile.left < box.right && tile.right > box.left && tile.top < box.bottom && tile.bottom > box.top);
            return { painted, brand, dark, tile, overlap, frames: Number(source.dataset.frames), releaseTop: document.querySelector('.release-strip').getBoundingClientRect().top };
          });
          assert(pixels.painted > 2000 && pixels.brand > 200 && pixels.dark > 1000, JSON.stringify(pixels));
          assert(!pixels.overlap, `${width}: hero overlap ${JSON.stringify(pixels)}`);
          await page.screenshot({ path: path.join(output, `hero-${width}.png`) });
          assert(pixels.releaseTop < height, `${width}: next section not visible ${JSON.stringify(pixels)}`);
          const first = await page.locator('canvas').evaluate(el => el.toDataURL());
          await page.waitForTimeout(250);
          assert.notEqual(await page.locator('canvas').evaluate(el => el.toDataURL()), first, 'Scene must move');
          await page.locator('[data-showcase="aishield"]').click();
          assert((await page.locator('#showcase-img').getAttribute('src')).includes('showcase-ai-shield.jpg'));
          await page.locator('[data-showcase="blueprint"]').click();
          assert((await page.locator('#showcase-img').getAttribute('src')).includes('showcase-blueprint.jpg'));
          await page.locator('[data-showcase="cockpit"]').click();
          await page.locator('#open-lightbox').click();
          assert(await page.locator('#showcase-lightbox').evaluate(el => el.open));
          await page.locator('#close-lightbox').click();
          assert(await page.locator('#showcase-lightbox').evaluate(el => !el.open));
          await page.locator('[data-mode="deep"]').click();
          assert.equal(await page.locator('#route-entry-label').textContent(), 'TUN 接管');
          await page.locator('[data-mode="deep"]').press('ArrowLeft');
          assert.equal(await page.locator('[data-mode="daily"]').getAttribute('aria-selected'), 'true');
          await page.locator('[data-scene="streaming"]').click();
          assert.equal(await page.locator('[data-branch="streaming"]').getAttribute('class'), 'scene-branch is-active');
          await page.locator('[data-scene="direct"]').click();
          await page.locator('[data-policy="manual"]').click();
          await page.locator('#simulate-failure').click();
          assert.equal(await page.locator('#backup-state').textContent(), '待验证');
          await page.locator('[data-policy="auto"]').click();
          await page.locator('#simulate-failure').click();
          await page.waitForFunction(() => document.querySelector('#backup-state').textContent === '已接替');
          await page.locator('#reset-failure').click();
          await page.locator('#simulate-failure').click();
          await page.locator('[data-policy="manual"]').click();
          await page.waitForTimeout(1500);
          assert.equal(await page.locator('#backup-state').textContent(), '待验证', 'Canceled timer must not change manual policy');
          await page.locator('[data-proxy="新加坡线路"]').click();
          await page.locator('[data-view="aishield"]').click();
          assert((await page.locator('#app-view').textContent()).includes('27890'));
          await page.locator('[data-view="profiles"]').click();
          assert((await page.locator('#app-view').textContent()).includes('我的订阅'));
          await page.locator('[data-view="connections"]').click();
          assert((await page.locator('#app-view').textContent()).includes('DIRECT'));
          await page.locator('[data-view="proxies"]').click();
          assert.equal(await page.locator('[data-proxy="新加坡线路"]').getAttribute('aria-pressed'), 'true');
          await page.locator('.checksum summary').click();
          await page.locator('.copy-hash').first().click();
          assert.equal(await page.evaluate(() => navigator.clipboard.readText()), await page.locator('.hash-value').textContent());
          await page.locator('.faq-list summary').first().click();
          assert(await page.locator('.faq-list details').first().evaluate(el => el.open));
          if (width <= 900) {
            await page.locator('.menu-toggle').click();
            assert(await page.locator('#site-nav').isVisible());
            await page.keyboard.press('Escape');
            assert(!await page.locator('#site-nav').isVisible());
          }
          for (const element of await page.locator('[data-reveal]').all()) await element.scrollIntoViewIfNeeded();
          await page.waitForTimeout(800);
          await page.evaluate(() => scrollTo({ top: 0, behavior: 'instant' }));
          results.push({ width, page: 'index', pixels, interactions: 'passed' });
        } else results.push({ width, page: pathname, ...state });
        await page.screenshot({ path: path.join(output, `${pathname || 'index'}-${width}.png`), fullPage: true });
      }
      console.log(`${width}x${height}: pages, layout, aspect-ratios and interactions passed`);
      await context.close();
    }
    const reducedPage = await browser.newPage({ reducedMotion: 'reduce' });
    await reducedPage.goto(base, { waitUntil: 'networkidle' });
    await reducedPage.waitForFunction(() => document.querySelector('canvas').dataset.ready === 'true');
    const staticFrame = await reducedPage.locator('canvas').evaluate(el => el.toDataURL());
    await reducedPage.waitForTimeout(300);
    assert.equal(await reducedPage.locator('canvas').evaluate(el => el.toDataURL()), staticFrame);
    await reducedPage.close();
    const noJs = await browser.newPage({ javaScriptEnabled: false, viewport: { width: 390, height: 844 } });
    await noJs.goto(base);
    assert(await noJs.locator('.hero-fallback').isVisible());
    assert(await noJs.locator('.hero [data-download="arm64"]').isVisible());
    assert(await noJs.locator('.hero [data-download="x64"]').isVisible());
    assert.equal(await noJs.locator('#modes .section-heading').evaluate(el => getComputedStyle(el).opacity), '1');
    await noJs.close();
    const report = process.env.CHECK_WIDTH ? `report-${process.env.CHECK_WIDTH}.json` : 'report.json';
    fs.writeFileSync(path.join(output, report), JSON.stringify({ base, results, reducedMotion: 'passed', noJavascript: 'passed', checkedAt: new Date().toISOString() }, null, 2));
  } finally {
    if (browser) await browser.close();
    server.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
