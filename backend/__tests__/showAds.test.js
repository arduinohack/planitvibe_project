const { showAdsFor } = require('../utils/planAccess');

describe('showAds', () => {
  const now = new Date('2026-12-09T15:00:00.000Z');
  const past = {
    tier: 'trial',
    plusActive: false,
    trialStartedAt: new Date('2026-11-01T00:00:00.000Z'),
    trialEndsAt: new Date('2026-11-15T00:00:00.000Z'),
  };

  test('is true only after the trial when the user is not on a paid plan', () => {
    expect(showAdsFor(past, now)).toBe(true);
    expect(showAdsFor({ ...past, trialEndsAt: now }, now)).toBe(true);
    expect(showAdsFor({
      ...past,
      trialEndsAt: new Date('2026-12-20T00:00:00.000Z'),
    }, now)).toBe(false);
    expect(showAdsFor({ tier: 'trial', plusActive: false }, now)).toBe(false);
    expect(showAdsFor(null, now)).toBe(false);
    expect(showAdsFor({ ...past, tier: 'planitvibe' }, now)).toBe(false);
    expect(showAdsFor({ ...past, tier: 'plus', plusActive: true }, now)).toBe(false);
    expect(showAdsFor({
      ...past,
      tier: 'pro',
      plusActive: true,
      subscriptionStatus: 'trialing',
    }, now)).toBe(false);
    expect(showAdsFor({ ...past, plusActive: true }, now)).toBe(false);
  });
});
