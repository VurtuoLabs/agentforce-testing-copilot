const { BaseChannel } = require('./baseChannel');

class ExperienceCloudChannel extends BaseChannel {
  constructor() {
    super('ExperienceCloud');
    this.selectors = {
      chatLauncher: '.cEmbeddedMessaging button, [data-component-id*="chat"] button, button[class*="chatLauncher"]',
      inputField: 'textarea[class*="textarea"], textarea[placeholder*="message"], textarea[placeholder*="Message"], input[class*="chatInput"]',
      sendButton: 'button[class*="send"], button[title="Send"], button[aria-label="Send"]',
      agentMessages: '[class*="agentMessage"], [class*="bot-response"], .chatMessage.agent, [class*="inbound"]',
      typingIndicator: '[class*="typing"], [class*="isTyping"], [class*="agentTyping"]',
      chatContainer: '[class*="chatBody"], [class*="embeddedMessaging"], .chat-window'
    };
  }

  async typeMessage(page, message) {
    const chatOpen = await page.$(this.selectors.chatContainer);
    if (!chatOpen) {
      const launcher = await page.$(this.selectors.chatLauncher);
      if (launcher) {
        await launcher.click();
        await page.waitForSelector(this.selectors.chatContainer, { timeout: 15000 });
        await page.waitForTimeout(1000);
      }
    }

    const input = await page.waitForSelector(this.selectors.inputField, { timeout: 15000 });
    await input.fill(message);

    const sendBtn = await page.$(this.selectors.sendButton);
    if (sendBtn) {
      await sendBtn.click();
    } else {
      await input.press('Enter');
    }
  }

  async waitForResponse(page, timeout = 90000) {
    const startCount = await this._getMessageCount(page);

    try {
      await page.waitForSelector(this.selectors.typingIndicator, { timeout: 5000 });
      await page.waitForSelector(this.selectors.typingIndicator, { state: 'hidden', timeout });
    } catch {
      // No typing indicator
    }

    await this._waitForNewMessage(page, startCount, timeout);
    await page.waitForTimeout(500);
    return this._getLatestMessage(page);
  }

  async _getMessageCount(page) {
    return page.$$eval(this.selectors.agentMessages, els => els.length).catch(() => 0);
  }

  async _waitForNewMessage(page, previousCount, timeout) {
    const deadline = Date.now() + timeout;
    while (Date.now() < deadline) {
      const current = await this._getMessageCount(page);
      if (current > previousCount) return;
      await page.waitForTimeout(500);
    }
    throw new Error('Timeout waiting for agent response in Experience Cloud');
  }

  async _getLatestMessage(page) {
    const messages = await page.$$(this.selectors.agentMessages);
    if (!messages.length) return '';
    return (await messages[messages.length - 1].textContent()) || '';
  }
}

module.exports = { ExperienceCloudChannel };
