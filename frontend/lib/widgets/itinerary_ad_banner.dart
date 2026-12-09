import 'package:flutter/material.dart';

/// One itinerary placeholder. Hidden memberships take no space.
class ItineraryAdBanner extends StatelessWidget {
  final bool showAds;

  const ItineraryAdBanner({super.key, required this.showAds});

  @override
  Widget build(BuildContext context) {
    if (!showAds) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SizedBox(
        key: const Key('itinerary-ad-banner'),
        height: 72,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: const Center(
            child: Text(
              'Advertisement',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
    );
  }
}
