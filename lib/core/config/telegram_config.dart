// The normal app uses Telegram through the background backend.
// Optional direct mode accepts explicit build-time configuration only.
const telegramBotToken = String.fromEnvironment('TELEGRAM_BOT_TOKEN');
const telegramChatId = String.fromEnvironment('TELEGRAM_CHAT_ID');
