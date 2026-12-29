const express = require('express');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const User = require('../models/User');
const { roleCheck } = require('../middleware/roleCheck');
const { freeBusyForUser } = require('../utils/googleCalendar');
const {
  readQuery,
  rangeBounds,
  buildSummary,
  displayName,
} = require('../utils/freeBusySummary');

const router = express.Router();

// POST /api/plans/:planId/free-busy
// Owner or Collaborator. Accepted members only. Busy start/end, never titles.
// Does not change the plan start date.
router.post('/:planId/free-busy', roleCheck(['Owner', 'Collaborator']), async (req, res) => {
  const { planId } = req.params;
  try {
    const plan = await Plan.findById(planId).select('timeZone startDate').lean();
    if (!plan) return res.status(404).json({ message: 'Plan not found' });

    const query = readQuery(req.body, plan.timeZone);
    if (query.error) return res.status(400).json({ message: query.error });

    const memberships = await PlanUser.find({ planId }).select('userId role').lean();
    const userIds = memberships
      .map((row) => (row.userId ? String(row.userId) : ''))
      .filter(Boolean);
    const users = userIds.length
      ? await User.find({ _id: { $in: userIds } }).select('firstName lastName email').lean()
      : [];
    const userById = new Map(users.map((user) => [String(user._id), user]));
    const bounds = rangeBounds(query);

    const members = [];
    for (const userId of userIds) {
      const user = userById.get(userId);
      const result = await freeBusyForUser(userId, bounds.timeMin, bounds.timeMax);
      members.push({
        userId,
        name: displayName(user) || userId,
        connected: result.connected === true,
        blocks: result.connected ? result.blocks : [],
      });
    }

    const summary = buildSummary(query, members);
    return res.json({
      planId,
      timeZone: query.timeZone,
      startDate: query.startDate,
      endDate: query.endDate,
      windowStart: query.windowStart,
      windowEnd: query.windowEnd,
      granularity: query.granularity,
      members: members.map((member) => ({
        userId: member.userId,
        name: member.name,
        connected: member.connected,
      })),
      days: summary.days,
      hours: summary.hours,
    });
  } catch (err) {
    console.error('Plan free/busy query failed');
    return res.status(500).json({ message: 'Server error' });
  }
});

module.exports = router;
