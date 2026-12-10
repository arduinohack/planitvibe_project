const mongoose = require('mongoose');
const { v4: uuidv4 } = require('uuid');

const CHAT_TEXT_MAX = 2000;

const chatMessageSchema = new mongoose.Schema({
  _id: { type: String, default: () => uuidv4() },
  planId: { type: String, required: true },
  userId: { type: String, required: true },
  text: { type: String, required: true, maxlength: CHAT_TEXT_MAX },
  createdAt: { type: Date, default: Date.now },
}, {
  collection: 'chatMessages',
  versionKey: false,
});

chatMessageSchema.index({ planId: 1, createdAt: 1 });

const ChatMessage = mongoose.models.ChatMessage
  || mongoose.model('ChatMessage', chatMessageSchema);

module.exports = ChatMessage;
module.exports.CHAT_TEXT_MAX = CHAT_TEXT_MAX;
