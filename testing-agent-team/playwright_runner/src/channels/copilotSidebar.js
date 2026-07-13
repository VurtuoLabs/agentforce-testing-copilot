const { BaseChannel } = require('./baseChannel');

class CopilotSidebarChannel extends BaseChannel {
  constructor() {
    super('CopilotSidebar');
    this.selectors = {
      inputField: '[class*="copilot"] textarea, [class*="copilot"] input[type="text"], [class*="einstein"] textarea',
      sendButton: '[class*="copilot"] button[class*="send"], [class*="einstein"] button[class*="send"]',
      agentMessages: '[class*="copilot"] [class*="response"], [class*="copilot"] [class*="assistantMessage"], [class*="einstein"] [class*="response"]',
      typingIndicator: '[class*="copilot"] [class*="typing"], [class*="copilot"] [class*="loading"]',
      chatContainer: '[class*="copilot-panel"], [class*="einsteinCopilot"], [class*="copilotContainer"]'
    };
  }

  async typeMessage(page, message) {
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
    throw new Error('Timeout waiting for Copilot response');
  }

  async _getLatestMessage(page) {
    const messages = await page.$$(this.selectors.agentMessages);
    if (!messages.length) return '';
    return (await messages[messages.length - 1].textContent()) || '';
  }
}

module.exports = { CopilotSidebarChannel };
