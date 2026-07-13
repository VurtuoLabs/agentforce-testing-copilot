const { MessagingForWebChannel } = require('./messagingForWeb');
const { ExperienceCloudChannel } = require('./experienceCloud');
const { CopilotSidebarChannel } = require('./copilotSidebar');
const { GenericChatChannel } = require('./genericChat');

async function detectChannel(page) {
  // Messaging for In-App and Web (embedded service widget)
  // Also: embeddedMessaging (Experience Site) - launcher button e.g. #embeddedMessagingConversationButton
  const embeddedService = await page.$('.embeddedServiceSidebar, [class*="embeddedService"], [class*="embeddedMessaging"], .sidebarBody');
  if (embeddedService) {
    console.log('Detected channel: Messaging for Web');
    return new MessagingForWebChannel();
  }

  // Copilot sidebar (internal Lightning)
  const copilot = await page.$('[class*="copilot"], [class*="einstein-copilot"]');
  if (copilot) {
    console.log('Detected channel: Copilot Sidebar');
    return new CopilotSidebarChannel();
  }

  // Experience Cloud with chat component
  const experienceChat = await page.$('.cEmbeddedMessaging, [data-component-id*="chat"], .comm-chat');
  if (experienceChat) {
    console.log('Detected channel: Experience Cloud');
    return new ExperienceCloudChannel();
  }

  console.log('No specific channel detected, using generic chat strategy');
  return new GenericChatChannel();
}

module.exports = { detectChannel };
