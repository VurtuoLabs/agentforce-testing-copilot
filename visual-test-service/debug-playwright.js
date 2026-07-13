/**
 * Debug script: Run Playwright against a channel URL to inspect page structure,
 * frames, and chat-related elements.
 * Usage: node debug-playwright.js [url]
 */
const { chromium } = require('playwright');

const URL = process.argv[2] || 'https://orgfarm-ec56ff748b.my.site.com/';

async function debug() {
  const browser = await chromium.launch({
    headless: true,
    args: ['--no-sandbox', '--disable-setuid-sandbox']
  });

  const context = await browser.newContext({
    viewport: { width: 1440, height: 900 },
    locale: 'en-US'
  });
  const page = await context.newPage();
  page.setDefaultTimeout(30000);

  console.log('Navigating to:', URL);
  await page.goto(URL, { waitUntil: 'domcontentloaded', timeout: 30000 });
  await page.waitForTimeout(3000); // Allow async content (chat widget, iframes) to load

  // --- Frame info ---
  const frames = page.frames();
  console.log('\n=== FRAMES ===');
  console.log('Total frames:', frames.length);
  frames.forEach((f, i) => {
    const isMain = f === page.mainFrame();
    console.log(`  [${i}] ${isMain ? 'MAIN' : 'iframe'} url=${f.url().substring(0, 80)}...`);
  });

  // --- Chat launcher selectors (MessagingForWeb) ---
  const chatButtonSelectors = [
    '#embeddedMessagingConversationButton',
    'button.embeddedMessagingConversationButton',
    '[class*="embeddedMessagingConversationButton"]',
    '.embeddedServiceHelpButton button',
    '[class*="embeddedService"] button',
    'button[aria-label*="chat" i]',
    'button[title*="chat" i]',
    '[class*="embeddedMessaging"]'
  ];

  console.log('\n=== CHAT LAUNCHER (main page) ===');
  for (const sel of chatButtonSelectors) {
    const el = await page.$(sel).catch(() => null);
    if (el) {
      const box = await el.boundingBox().catch(() => null);
      const visible = await el.isVisible().catch(() => false);
      console.log(`  FOUND: ${sel} visible=${visible} box=${JSON.stringify(box)}`);
      await el.dispose();
    }
  }

  // --- Input field selectors ---
  const inputSelectors = [
    'textarea.chasitorText',
    'textarea[class*="slds-textarea"]',
    'input[class*="messageInput"]',
    'textarea[placeholder*="message"]',
    'textarea[placeholder*="Message"]',
    'textarea[class*="textarea"]',
    '[class*="chatInput"]',
    'textarea',
    'input[type="text"]'
  ];

  console.log('\n=== INPUT FIELDS (main page) ===');
  for (const sel of inputSelectors) {
    const el = await page.$(sel).catch(() => null);
    if (el) {
      const visible = await el.isVisible().catch(() => false);
      console.log(`  FOUND: ${sel} visible=${visible}`);
      await el.dispose();
    }
  }

  // --- Check each iframe for inputs ---
  console.log('\n=== INPUT FIELDS (in iframes) ===');
  for (let i = 0; i < frames.length; i++) {
    const f = frames[i];
    if (f === page.mainFrame()) continue;
    for (const sel of inputSelectors.slice(0, 5)) {
      const el = await f.$(sel).catch(() => null);
      if (el) {
        const visible = await el.isVisible().catch(() => false);
        console.log(`  Frame[${i}] FOUND: ${sel} visible=${visible}`);
        await el.dispose();
      }
    }
  }

  // --- Try clicking chat launcher if found ---
  let launcherClicked = false;
  for (const sel of chatButtonSelectors) {
    const el = await page.$(sel).catch(() => null);
    if (el) {
      const visible = await el.isVisible().catch(() => false);
      if (visible) {
        console.log('\n=== CLICKING CHAT LAUNCHER:', sel, '===');
        await el.click();
        await el.dispose();
        launcherClicked = true;
        await page.waitForTimeout(5000); // Wait for panel/iframe to open
        break;
      }
      await el.dispose();
    }
  }
  if (!launcherClicked) {
    console.log('\nNo visible chat launcher found to click.');
  }

  // --- After click: re-check frames and inputs ---
  if (launcherClicked) {
    const framesAfter = page.frames();
    console.log('\n=== FRAMES AFTER CLICK ===');
    console.log('Total frames:', framesAfter.length);
    framesAfter.forEach((f, i) => {
      const isMain = f === page.mainFrame();
      console.log(`  [${i}] ${isMain ? 'MAIN' : 'iframe'} url=${f.url().substring(0, 90)}`);
    });

    console.log('\n=== INPUT FIELDS AFTER CLICK (all frames) ===');
    for (let i = 0; i < framesAfter.length; i++) {
      const f = framesAfter[i];
      const frameLabel = f === page.mainFrame() ? 'main' : `frame[${i}]`;
      for (const sel of inputSelectors) {
        const el = await f.$(sel).catch(() => null);
        if (el) {
          const visible = await el.isVisible().catch(() => false);
          console.log(`  ${frameLabel} FOUND: ${sel} visible=${visible}`);
          await el.dispose();
        }
      }
    }
  }

  // --- Dump body classes and key elements on main page ---
  const bodyInfo = await page.evaluate(() => {
    const body = document.body;
    return {
      bodyClasses: body?.className || '',
      bodyChildren: body?.children?.length || 0,
      hasEmbeddedService: !!document.querySelector('.embeddedServiceSidebar, [class*="embeddedService"], [class*="embeddedMessaging"]'),
      iframeCount: document.querySelectorAll('iframe').length,
      iframeSrcs: Array.from(document.querySelectorAll('iframe')).map(i => i.src?.substring(0, 80) || 'no-src')
    };
  });
  console.log('\n=== PAGE STRUCTURE ===');
  console.log(JSON.stringify(bodyInfo, null, 2));

  // Screenshot
  const screenshotPath = './debug-screenshot.png';
  await page.screenshot({ path: screenshotPath });
  console.log('\nScreenshot saved to:', screenshotPath);

  await context.close();
  await browser.close();
}

debug().catch(err => {
  console.error('Error:', err);
  process.exit(1);
});
