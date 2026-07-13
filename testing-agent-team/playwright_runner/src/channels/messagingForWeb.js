const { BaseChannel } = require('./baseChannel');

class MessagingForWebChannel extends BaseChannel {
  constructor() {
    super('MessagingForWeb');
    this.selectors = {
      chatButton: '#embeddedMessagingConversationButton, button.embeddedMessagingConversationButton, [class*="embeddedMessagingConversationButton"], .embeddedServiceHelpButton button, [class*="embeddedService"] button, .helpButtonEnabled, button[aria-label*="chat" i], button[title*="chat" i]',
      inputField: 'textarea.chasitorText, textarea[class*="slds-textarea"], input[class*="messageInput"], textarea[placeholder*="message"], textarea[placeholder*="Message"], textarea[class*="textarea"], [class*="chatInput"]',
      sendButton: 'button.chasitorSendButton, button[class*="sendButton"], button[title="Send"], button[aria-label="Send"]',
      agentMessages: '.chatContent .agent .chatMessage, [class*="agentMessage"], [class*="bot-message"], .chatMessage.agent, [class*="inbound"], [class*="received"]',
      typingIndicator: '.typingIndicator, [class*="typing"], [class*="isTyping"]',
      chatContainer: '.embeddedServiceSidebar, .sidebarBody, [class*="chatBody"], [class*="embeddedMessagingPanel"], [class*="embeddedMessagingSidebar"]'
    };
    this.chatContext = null; // page or frame containing the chat (set in typeMessage)
  }

  /**
   * Wait for Salesforce Embedded Messaging API to be ready (onEmbeddedMessagingReady).
   * Returns true if ready, false if timeout or API not present.
   */
  async _waitForEmbeddedMessagingReady(page, timeoutMs = 15000) {
    try {
      await page.evaluate((timeout) => {
        return new Promise((resolve, reject) => {
          const t = setTimeout(() => reject(new Error('Timeout')), timeout);
          const handler = () => {
            clearTimeout(t);
            window.removeEventListener('onEmbeddedMessagingReady', handler);
            resolve();
          };
          if (typeof embeddedservice_bootstrap !== 'undefined' && embeddedservice_bootstrap?.utilAPI) {
            clearTimeout(t);
            resolve();
            return;
          }
          window.addEventListener('onEmbeddedMessagingReady', handler);
        });
      }, timeoutMs);
      return true;
    } catch {
      return false;
    }
  }

  /**
   * Launch chat via Salesforce utilAPI.launchChat() (best practice - no click needed).
   * Returns true if successful, false otherwise.
   */
  async _launchChatViaAPI(page, timeoutMs = 20000) {
    try {
      await page.evaluate((timeout) => {
        return new Promise((resolve, reject) => {
          const t = setTimeout(() => reject(new Error('Timeout')), timeout);
          if (typeof embeddedservice_bootstrap === 'undefined' || !embeddedservice_bootstrap.utilAPI) {
            clearTimeout(t);
            reject(new Error('utilAPI not available'));
            return;
          }
          embeddedservice_bootstrap.utilAPI.launchChat()
            .then(() => { clearTimeout(t); resolve(); })
            .catch((err) => { clearTimeout(t); reject(err); });
        });
      }, timeoutMs);
      return true;
    } catch {
      return false;
    }
  }

  /**
   * Find the context (page or iframe) that contains the chat input.
   * Embedded messaging often loads the chat panel inside an iframe.
   */
  async _findChatContext(page, timeoutMs = 15000) {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      // Try main page first
      const onMain = await page.$(this.selectors.inputField).catch(() => null);
      if (onMain) return page;
      // Try each child frame (chat panel is often in an iframe)
      for (const frame of page.frames()) {
        if (frame === page.mainFrame()) continue;
        const inFrame = await frame.$(this.selectors.inputField).catch(() => null);
        if (inFrame) return frame;
      }
      await page.waitForTimeout(500);
    }
    return null;
  }

  async typeMessage(page, message) {
    this.chatContext = null;
    // Check if input already visible (chat open)
    let ctx = await this._findChatContext(page, 3000);
    if (!ctx) {
      // Best practice: use utilAPI.launchChat() instead of clicking (avoids viewport/scroll issues)
      const apiReady = await this._waitForEmbeddedMessagingReady(page, 15000);
      if (apiReady && await this._launchChatViaAPI(page, 20000)) {
        // Chat launched via API; wait for iframe with lwc.mode=prod to load
        ctx = await this._findChatContext(page, 15000);
      }
      // Fallback: click launcher (for deployments without utilAPI or if API fails)
      if (!ctx) {
        const chatBtn = await page.waitForSelector('#embeddedMessagingConversationButton', { timeout: 10000, state: 'visible' }).catch(() => null);
        if (chatBtn) {
          await chatBtn.scrollIntoViewIfNeeded().catch(() => null);
          await page.waitForTimeout(300);
          await chatBtn.click({ force: true });
          await page.waitForTimeout(5000);
          ctx = await this._findChatContext(page, 15000);
        }
      }
    }

    if (!ctx) ctx = await this._findChatContext(page, 15000);
    if (!ctx) {
      throw new Error(`Could not find chat input field (checked main page and ${page.frames().length} iframe(s))`);
    }
    this.chatContext = ctx;

    const input = await ctx.$(this.selectors.inputField);
    await input.fill(message);

    const sendBtn = await ctx.$(this.selectors.sendButton);
    if (sendBtn) {
      await sendBtn.click();
    } else {
      await input.press('Enter');
    }
  }

  async waitForResponse(page, timeout = 90000) {
    const ctx = this.chatContext || page;
    const startCount = await this._getAgentMessageCount(ctx);

    // Wait for typing to start then stop, or new message to appear
    try {
      await ctx.waitForSelector(this.selectors.typingIndicator, { timeout: 5000 });
      await ctx.waitForSelector(this.selectors.typingIndicator, { state: 'hidden', timeout });
    } catch {
      // Typing indicator may not appear; wait for message count change
    }

    await this._waitForNewMessage(ctx, startCount, timeout);
    await page.waitForTimeout(500);

    return this._getLatestAgentMessage(ctx);
  }

  async _getAgentMessageCount(ctx) {
    return ctx.$$eval(this.selectors.agentMessages, els => els.length).catch(() => 0);
  }

  async _waitForNewMessage(ctx, previousCount, timeout) {
    const page = ctx.page ? ctx.page() : ctx;
    const deadline = Date.now() + timeout;
    while (Date.now() < deadline) {
      const current = await this._getAgentMessageCount(ctx);
      if (current > previousCount) return;
      await page.waitForTimeout(500);
    }
    throw new Error('Timeout waiting for agent response');
  }

  async _getLatestAgentMessage(ctx) {
    const messages = await ctx.$$(this.selectors.agentMessages);
    if (!messages.length) return '';
    const last = messages[messages.length - 1];
    return (await last.textContent()) || '';
  }
}

module.exports = { MessagingForWebChannel };
