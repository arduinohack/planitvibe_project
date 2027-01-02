const { placesFromPayload, placeTimeZone } = require('../utils/placeAutocomplete');

function place({ id, name, address, zone }) {
  return {
    id,
    displayName: { text: name },
    formattedAddress: address,
    timeZone: zone == null ? undefined : { id: zone },
  };
}

describe('Queensland place time zones', () => {
  test('Cairns and Cairns Airport store Australia/Brisbane', () => {
    expect(placeTimeZone(place({
      id: 'cairns',
      name: 'Cairns',
      address: 'Cairns QLD, Australia',
      zone: 'Australia/Brisbane',
    }))).toBe('Australia/Brisbane');

    expect(placeTimeZone(place({
      id: 'cns',
      name: 'Cairns Airport',
      address: 'Airport Ave, Cairns City QLD 4870, Australia',
      zone: 'Australia/Sydney',
    }))).toBe('Australia/Brisbane');

    expect(placeTimeZone(place({
      id: 'cns-blank',
      name: 'Cairns Airport',
      address: 'Airport Ave, Cairns City QLD 4870, Australia',
      zone: '',
    }))).toBe('Australia/Brisbane');
  });

  test('other Queensland places use a year-round zone', () => {
    expect(placeTimeZone(place({
      id: 'townsville',
      name: 'Townsville',
      address: 'Townsville QLD, Australia',
      zone: 'Australia/Sydney',
    }))).toBe('Australia/Brisbane');

    expect(placeTimeZone(place({
      id: 'lindeman',
      name: 'Lindeman Island',
      address: 'Lindeman Island QLD, Australia',
      zone: 'Australia/Lindeman',
    }))).toBe('Australia/Lindeman');
  });

  test('New South Wales, Victoria, and non-Australian places keep their zones', () => {
    expect(placeTimeZone(place({
      id: 'syd',
      name: 'Sydney Airport',
      address: 'Mascot NSW 2020, Australia',
      zone: 'Australia/Sydney',
    }))).toBe('Australia/Sydney');

    expect(placeTimeZone(place({
      id: 'mel',
      name: 'Melbourne Airport',
      address: 'Melbourne Airport VIC 3045, Australia',
      zone: 'Australia/Melbourne',
    }))).toBe('Australia/Melbourne');

    expect(placeTimeZone(place({
      id: 'paris',
      name: 'Cafe Paris',
      address: 'Paris, France',
      zone: 'Europe/Paris',
    }))).toBe('Europe/Paris');

    expect(placeTimeZone(place({
      id: 'blank-paris',
      name: 'Blank Zone',
      address: 'Paris, France',
      zone: '   ',
    }))).toBeNull();
  });

  test('search rows carry the Queensland zone', () => {
    const parsed = placesFromPayload({
      places: [
        place({
          id: 'cairns',
          name: 'Cairns',
          address: 'Cairns QLD, Australia',
          zone: 'Australia/Sydney',
        }),
        place({
          id: 'syd',
          name: 'Sydney Airport',
          address: 'Mascot NSW 2020, Australia',
          zone: 'Australia/Sydney',
        }),
      ],
    }, false);

    expect(parsed.places).toEqual([
      {
        googlePlaceId: 'cairns',
        name: 'Cairns',
        address: 'Cairns QLD, Australia',
        timeZone: 'Australia/Brisbane',
      },
      {
        googlePlaceId: 'syd',
        name: 'Sydney Airport',
        address: 'Mascot NSW 2020, Australia',
        timeZone: 'Australia/Sydney',
      },
    ]);
  });
});

describe('Queensland clock abbreviations', () => {
  function shortName(zone, iso) {
    return new Intl.DateTimeFormat('en-AU', {
      timeZone: zone,
      timeZoneName: 'short',
    }).formatToParts(new Date(iso)).find((part) => part.type === 'timeZoneName').value;
  }

  test('Brisbane stays AEST in January and July, Sydney is AEDT in January', () => {
    expect(shortName('Australia/Brisbane', '2027-01-15T02:00:00Z')).toBe('AEST');
    expect(shortName('Australia/Brisbane', '2027-07-15T02:00:00Z')).toBe('AEST');
    expect(shortName('Australia/Sydney', '2027-01-15T02:00:00Z')).toBe('AEDT');
    expect(shortName('Australia/Sydney', '2027-07-15T02:00:00Z')).toBe('AEST');
    expect(shortName('Australia/Melbourne', '2027-01-15T02:00:00Z')).toBe('AEDT');
  });
});
