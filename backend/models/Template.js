const mongoose = require('mongoose');
const { v4: uuidv4 } = require('uuid');

const templateSchema = new mongoose.Schema({
  _id: { type: String, default: uuidv4 },
  ownerId: { type: String, required: true },
  creatorName: { type: String, default: '' },
  name: { type: String, required: true },
  description: { type: String, default: '' },
  sourcePlanId: { type: String, default: '' },
  type: { type: String, enum: ['trip', 'plan'], required: true },
  destination: { type: String, default: '' },
  location: { type: String, default: '' },
  timeZone: { type: String, default: '' },
  budget: { type: Number, default: 0 },
  price: { type: Number, default: 0 },
  hiddenFields: { type: [String], default: [] },
  planningState: {
    type: String,
    enum: ['initial', 'reviewing', 'complete'],
    default: 'initial',
  },
  autoCalculateStartDate: { type: Boolean, default: false },
  autoCalculateEndDate: { type: Boolean, default: false },
  startDate: { type: Date, required: false },
  endDate: { type: Date, required: false },
  keepHeaderImage: { type: Boolean, default: false },
  titleImage: { type: Buffer, select: false },
  titleImageType: { type: String, default: '', select: false },
  // Activity field snapshots. They are not live activity documents.
  activities: { type: mongoose.Schema.Types.Mixed, default: [] },
  attachments: { type: mongoose.Schema.Types.Mixed, default: [] },
}, {
  timestamps: true,
  collection: 'templates',
});

function hideTemplateBytes(_doc, ret) {
  if (ret) {
    delete ret.titleImage;
    delete ret.titleImageType;
    if (Array.isArray(ret.attachments)) {
      ret.attachments = ret.attachments.map((row) => {
        if (!row || typeof row !== 'object') return row;
        const next = { ...row };
        delete next.storageKey;
        return next;
      });
    }
  }
  return ret;
}

templateSchema.set('toJSON', { transform: hideTemplateBytes });
templateSchema.set('toObject', { transform: hideTemplateBytes });

templateSchema.index({ ownerId: 1, createdAt: -1 });
templateSchema.index({ ownerId: 1, sourcePlanId: 1 });
templateSchema.index({ name: 1, description: 1 });

module.exports = mongoose.models.Template || mongoose.model('Template', templateSchema);
