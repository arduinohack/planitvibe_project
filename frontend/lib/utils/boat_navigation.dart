/// Stored user preference for the Boating Directions icon.
const boatNavigationCmap = 'cmap';
const boatNavigationNavionics = 'navionics';
const boatNavigationGoogleMaps = 'google_maps';

/// Free C-MAP web chart viewer.
const boatNavigationDefault = boatNavigationCmap;

const boatNavigationChoices = <String>[
  boatNavigationCmap,
  boatNavigationNavionics,
  boatNavigationGoogleMaps,
];

/// Missing or unknown values stay on the C-MAP chart viewer.
String boatNavigationValue(String? raw) {
  final value = (raw ?? '').trim().toLowerCase();
  if (boatNavigationChoices.contains(value)) return value;
  return boatNavigationDefault;
}

String boatNavigationLabel(String value) {
  switch (boatNavigationValue(value)) {
    case boatNavigationNavionics:
      return 'Navionics';
    case boatNavigationGoogleMaps:
      return 'Google Maps';
    default:
      return 'C-MAP';
  }
}

/// Place ID when the activity has one. Otherwise the Location text.
String boatNavigationTarget({
  required String googlePlaceId,
  required String location,
}) {
  final id = googlePlaceId.trim();
  if (id.isNotEmpty) return id;
  return location.trim();
}

/// Chart or map for one Boating destination. Null when there is no target.
Uri? boatNavigationUri({
  required String service,
  required String googlePlaceId,
  required String location,
}) {
  final id = googlePlaceId.trim();
  final place = location.trim();
  final target = boatNavigationTarget(googlePlaceId: id, location: place);
  if (target.isEmpty) return null;
  switch (boatNavigationValue(service)) {
    case boatNavigationGoogleMaps:
      final query = <String, String>{
        'api': '1',
        'query': place.isNotEmpty ? place : id,
      };
      if (id.isNotEmpty) query['query_place_id'] = id;
      return Uri.https('www.google.com', '/maps/search/', query);
    case boatNavigationNavionics:
      return Uri.https('webapp.navionics.com', '/', {'q': target});
    default:
      return Uri.https('appchart.c-map.com', '/', {'q': target});
  }
}
