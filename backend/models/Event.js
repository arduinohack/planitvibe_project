const mongoose = require('mongoose');
const { v4: uuidv4 } = require('uuid');
const { activityTypeWriteError, canonicalStoredType } = require('../utils/activityTypeFields');

const flightLegSchema = new mongoose.Schema({
  origin: { type: String, default: '' },
  originCode: { type: String, default: '' },
  originTimeZone: { type: String, default: '' },
  departure: { type: Date },
  destination: { type: String, default: '' },
  destinationCode: { type: String, default: '' },
  destinationTimeZone: { type: String, default: '' },
  arrival: { type: Date },
  durationMinutes: { type: Number },
  flightNumber: { type: String, default: '' },
}, { _id: false });

// Main Event schema (recursive for sub-events)
const eventSchema = new mongoose.Schema({
  _id: { type: String, default: uuidv4 },  // Auto-generate UUID string (or omit for ObjectId)
  name: { type: String, required: true },
  location: { type: String, default: '' },  // Fixed: Optional with default
  googlePlaceId: {
    type: String,
    set(value) {
      if (value == null) return '';
      return String(value).trim();
    },
  },
  // Stored place point. Weather uses this before a Place ID lookup.
  latitude: { type: Number },
  longitude: { type: Number },
  type: {
    type: String,
    required: true, // 'flight', 'drive', 'train', 'lodging', etc.
    set(value) {
      return canonicalStoredType(value);
    },
    validate: {
      validator(value) {
        return activityTypeWriteError(value) == null;
      },
      message(props) {
        return activityTypeWriteError(props.value) || 'Invalid activity type';
      },
    },
  },
  cost: { type: Number, default: 0 },
  startTime: { type: Date },
  timeZone: { type: String, default: '' }, // Kept equal to startTimeZone for older readers
  startTimeZone: { type: String, default: '' },
  endTimeZone: { type: String, default: '' },
  originTimeZone: { type: String },
  destinationTimeZone: { type: String },
  duration: { type: Number, default: 0 },  // Minutes
  durationMinutes: { type: Number },
  endTime: { type: Date },  // Fixed: Optional (no required)
  planId: { type: String, required: true },
  details: { type: String, default: '' },
  customType: { type: String, default: '' },
  costType: { type: String, enum: ['estimated', 'actual'], default: 'estimated' },
  eventNum: { type: Number, default: 0, min: 0 },  // Added: Optional order number within plan for drafts (0 for dated)
  missingFields: [{ type: String }],  // Array of missing field names (e.g., ['flightNumber'])
  serviceProvider: { type: String },           // replaces 'airline', trainline
  bookingReference: { type: String }, // replaces any old PNR field
  urlLinks: [
    {
      linkName: { type: String, default: '' },
      linkUrl: { type: String, required: true },
      linkTitle: { type: String, default: '' },
    }
  ],
  subEvents: [this],  // Recursive: array of nested Events
  extras: { type: mongoose.Schema.Types.Mixed },  // Dynamic user fields
  ownerId: { type: String, required: true },

  // Type-specific fields (optional)
  gate: { type: String },  // For departure
  baggageClaim: { type: String },  // For arrival
  roomNumber: { type: String },  // For lodging check-in
  // Hotel/Lodging and Cruise can hide overlaps with activities inside the stay.
  ignoreOverlaps: { type: Boolean, default: false },
  // Breakout room on an event plan. Trip plans leave this unset.
  roomName: { type: String },
  origin: { type: String },
  originGooglePlaceId: {
    type: String,
    set(value) {
      if (value == null) return '';
      return String(value).trim();
    },
  },
  originCountry: { type: String },
  destination: { type: String },
  destinationGooglePlaceId: {
    type: String,
    set(value) {
      if (value == null) return '';
      return String(value).trim();
    },
  },
  confirmation: { type: String },
  legs: { type: [flightLegSchema], default: [] },
  // Add more as types evolve (Mongoose ignores unused)
}, { timestamps: true, collection: 'activities' });  // Auto createdAt/updatedAt. Collection name is activities; the model name stays Event.

// Virtual 'id' alias for _id (for API consistency)
eventSchema.virtual('id').get(function () {
  return this._id;
});

// Include virtuals in JSON responses
eventSchema.set('toJSON', { virtuals: true });
eventSchema.set('toObject', { virtuals: true });

// Itinerary and activity lists filter by plan and then start time.
eventSchema.index({ planId: 1, startTime: 1 });

// Guard against redefinition
const Event = mongoose.models.Event || mongoose.model('Event', eventSchema);

// Plan schema extends Event via discriminator
const planSchema = new mongoose.Schema({
  budget: { type: Number, default: 0 },
  planningState: { type: String, default: '' },
  planType: { type: String, enum: ['trip', 'plan'], default: 'trip' }, // Kept
});

const Plan = mongoose.models.Plan || Event.discriminator('Plan', planSchema);

module.exports = { Event, Plan };