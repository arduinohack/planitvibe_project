import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/api/plan_title_image.dart';
import 'package:planitvibe_frontend/utils/plan_pdf.dart';
import 'package:planitvibe_frontend/utils/stencil_image.dart';
import 'package:planitvibe_frontend/utils/stencil_picker.dart';
import 'package:planitvibe_frontend/widgets/plan_title_image.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

Uint8List get _pngBytes => Uint8List.fromList(base64Decode(_png));

final _jpeg = Uint8List.fromList(const [0xff, 0xd8, 0xff, 0xd9]);

void main() {
  test('a title image is drawn on the first page with the plan name', () async {
    final withBanner = await buildPlanPdf(
      name: 'Paris Trip',
      destination: 'Paris',
      start: '10/05/26',
      end: '10/06/26',
      rows: const [],
      titleImage: _pngBytes,
    );
    final plain = await buildPlanPdf(
      name: 'Paris Trip',
      destination: 'Paris',
      start: '10/05/26',
      end: '10/06/26',
      rows: const [],
    );
    final bannerText = _pdfText(withBanner);
    final plainText = _pdfText(plain);
    // The PDF font draws each word as its own text operator.
    expect(_shownWords(bannerText), contains('Paris Trip'));
    expect(
      bannerText,
      contains(RegExp(r'1 0 0 1 10 8 cm 1 1 1 rg BT /F3 16 Tf')),
    );
    expect(bannerText, contains(RegExp(r'/Subtype\s*/Image')));
    expect(plainText, isNot(contains(RegExp(r'/Subtype\s*/Image'))));
    expect(_shownWords(plainText), contains('Paris Trip'));
  });

  testWidgets('no title image keeps the plain plan name', (tester) async {
    await _pump(
      tester,
      canEdit: false,
      load: () async => const PlanTitleImageResult(status: 404),
    );
    expect(find.text('Paris Trip'), findsOneWidget);
    expect(find.byKey(const Key('plan-title-banner')), findsNothing);
    expect(find.text('Use my stencil'), findsNothing);
    expect(find.text('Upload JPEG'), findsNothing);
    expect(find.text('Remove'), findsNothing);
    expect(find.text('Print'), findsOneWidget);
  });

  testWidgets('a cached banner shows the name on the image', (tester) async {
    final cache = PlanTitleImageCache()..write('plan-1', _pngBytes);
    var loads = 0;
    await _pump(
      tester,
      cache: cache,
      canEdit: false,
      load: () async {
        loads += 1;
        return const PlanTitleImageResult(status: 404);
      },
    );
    expect(loads, 0);
    expect(find.byKey(const Key('plan-title-banner')), findsOneWidget);
    expect(find.text('Paris Trip'), findsOneWidget);
  });

  testWidgets('an editor can apply a stencil, upload, and remove', (tester) async {
    final cache = PlanTitleImageCache();
    Uint8List? stored;
    var stencilPosts = 0;
    var uploads = 0;
    var removes = 0;

    await _pump(
      tester,
      cache: cache,
      canEdit: true,
      load: () async {
        final bytes = stored;
        if (bytes == null) return const PlanTitleImageResult(status: 404);
        return PlanTitleImageResult(status: 200, bytes: bytes);
      },
      applyStencil: () async {
        stencilPosts += 1;
        stored = _pngBytes;
        return const PlanTitleImageWriteResult(status: 200);
      },
      upload: (filename, bytes) async {
        uploads += 1;
        expect(filename, 'banner.JPEG');
        expect(bytes, _jpeg);
        stored = _pngBytes;
        return const PlanTitleImageWriteResult(status: 200);
      },
      remove: () async {
        removes += 1;
        stored = null;
        return const PlanTitleImageWriteResult(status: 204);
      },
      pick: () async => StencilPickResult.file(
        StencilPickedFile(filename: 'banner.JPEG', bytes: _jpeg),
      ),
    );

    expect(find.text('Header image'), findsOneWidget);
    expect(find.byKey(const Key('plan-title-banner')), findsNothing);

    await tester.tap(find.text('Use my stencil'));
    await tester.pump();
    await tester.pump();
    expect(stencilPosts, 1);
    expect(find.byKey(const Key('plan-title-banner')), findsOneWidget);
    expect(cache.read('plan-1'), isNotNull);

    cache.write('plan-1', null);
    stored = null;
    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.pump();
    expect(removes, 1);
    expect(find.byKey(const Key('plan-title-banner')), findsNothing);
    expect(cache.read('plan-1'), isNull);

    await tester.tap(find.text('Upload JPEG'));
    await tester.pump();
    await tester.pump();
    expect(uploads, 1);
    expect(find.byKey(const Key('plan-title-banner')), findsOneWidget);
  });

  testWidgets('a non-JPEG is not uploaded', (tester) async {
    var uploads = 0;
    await _pump(
      tester,
      canEdit: true,
      load: () async => const PlanTitleImageResult(status: 404),
      upload: (filename, bytes) async {
        uploads += 1;
        return const PlanTitleImageWriteResult(status: 200);
      },
      pick: () async => StencilPickResult.file(
        StencilPickedFile(filename: 'notes.png', bytes: _pngBytes),
      ),
    );

    await tester.tap(find.text('Upload JPEG'));
    await tester.pump();
    await tester.pump();
    expect(uploads, 0);
    expect(find.text(stencilTypeMessage), findsOneWidget);
  });
}

String _pdfText(Uint8List bytes) {
  final source = latin1.decode(bytes, allowInvalid: true);
  final buffer = StringBuffer(source);
  final streams = RegExp(
    r'stream\r?\n([\s\S]*?)\r?\nendstream',
  ).allMatches(source);
  for (final match in streams) {
    try {
      buffer.write(
        latin1.decode(zlib.decode(latin1.encode(match.group(1)!)), allowInvalid: true),
      );
    } catch (_) {}
  }
  return buffer.toString();
}

/// Joins PDF text-show literals so a name split across words reads as one line.
String _shownWords(String pdf) {
  return RegExp(r'\(((?:\\.|[^\\)])*)\)\]TJ')
      .allMatches(pdf)
      .map((match) => match.group(1)!)
      .join(' ');
}

Future<void> _pump(
  WidgetTester tester, {
  required bool canEdit,
  required Future<PlanTitleImageResult> Function() load,
  PlanTitleImageCache? cache,
  Future<PlanTitleImageWriteResult> Function()? applyStencil,
  Future<PlanTitleImageWriteResult> Function(String filename, Uint8List bytes)?
  upload,
  Future<PlanTitleImageWriteResult> Function()? remove,
  Future<StencilPickResult> Function()? pick,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PlanTitleImageHeader(
          planId: 'plan-1',
          planName: 'Paris Trip',
          token: 'token',
          canEdit: canEdit,
          cache: cache ?? PlanTitleImageCache(),
          trailing: const Text('Print'),
          load: load,
          applyStencil: applyStencil,
          upload: upload,
          remove: remove,
          pickFile: pick,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}
