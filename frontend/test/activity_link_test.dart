import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/activity_link.dart';
import 'package:planitvibe_frontend/utils/plan_pdf.dart';

void main() {
  test('a link uses the page title, then a typed name, then the URL', () {
    expect(
      activityLinkLabel(
        linkTitle: 'Boarding pass',
        linkName: 'Check in',
        linkUrl: 'https://example.com/check',
      ),
      'Boarding pass',
    );
    expect(
      activityLinkLabel(
        linkTitle: '  ',
        linkName: 'Check in',
        linkUrl: 'https://example.com/check',
      ),
      'Check in',
    );
    expect(
      activityLinkLabel(
        linkTitle: '',
        linkName: '',
        linkUrl: 'https://example.com/check',
      ),
      'https://example.com/check',
    );
  });

  test('an airline name fills only an empty service provider', () {
    expect(
      serviceProviderForAirline(current: '', airlineName: 'Delta Air Lines'),
      'Delta Air Lines',
    );
    expect(
      serviceProviderForAirline(current: '  ', airlineName: 'Delta Air Lines'),
      'Delta Air Lines',
    );
    expect(
      serviceProviderForAirline(current: 'United', airlineName: 'Delta Air Lines'),
      'United',
    );
    expect(
      serviceProviderForAirline(current: '', airlineName: '  '),
      '',
    );
  });

  test('a saved link title can be printed', () async {
    final bytes = await buildPlanPdf(
      name: 'Trip',
      destination: '',
      start: '',
      end: '',
      rows: const [
        PlanPdfRow(
          dayHeader: 'Day 1',
          type: 'Dining',
          name: 'Dinner',
          start: '',
          end: '',
          duration: '',
          location: '',
          details: '',
          bookingReference: '',
          cost: '',
          gate: '',
          baggageClaim: '',
          roomNumber: '',
          serviceProvider: '',
          links: [
            PlanPdfLink(label: 'Boarding pass', url: 'https://example.com/check'),
          ],
        ),
      ],
    );
    expect(bytes, isNotEmpty);
  });
}
