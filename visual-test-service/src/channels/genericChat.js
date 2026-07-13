const { BaseChannel } = require('./baseChannel');

/**
 * Fallback channel that uses broad selectors to find any chat-like UI.
 * Works for custom VF pages, LWC-based chat, or other custom implementations.
 * Supports chat input inside iframes (e.g. embedded messaging).
 */
class GenericChatChannel extends BaseChannel {
  constructor() {
    super('GenericChat');
    this.chatContext = null; // page or frame containing the chat (set in typeMessage)
    this.launcherSelectors = [
      '#embeddedMessagingConversationButton',
      'button.embeddedMessagingConversationButton',
      '[class*="embeddedMessagingConversationButton"]',
      'button[aria-label*="chat" i]',
      'button[title*="chat" i]',
      '[aria-label*="Let\'s chat" i]',
      '.embeddedServiceHelpButton button',
      '[class*="embeddedService"] button',
      '[class*="chatLauncher" i]',
      'button[class*="chat" i]',
      '[class*="embeddedMessaging"]'
    ];
    this.inputSelectors = [
      'textarea[placeholder*="message" i]',
      'textarea[placeholder*="type" i]',
      'input[placeholder*="message" i]',
      'input[placeholder*="type" i]',
      'textarea[class*="chat" i]',
      'input[class*="chat" i]',
      'textarea[aria-label*="message" i]',
      'input[aria-label*="message" i]',
      'textarea',
      'input[type="text"]'
    ];
    this.sendSelectors = [
      'button[title="Send" i]',
      'button[aria-label="Send" i]',
      'button:has-text("Send")',
      'button[class*="send" i]',
      'button[type="submit"]'
    ];
    this.responseSelectors = [
      '[class*="agent" i][class*="message" i]',
      '[class*="bot" i][class*="message" i]',
      '[class*="response" i]',
      '[class*="inbound" i]',
      '[class*="received" i]',
      '[data-sender="agent"]',
      '[data-sender="bot"]'
    ];
  }

  /**
   * Find the context (page or iframe) and input element. Embedded messaging often loads chat in an iframe.
   */
  async _findInputInContext(ctx) {
    for (const selector of this.inputSelectors) {
      const el = await ctx.$(selector).catch(() => null);
      if (el) return el;
    }
    return null;
  }

  async _findChatContext(page, timeoutMs = 15000) {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      const onMain = await this._findInputInContext(page);
      if (onMain) return page;
      for (const frame of page.frames()) {
        if (frame === page.mainFrame()) continue;
        const inFrame = await this._findInputInContext(frame);
        if (inFrame) return frame;
      }
      await page.waitForTimeout(500);
    }
    return null;
  }

  async typeMessage(page, message) {
    this.chatContext = null;
    let ctx = await this._findChatContext(page, 3000);

    // If no input visible, try clicking a chat launcher first (e.g. floating button)
    if (!ctx) {
      for (const selector of this.launcherSelectors) {
        const launcher = await page.$(selector).catch(() => null);
        if (launcher) {
          const visible = await launcher.isVisible().catch(() => false);
          if (visible) {
            await launcher.scrollIntoViewIfNeeded().catch(() => null);
            await page.waitForTimeout(300);
            await launcher.click();
            // Chat panel often loads in new iframe; allow time for iframe to attach (Heroku can be slower)
            const frameCountBefore = page.frames().length;
            await page.waitForTimeout(2000);
            const deadline = Date.now() + 15000;
            while (Date.now() < deadline) {
              ctx = await this._findChatContext(page, 500);
              if (ctx) break;
              if (page.frames().length > frameCountBefore) {
                await page.waitForTimeout(2000);
              }
              await page.waitForTimeout(500);
            }
          }
          break;
        }
      }
      if (!ctx) ctx = await this._findChatContext(page, 15000);
    }

    if (!ctx) throw new Error('Could not find chat input field (checked main page and iframes)');
    this.chatContext = ctx;

    const input = await this._findInputInContext(ctx);
    await input.fill(message);

    let sent = false;
    for (const selector of this.sendSelectors) {
      const btn = await ctx.$(selector);
      if (btn) {
        await btn.click();
        sent = true;
        break;
      }
    }
    if (!sent) {
      await input.press('Enter');
    }
  }

  async waitForResponse(page, timeout = 90000) {
    const ctx = this.chatContext || page;
    const startCount = await this._getMessageCount(ctx);
    await this._waitForNewMessage(ctx, startCount, timeout);
    await page.waitForTimeout(500);
    return this._getLatestMessage(ctx);
  }

  async _getMessageCount(ctx) {
    for (const selector of this.responseSelectors) {
      const count = await ctx.$$eval(selector, els => els.length).catch(() => 0);
      if (count > 0) return count;
    }
    return 0;
  }

  async _waitForNewMessage(ctx, previousCount, timeout) {
    const page = ctx.page ? ctx.page() : ctx;
    const deadline = Date.now() + timeout;
    while (Date.now() < deadline) {
      const current = await this._getMessageCount(ctx);
      if (current > previousCount) return;
      await page.waitForTimeout(500);
    }
    throw new Error('Timeout waiting for agent response (generic channel)');
  }

  async _getLatestMessage(ctx) {
    for (const selector of this.responseSelectors) {
      const messages = await ctx.$$(selector);
      if (messages.length > 0) {
        return (await messages[messages.length - 1].textContent()) || '';
      }
    }
    return '';
  }
}

module.exports = { GenericChatChannel };
