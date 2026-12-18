const mongoose = require('mongoose');
const Schema = mongoose.Schema;  // Added: Extract Schema for types like ObjectId
const { v4: uuidv4 } = require('uuid');

const planSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  type: { type: String, enum: ['trip', 'plan'], required: true },  // NEW: Unified type
  name: { type: String, required: true },
  destination: { type: String, required: function() { return this.type === 'trip'; } },  // Conditional
  startDate: { type: Date, required: false },
  endDate: { type: Date, required: false },
  autoCalculateStartDate: { type: Boolean, default: false },  // NEW: Opt-in for auto from earliest event
  autoCalculateEndDate: { type: Boolean, default: false },  // NEW: Opt-in for auto from latest event
  location: { type: String, required: function() { return this.type === 'plan'; } },  // Venue for events
  budget: { type: Number, default: 0 },
  hiddenFields: { type: [String], default: [] },
  // Activity Details lists. Off keeps the field as plain text.
  detailsRichText: { type: Boolean, default: false },
  // How Guests use plan chat. Owner and Collaborator are unchanged.
  guestChatMode: {
    type: String,
    enum: ['interact', 'read_only', 'none'],
    default: 'read_only',
  },
  planningState: { type: String, enum: ['initial', 'reviewing', 'complete'], default: 'initial' },
  timeZone: { type: String, required: false },
  // 12-hour or 24-hour clocks on this plan. Set on create. No schema default.
  timeFormat: { type: String, enum: ['12', '24'] },
  // Hours before and after an activity start that directions use the device.
  // Absent means the viewer's profile default. No schema default.
  directionsPreVisitHours: { type: Number, min: 0 },
  directionsPostVisitHours: { type: Number, min: 0 },
  // Event plans only. Trip updates leave this alone.
  roomLabel: { type: String, default: 'Room' },
  ownerId: { type: String, ref: 'User', required: true },
  status: { type: String, enum: ['active', 'archived'], default: 'active' },
  archiveDescription: { type: String, default: '' },
  archivedAt: { type: Date, required: false },
  archivedBy: { type: String, required: false },
  sourcePlanId: { type: String, default: '' },
  basedOnTemplateId: { type: String, default: '' },
  basedOnTitle: { type: String, default: '' },
  basedOnCreator: { type: String, default: '' },
  linkedActivityIds: { type: [String], default: [] },
  linkStart: { type: Date, required: false },
  linkEnd: { type: Date, required: false },
  participants: [{
    userId: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    role: { type: String, enum: ['VibePlanner', 'Wanderer'], required: true }
  }],
  activityIds: [{ type: String, ref: 'Event' }],
  // Header banner. Both stay out of plan JSON. Bytes stay in MongoDB.
  titleImage: { type: Buffer, select: false },
  titleImageType: { type: String, default: 'image/jpeg', select: false },
}, { timestamps: true });

function hideTitleImage(_doc, ret) {
  if (ret) {
    delete ret.titleImage;
    delete ret.titleImageType;
  }
  return ret;
}

planSchema.set('toJSON', { transform: hideTitleImage });
planSchema.set('toObject', { transform: hideTitleImage });

planSchema.index({ name: 'text', destination: 'text' });
planSchema.index({ ownerId: 1 });

module.exports = mongoose.model('Plan', planSchema);