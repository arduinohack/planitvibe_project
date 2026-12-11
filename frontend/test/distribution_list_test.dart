import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/distribution_list.dart';

void main() {
  test('only an Owner or Collaborator can copy the list', () {
    expect(mayCopyDistributionList('Owner'), isTrue);
    expect(mayCopyDistributionList('Collaborator'), isTrue);
    expect(mayCopyDistributionList('Guest'), isFalse);
    expect(mayCopyDistributionList('Wanderer'), isFalse);
    expect(mayCopyDistributionList(null), isFalse);
  });

  test('the include switch uses the plan type word', () {
    expect(includeAudienceTitle('trip'), 'Include attendees');
    expect(includeAudienceTitle('plan'), 'Include guests');
    expect(includeAudienceTitle(' event '), 'Include attendees');
    expect(includeAudienceTitle(null), 'Include attendees');
  });

  test('plain joins emails and labeled uses the server string', () {
    expect(
      distributionPasteText(
        emails: const ['ada@example.com', 'grace@example.com'],
        labeled: 'Ada (Organizer) <ada@example.com>',
        format: 'plain',
      ),
      'ada@example.com, grace@example.com',
    );
    expect(
      distributionPasteText(
        emails: const ['ada@example.com'],
        labeled: 'Ada (Organizer) <ada@example.com>',
        format: 'labeled',
      ),
      'Ada (Organizer) <ada@example.com>',
    );
    expect(copiedAddressesMessage(0), 'Copied 0 addresses');
    expect(copiedAddressesMessage(1), 'Copied 1 address');
    expect(copiedAddressesMessage(5), 'Copied 5 addresses');
  });
}
