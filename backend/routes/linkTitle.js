const express = require('express');
const { fetchLinkTitle } = require('../utils/linkTitle');

const router = express.Router();

// GET /api/link-title?url=
// Signed-in editors call this while typing a link. Failure is an empty title.
router.get('/', async (req, res) => {
  const raw = req.query && req.query.url;
  const url = Array.isArray(raw) ? raw[0] : raw;
  const result = await fetchLinkTitle(url);
  return res.json({ title: result.title || '' });
});

module.exports = router;
