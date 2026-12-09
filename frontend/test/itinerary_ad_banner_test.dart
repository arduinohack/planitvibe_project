import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/itinerary_ads.dart';
import 'package:planitvibe_frontend/widgets/itinerary_ad_banner.dart';

void main() {
  test('a missing showAds flag stays off', () {
    expect(showAdsFromJson(null), isFalse);
    expect(showAdsFromJson({}), isFalse);
    expect(showAdsFromJson({'showAds': false}), isFalse);
    expect(showAdsFromJson({'showAds': 'true'}), isFalse);
    expect(showAdsFromJson({'showAds': true}), isTrue);
  });

  testWidgets('a free itinerary shows one advertisement banner', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Text('Header'),
              ItineraryAdBanner(showAds: true),
              Text('Day 1'),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Advertisement'), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('itinerary-ad-banner'))).height, 72);
  });

  testWidgets('a hidden banner leaves no gap under the header', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Text('Header'),
              ItineraryAdBanner(showAds: false),
              Text('Day 1'),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Advertisement'), findsNothing);
    expect(find.byKey(const Key('itinerary-ad-banner')), findsNothing);
    final header = tester.getRect(find.text('Header'));
    final day = tester.getRect(find.text('Day 1'));
    expect(day.top, header.bottom);
  });
}
