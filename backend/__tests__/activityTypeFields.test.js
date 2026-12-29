const {
  ACTIVITY_TYPES,
  specificFieldsFor,
  applyTypeChange,
  assertTypeRequirements,
  activityTypeWriteError,
} = require('../utils/activityTypeFields');

const flight = {
  type: 'flight',
  name: 'AA 100',
  startTime: '2026-06-01T15:00:00.000Z',
  endTime: '2026-06-01T18:00:00.000Z',
  location: 'JFK',
  originTimeZone: 'America/New_York',
  destinationTimeZone: 'Europe/Paris',
  gate: 'B12',
  baggageClaim: '4',
  planId: 'plan-1',
  ownerId: 'user-1',
};

describe('activityTypeFields', () => {
  test('flight to hotel clears flight fields and keeps shared fields', () => {
    const result = applyTypeChange(flight, 'lodging', { gate: 'Z9' });

    expect(result.type).toBe('lodging');
    expect(result.name).toBe('AA 100');
    expect(result.startTime).toBe(flight.startTime);
    expect(result.endTime).toBe(flight.endTime);
    expect(result.location).toBe('JFK');
    expect(result.planId).toBe('plan-1');
    expect(result.originTimeZone).toBeUndefined();
    expect(result.destinationTimeZone).toBeUndefined();
    expect(result.gate).toBeUndefined();
    expect(result.baggageClaim).toBeUndefined();
    expect(result.customType).toBe('');
    expect(assertTypeRequirements(result.type, result)).toBeNull();
  });

  test('hotel to flight clears roomNumber and requires time zones', () => {
    const hotel = {
      type: 'lodging',
      name: 'Inn',
      startTime: flight.startTime,
      endTime: flight.endTime,
      location: 'Paris',
      roomNumber: '12',
    };

    const result = applyTypeChange(hotel, 'flight', {});
    expect(result.roomNumber).toBeUndefined();
    expect(result.name).toBe('Inn');
    expect(result.location).toBe('Paris');
    expect(assertTypeRequirements('flight', result)).toBeTruthy();
    expect(assertTypeRequirements('flight', result).message).toMatch(/startTimeZone/);

    const withZones = applyTypeChange(hotel, 'flight', {
      originTimeZone: 'Europe/Paris',
      destinationTimeZone: 'America/New_York',
    });
    expect(withZones.roomNumber).toBeUndefined();
    expect(assertTypeRequirements(withZones.type, withZones)).toBeNull();
  });

  test('lodging and cruise keep ignoreOverlaps and other types clear it', () => {
    expect(specificFieldsFor('lodging')).toContain('ignoreOverlaps');
    expect(specificFieldsFor('cruise')).toContain('ignoreOverlaps');
    expect(specificFieldsFor('dining')).not.toContain('ignoreOverlaps');

    const stay = {
      type: 'lodging',
      name: 'Inn',
      ignoreOverlaps: true,
      roomNumber: '12',
    };
    const kept = applyTypeChange(stay, 'lodging', { ignoreOverlaps: true });
    expect(kept.ignoreOverlaps).toBe(true);

    const cruise = applyTypeChange(stay, 'cruise', {});
    expect(cruise.ignoreOverlaps).toBe(true);

    const dining = applyTypeChange(stay, 'dining', { ignoreOverlaps: true });
    expect(dining.ignoreOverlaps).toBe(false);
  });

  test('dining to tour does not clear shared fields', () => {
    const dining = {
      type: 'dining',
      name: 'Lunch',
      startTime: flight.startTime,
      endTime: flight.endTime,
      location: 'Cafe',
      cost: 20,
    };

    const result = applyTypeChange(dining, 'tour', {});
    expect(result.type).toBe('tour');
    expect(result.name).toBe('Lunch');
    expect(result.startTime).toBe(dining.startTime);
    expect(result.endTime).toBe(dining.endTime);
    expect(result.location).toBe('Cafe');
    expect(result.cost).toBe(20);
    expect(assertTypeRequirements(result.type, result)).toBeNull();
  });

  test('same type keeps an omitted flight gate', () => {
    const result = applyTypeChange(flight, 'flight', { name: 'AA 200' });
    expect(result.name).toBe('AA 200');
    expect(result.gate).toBe('B12');
    expect(result.baggageClaim).toBe('4');
    expect(result.originTimeZone).toBe('America/New_York');
    expect(result.destinationTimeZone).toBe('Europe/Paris');
  });

  test('ceremony and reception keep roomNumber like hotel', () => {
    expect(specificFieldsFor('lodging')).toEqual(expect.arrayContaining([
      'roomNumber',
      'confirmation',
    ]));
    expect(specificFieldsFor('ceremony')).toEqual(expect.arrayContaining(['roomNumber']));
    expect(specificFieldsFor('reception')).toContain('roomNumber');
    expect(specificFieldsFor('flight')).not.toContain('roomNumber');

    const stay = { type: 'lodging', name: 'Stay', roomNumber: '12', location: 'Hall' };
    const ceremony = applyTypeChange(stay, 'ceremony', {});
    expect(ceremony.roomNumber).toBe('12');
    expect(ceremony.name).toBe('Stay');

    const reception = applyTypeChange(ceremony, 'reception', {});
    expect(reception.roomNumber).toBe('12');

    const dining = applyTypeChange(reception, 'dining', { roomNumber: '99' });
    expect(dining.roomNumber).toBeUndefined();
    expect(dining.name).toBe('Stay');
  });

  test('train requires both time zones and other types do not', () => {
    expect(ACTIVITY_TYPES).toContain('train');
    expect(ACTIVITY_TYPES).not.toContain('train_ferry');
    expect(activityTypeWriteError('train')).toBeNull();
    expect(activityTypeWriteError(' Train ')).toBeNull();
    expect(activityTypeWriteError('train_ferry')).toBeNull();
    expect(specificFieldsFor('train')).toEqual(expect.arrayContaining([
      'originTimeZone',
      'destinationTimeZone',
      'origin',
      'destination',
      'confirmation',
    ]));
    expect(specificFieldsFor('train_ferry')).toEqual(specificFieldsFor('train'));
    expect(specificFieldsFor('train')).not.toContain('roomNumber');
    expect(specificFieldsFor('train')).not.toContain('gate');
    expect(specificFieldsFor('train')).not.toContain('originCountry');
    expect(assertTypeRequirements('train', {})).toBeNull();
    expect(assertTypeRequirements('train', { originTimeZone: 'UTC' })).toBeTruthy();
    expect(assertTypeRequirements('train', { destinationTimeZone: 'UTC' })).toBeTruthy();
    expect(assertTypeRequirements('train', {
      originTimeZone: ' ',
      destinationTimeZone: ' ',
    })).toBeNull();
    expect(assertTypeRequirements('train', {
      originTimeZone: 'UTC',
      destinationTimeZone: 'Europe/Paris',
    })).toBeNull();
    expect(assertTypeRequirements('train', {
      startTimeZone: 'UTC',
      endTimeZone: 'Europe/Paris',
    })).toBeNull();
    expect(assertTypeRequirements('train_ferry', { originTimeZone: 'UTC' })).toBeTruthy();
    expect(assertTypeRequirements('flight', {})).toBeTruthy();

    const riding = applyTypeChange(flight, 'train', {});
    expect(riding.type).toBe('train');
    const fromAlias = applyTypeChange(flight, 'train_ferry', {});
    expect(fromAlias.type).toBe('train');
    expect(riding.name).toBe('AA 100');
    expect(riding.startTime).toBe(flight.startTime);
    expect(riding.endTime).toBe(flight.endTime);
    expect(riding.location).toBe('JFK');
    expect(riding.planId).toBe('plan-1');
    expect(riding.originTimeZone).toBe('America/New_York');
    expect(riding.destinationTimeZone).toBe('Europe/Paris');
    expect(riding.gate).toBeUndefined();
    expect(riding.baggageClaim).toBeUndefined();

    const withLegs = {
      ...flight,
      originTimeZone: '',
      destinationTimeZone: '',
      legs: [
        {
          origin: 'New York',
          destination: 'Chicago',
          originTimeZone: 'America/New_York',
          destinationTimeZone: 'America/Chicago',
        },
        {
          origin: 'Chicago',
          destination: 'London',
          originTimeZone: 'America/Chicago',
          destinationTimeZone: 'Europe/London',
        },
      ],
    };
    const fromLegs = applyTypeChange(withLegs, 'train', {});
    expect(fromLegs.origin).toBe('New York');
    expect(fromLegs.destination).toBe('London');
    expect(fromLegs.originTimeZone).toBe('America/New_York');
    expect(fromLegs.destinationTimeZone).toBe('Europe/London');
    const explicitBlank = applyTypeChange(withLegs, 'boating', { origin: '' });
    expect(explicitBlank.origin).toBe('');
    expect(explicitBlank.destination).toBe('London');
    const backToFlight = applyTypeChange(fromLegs, 'flight', {});
    expect(backToFlight.originTimeZone).toBe('America/New_York');
    expect(backToFlight.destinationTimeZone).toBe('Europe/London');
    expect(backToFlight.origin).toBeUndefined();
    const drivingFromLegs = applyTypeChange(withLegs, 'drive', {});
    expect(drivingFromLegs.origin).toBeUndefined();
    expect(drivingFromLegs.destination).toBeUndefined();
    expect(drivingFromLegs.originTimeZone).toBeUndefined();
    expect(drivingFromLegs.destinationTimeZone).toBeUndefined();

    const cleared = applyTypeChange({
      ...riding,
      origin: 'Penn Station',
      destination: 'Boston',
      confirmation: 'CONF1',
    }, 'dining', {});
    expect(cleared.type).toBe('dining');
    expect(cleared.name).toBe('AA 100');
    expect(cleared.location).toBe('JFK');
    expect(cleared.originTimeZone).toBeUndefined();
    expect(cleared.destinationTimeZone).toBeUndefined();
    expect(cleared.origin).toBeUndefined();
    expect(cleared.destination).toBeUndefined();
    expect(cleared.confirmation).toBeUndefined();
    expect(assertTypeRequirements('flight', {
      startTimeZone: 'America/New_York',
      endTimeZone: 'Europe/Paris',
    })).toBeNull();
    expect(assertTypeRequirements('dining', {})).toBeNull();
    expect(assertTypeRequirements('lodging', {})).toBeNull();
    expect(assertTypeRequirements('car_service', {})).toBeNull();
    expect(specificFieldsFor('car_service')).not.toContain('roomNumber');
    expect(specificFieldsFor('car_service')).not.toContain('originTimeZone');
  });

  test('shuttle keeps its own confirmation apart from the booking reference', () => {
    const shuttle = {
      type: 'shuttle',
      name: 'Airport shuttle',
      startTime: flight.startTime,
      endTime: flight.endTime,
      origin: 'Hotel',
      originCountry: 'France',
      destination: 'CDG',
      bookingReference: 'BK1',
      confirmation: 'CONF9',
      cost: 40,
    };

    const kept = applyTypeChange(shuttle, 'shuttle', { name: 'Hotel shuttle' });
    expect(kept.name).toBe('Hotel shuttle');
    expect(kept.origin).toBe('Hotel');
    expect(kept.originCountry).toBe('France');
    expect(kept.destination).toBe('CDG');
    expect(kept.bookingReference).toBe('BK1');
    expect(kept.confirmation).toBe('CONF9');
    expect(kept.cost).toBe(40);

    const replaced = applyTypeChange(shuttle, 'shuttle', { confirmation: 'CONF2' });
    expect(replaced.confirmation).toBe('CONF2');
    expect(replaced.bookingReference).toBe('BK1');

    const dining = applyTypeChange(shuttle, 'dining', { confirmation: 'CONF9' });
    expect(dining.type).toBe('dining');
    expect(dining.name).toBe('Airport shuttle');
    expect(dining.startTime).toBe(shuttle.startTime);
    expect(dining.endTime).toBe(shuttle.endTime);
    expect(dining.cost).toBe(40);
    expect(dining.bookingReference).toBe('BK1');
    expect(dining.confirmation).toBeUndefined();
    expect(dining.origin).toBeUndefined();
    expect(dining.originCountry).toBeUndefined();
    expect(dining.destination).toBeUndefined();

    expect(specificFieldsFor('shuttle')).toEqual(expect.arrayContaining([
      'origin',
      'originCountry',
      'destination',
      'confirmation',
    ]));
    expect(specificFieldsFor('shuttle')).not.toContain('roomNumber');
    expect(specificFieldsFor('shuttle')).not.toContain('originTimeZone');
    expect(specificFieldsFor('dining')).not.toContain('confirmation');
    expect(assertTypeRequirements('shuttle', {})).toBeNull();
  });

  test('public transport and walking or cycling are shared fields only', () => {
    expect(ACTIVITY_TYPES).toEqual(expect.arrayContaining([
      'drive',
      'car_service',
      'public_transport',
      'walking_or_cycling',
    ]));
    expect(ACTIVITY_TYPES).not.toContain('car');
    expect(specificFieldsFor('drive')).not.toContain('originTimeZone');
    expect(specificFieldsFor('drive')).not.toContain('destinationTimeZone');
    expect(specificFieldsFor('drive')).not.toContain('roomNumber');

    for (const type of ['public_transport', 'walking_or_cycling']) {
      expect(specificFieldsFor(type)).toEqual([]);
      expect(assertTypeRequirements(type, {})).toBeNull();
    }

    expect(specificFieldsFor('boating')).toEqual(expect.arrayContaining([
      'origin',
      'destination',
      'originTimeZone',
      'destinationTimeZone',
    ]));
    expect(specificFieldsFor('boating')).not.toContain('confirmation');
    expect(specificFieldsFor('boating')).not.toContain('roomNumber');
    expect(specificFieldsFor('boating')).not.toContain('gate');
    expect(assertTypeRequirements('boating', {})).toBeNull();
    expect(assertTypeRequirements('boating', { originTimeZone: 'UTC' })).toBeTruthy();
    expect(assertTypeRequirements('boating', { destinationTimeZone: 'UTC' })).toBeTruthy();
    expect(assertTypeRequirements('boating', {
      originTimeZone: 'America/New_York',
      destinationTimeZone: 'Europe/Paris',
    })).toBeNull();
    expect(ACTIVITY_TYPES).toContain('boating');

    const boating = applyTypeChange(flight, 'boating', {
      origin: 'Miami',
      destination: 'Nassau',
    });
    expect(boating.type).toBe('boating');
    expect(boating.name).toBe('AA 100');
    expect(boating.location).toBe('JFK');
    expect(boating.startTime).toBe(flight.startTime);
    expect(boating.origin).toBe('Miami');
    expect(boating.destination).toBe('Nassau');
    expect(boating.originTimeZone).toBe('America/New_York');
    expect(boating.destinationTimeZone).toBe('Europe/Paris');
    expect(boating.gate).toBeUndefined();
    expect(boating.baggageClaim).toBeUndefined();

    const riding = applyTypeChange(boating, 'train', {});
    expect(riding.origin).toBe('Miami');
    expect(riding.destination).toBe('Nassau');
    expect(riding.originTimeZone).toBe('America/New_York');
    expect(riding.destinationTimeZone).toBe('Europe/Paris');

    const driving = applyTypeChange(boating, 'drive', {});
    expect(driving.originGooglePlaceId).toBeUndefined();
    expect(driving.destinationGooglePlaceId).toBeUndefined();
    expect(driving.type).toBe('drive');
    expect(driving.name).toBe('AA 100');
    expect(driving.location).toBe('JFK');
    expect(driving.startTime).toBe(flight.startTime);
    expect(driving.origin).toBeUndefined();
    expect(driving.destination).toBeUndefined();
    expect(driving.originTimeZone).toBeUndefined();
    expect(driving.destinationTimeZone).toBeUndefined();

    const transit = applyTypeChange(flight, 'public_transport', {});
    expect(transit.type).toBe('public_transport');
    expect(transit.name).toBe('AA 100');
    expect(transit.startTime).toBe(flight.startTime);
    expect(transit.endTime).toBe(flight.endTime);
    expect(transit.location).toBe('JFK');
    expect(transit.planId).toBe('plan-1');
    expect(transit.originTimeZone).toBeUndefined();
    expect(transit.destinationTimeZone).toBeUndefined();
    expect(transit.gate).toBeUndefined();
    expect(transit.baggageClaim).toBeUndefined();

    const stay = {
      type: 'lodging',
      name: 'Inn',
      location: 'Paris',
      cost: 80,
      roomNumber: '12',
      startTime: flight.startTime,
    };
    const walking = applyTypeChange(stay, 'walking_or_cycling', {});
    expect(walking.type).toBe('walking_or_cycling');
    expect(walking.name).toBe('Inn');
    expect(walking.location).toBe('Paris');
    expect(walking.cost).toBe(80);
    expect(walking.startTime).toBe(stay.startTime);
    expect(walking.roomNumber).toBeUndefined();

    const backToHotel = applyTypeChange(walking, 'lodging', {});
    expect(backToHotel.name).toBe('Inn');
    expect(backToHotel.location).toBe('Paris');
    expect(backToHotel.cost).toBe(80);
    expect(backToHotel.roomNumber).toBeUndefined();

    const backToFlight = applyTypeChange(transit, 'flight', {
      originTimeZone: 'America/New_York',
      destinationTimeZone: 'Europe/Paris',
    });
    expect(backToFlight.name).toBe('AA 100');
    expect(backToFlight.location).toBe('JFK');
    expect(backToFlight.gate).toBeUndefined();
    expect(assertTypeRequirements(backToFlight.type, backToFlight)).toBeNull();
  });

  test('drive keeps shared fields, clears specific fields, and car is rejected', () => {
    expect(specificFieldsFor('drive')).toEqual([]);
    expect(assertTypeRequirements('drive', {})).toBeNull();
    expect(activityTypeWriteError('car')).toBe('Activity type car is no longer valid');
    expect(activityTypeWriteError(' Car ')).toBe('Activity type car is no longer valid');
    expect(activityTypeWriteError('drive')).toBeNull();
    expect(ACTIVITY_TYPES).toContain('lodging');
    expect(ACTIVITY_TYPES).not.toContain('hotel');
    expect(activityTypeWriteError('hotel')).toBe('Activity type hotel is no longer valid');
    expect(activityTypeWriteError(' Hotel ')).toBe('Activity type hotel is no longer valid');
    expect(activityTypeWriteError('lodging')).toBeNull();
    expect(activityTypeWriteError('car_service')).toBeNull();
    expect(activityTypeWriteError('balloon')).toBeNull();

    const driving = applyTypeChange(flight, 'drive', {});
    expect(driving.type).toBe('drive');
    expect(driving.name).toBe('AA 100');
    expect(driving.startTime).toBe(flight.startTime);
    expect(driving.endTime).toBe(flight.endTime);
    expect(driving.location).toBe('JFK');
    expect(driving.planId).toBe('plan-1');
    expect(driving.originTimeZone).toBeUndefined();
    expect(driving.destinationTimeZone).toBeUndefined();
    expect(driving.gate).toBeUndefined();
    expect(driving.baggageClaim).toBeUndefined();

    const stay = {
      type: 'lodging',
      name: 'Inn',
      location: 'Paris',
      cost: 80,
      roomNumber: '12',
      bookingReference: 'BK1',
      startTime: flight.startTime,
    };
    const fromHotel = applyTypeChange(stay, 'drive', {});
    expect(fromHotel.type).toBe('drive');
    expect(fromHotel.name).toBe('Inn');
    expect(fromHotel.location).toBe('Paris');
    expect(fromHotel.cost).toBe(80);
    expect(fromHotel.bookingReference).toBe('BK1');
    expect(fromHotel.startTime).toBe(stay.startTime);
    expect(fromHotel.roomNumber).toBeUndefined();
  });

  test('endpoint place ids stay on train and clear on drive', () => {
    const boating = {
      type: 'boating',
      name: 'Harbor',
      origin: 'Miami',
      destination: 'Nassau',
      originGooglePlaceId: 'place-miami',
      destinationGooglePlaceId: 'place-nassau',
    };
    const riding = applyTypeChange(boating, 'train', {});
    expect(riding.origin).toBe('Miami');
    expect(riding.originGooglePlaceId).toBe('place-miami');
    expect(riding.destinationGooglePlaceId).toBe('place-nassau');
    const back = applyTypeChange(riding, 'boating', {});
    expect(back.originGooglePlaceId).toBe('place-miami');
    expect(back.destinationGooglePlaceId).toBe('place-nassau');
    const shuttle = applyTypeChange(back, 'shuttle', {});
    expect(shuttle.originGooglePlaceId).toBe('place-miami');
    const driving = applyTypeChange(back, 'drive', {});
    expect(driving.origin).toBeUndefined();
    expect(driving.originGooglePlaceId).toBeUndefined();
    expect(driving.destinationGooglePlaceId).toBeUndefined();
    const dining = applyTypeChange(boating, 'dining', {});
    expect(dining.originGooglePlaceId).toBeUndefined();
    expect(dining.destinationGooglePlaceId).toBeUndefined();
    const edited = applyTypeChange(boating, 'boating', {
      origin: 'Miami harbor',
      originGooglePlaceId: '',
    });
    expect(edited.origin).toBe('Miami harbor');
    expect(edited.originGooglePlaceId).toBe('');
    expect(edited.destinationGooglePlaceId).toBe('place-nassau');
  });

  test('ferry keeps endpoint place ids with the origin pair and clears them on drive', () => {
    expect(ACTIVITY_TYPES).toContain('ferry');
    expect(specificFieldsFor('ferry')).toEqual(expect.arrayContaining([
      'origin',
      'destination',
      'originGooglePlaceId',
      'destinationGooglePlaceId',
      'originTimeZone',
      'destinationTimeZone',
    ]));
    expect(specificFieldsFor('ferry')).not.toContain('confirmation');
    expect(specificFieldsFor('ferry')).not.toContain('roomNumber');
    expect(specificFieldsFor('ferry')).not.toContain('gate');
    expect(assertTypeRequirements('ferry', {})).toBeNull();
    expect(assertTypeRequirements('ferry', { originTimeZone: 'UTC' })).toBeTruthy();
    expect(assertTypeRequirements('ferry', {
      originTimeZone: 'UTC',
      destinationTimeZone: 'America/New_York',
    })).toBeNull();

    const ferry = {
      type: 'ferry',
      name: 'Crossing',
      origin: 'Pier 52',
      destination: 'Island',
      originGooglePlaceId: 'place-pier',
      destinationGooglePlaceId: 'place-island',
    };
    for (const type of ['train', 'shuttle', 'cruise', 'boating']) {
      const next = applyTypeChange(ferry, type, {});
      expect(next.originGooglePlaceId).toBe('place-pier');
      expect(next.destinationGooglePlaceId).toBe('place-island');
      const back = applyTypeChange(next, 'ferry', {});
      expect(back.originGooglePlaceId).toBe('place-pier');
      expect(back.destinationGooglePlaceId).toBe('place-island');
    }
    const driving = applyTypeChange(ferry, 'drive', {});
    expect(driving.originGooglePlaceId).toBeUndefined();
    expect(driving.destinationGooglePlaceId).toBeUndefined();
    expect(driving.origin).toBeUndefined();
    const dining = applyTypeChange(ferry, 'dining', {});
    expect(dining.originGooglePlaceId).toBeUndefined();
    expect(dining.destinationGooglePlaceId).toBeUndefined();

    const fromFlight = applyTypeChange({
      type: 'flight',
      name: 'AA 100',
      legs: [{
        origin: 'Pier 52',
        destination: 'Island',
        originTimeZone: 'UTC',
        destinationTimeZone: 'America/New_York',
      }],
    }, 'ferry', {});
    expect(fromFlight.origin).toBe('Pier 52');
    expect(fromFlight.destination).toBe('Island');
    expect(fromFlight.originGooglePlaceId).toBeUndefined();
  });

  test('changing to or from activity keeps shared location fields', () => {
    const dining = {
      type: 'dining',
      name: 'Lunch',
      location: 'Cafe Paris',
      googlePlaceId: 'place-cafe',
      startTime: flight.startTime,
      endTime: flight.endTime,
    };

    const asActivity = applyTypeChange(dining, 'activity', {});
    expect(asActivity.type).toBe('activity');
    expect(asActivity.location).toBe('Cafe Paris');
    expect(asActivity.googlePlaceId).toBe('place-cafe');
    expect(asActivity.name).toBe('Lunch');

    const backToDining = applyTypeChange(asActivity, 'dining', {});
    expect(backToDining.type).toBe('dining');
    expect(backToDining.location).toBe('Cafe Paris');
    expect(backToDining.googlePlaceId).toBe('place-cafe');

    const edited = applyTypeChange(asActivity, 'activity', {
      location: 'Louvre',
      googlePlaceId: 'place-louvre',
    });
    expect(edited.type).toBe('activity');
    expect(edited.location).toBe('Louvre');
    expect(edited.googlePlaceId).toBe('place-louvre');
    expect(specificFieldsFor('activity')).toEqual([]);
    expect(assertTypeRequirements('activity', {})).toBeNull();
  });

  test('changing to or from activity keeps shared URL links', () => {
    const links = [{ linkName: 'Menu', linkUrl: 'https://example.com/menu', linkTitle: 'Cafe menu' }];
    const dining = {
      type: 'dining',
      name: 'Lunch',
      urlLinks: links,
      startTime: flight.startTime,
      endTime: flight.endTime,
    };

    const asActivity = applyTypeChange(dining, 'activity', {});
    expect(asActivity.type).toBe('activity');
    expect(asActivity.urlLinks).toEqual(links);

    const backToDining = applyTypeChange(asActivity, 'dining', {});
    expect(backToDining.type).toBe('dining');
    expect(backToDining.urlLinks).toEqual(links);
  });
});
