/// Itinerary `showAds`. Missing or any value other than true stays off.
bool showAdsFromJson(Object? json) {
  if (json is! Map) return false;
  return json['showAds'] == true;
}
