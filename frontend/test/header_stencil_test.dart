import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/api/user_stencil.dart';
import 'package:planitvibe_frontend/providers/user_provider.dart';
import 'package:planitvibe_frontend/screens/user_profile_screen.dart';
import 'package:planitvibe_frontend/utils/stencil_image.dart';
import 'package:planitvibe_frontend/utils/stencil_picker.dart';
import 'package:planitvibe_frontend/widgets/header_stencil.dart';
import 'package:provider/provider.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

Uint8List get _pngBytes => Uint8List.fromList(base64Decode(_png));

final _jpeg = Uint8List.fromList(const [0xff, 0xd8, 0xff, 0xd9]);

void main() {
  test('accepts a small JPEG and rejects other bytes and oversize files', () {
    expect(stencilUploadRejection(_jpeg), isNull);
    expect(stencilUploadName(r'C:\photos\Header.JPEG'), 'Header.JPEG');
    expect(stencilUploadName('picture.png'), 'stencil.jpg');
    expect(
      stencilUploadRejection(_pngBytes),
      stencilTypeMessage,
    );

    final big = Uint8List(stencilMaxBytes + 1);
    big[0] = 0xff;
    big[1] = 0xd8;
    big[2] = 0xff;
    expect(stencilUploadRejection(big), stencilSizeMessage);
    expect(stencilUploadRejection(Uint8List(stencilMaxBytes)..setAll(0, _jpeg)), isNull);
  });

  testWidgets('profile settings show the header stencil section', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: const MaterialApp(home: UserProfileScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Header stencil'), findsOneWidget);
    expect(find.text('Upload JPEG'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    expect(find.text('No header stencil'), findsOneWidget);
  });

  testWidgets('shows a placeholder until a stencil is loaded', (tester) async {
    await _pump(
      tester,
      load: () async => const StencilImageResult(status: 404),
    );

    expect(find.text('Header stencil'), findsOneWidget);
    expect(find.text('No header stencil'), findsOneWidget);
    expect(find.byKey(const Key('header-stencil-preview')), findsNothing);
  });

  testWidgets('shows the current stencil image', (tester) async {
    await _pump(
      tester,
      load: () async => StencilImageResult(status: 200, bytes: _pngBytes),
    );

    expect(find.byKey(const Key('header-stencil-preview')), findsOneWidget);
    expect(find.text('No header stencil'), findsNothing);
  });

  testWidgets('upload posts the JPEG and refreshes the preview', (tester) async {
    Uint8List? stored;
    String? sentName;
    var uploads = 0;

    await _pump(
      tester,
      load: () async {
        final bytes = stored;
        if (bytes == null) return const StencilImageResult(status: 404);
        return StencilImageResult(status: 200, bytes: bytes);
      },
      upload: (filename, bytes) async {
        uploads += 1;
        sentName = filename;
        stored = _pngBytes;
        expect(bytes, _jpeg);
        return const StencilWriteResult(status: 200);
      },
      pick: () async => StencilPickResult.file(
        StencilPickedFile(filename: 'trip header.JPEG', bytes: _jpeg),
      ),
    );

    expect(find.text('No header stencil'), findsOneWidget);

    await tester.tap(find.text('Upload JPEG'));
    await tester.pump();
    await tester.pump();

    expect(uploads, 1);
    expect(sentName, 'trip header.JPEG');
    expect(find.byKey(const Key('header-stencil-preview')), findsOneWidget);
    expect(find.text('No header stencil'), findsNothing);
  });

  testWidgets('a non-JPEG is not uploaded', (tester) async {
    var uploads = 0;
    await _pump(
      tester,
      load: () async => const StencilImageResult(status: 404),
      upload: (filename, bytes) async {
        uploads += 1;
        return const StencilWriteResult(status: 200);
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
    expect(find.text('No header stencil'), findsOneWidget);
  });

  testWidgets('remove deletes the stencil and clears the preview', (tester) async {
    var removed = 0;
    await _pump(
      tester,
      load: () async => StencilImageResult(status: 200, bytes: _pngBytes),
      remove: () async {
        removed += 1;
        return const StencilWriteResult(status: 204);
      },
    );

    expect(find.byKey(const Key('header-stencil-preview')), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.pump();

    expect(removed, 1);
    expect(find.byKey(const Key('header-stencil-preview')), findsNothing);
    expect(find.text('No header stencil'), findsOneWidget);
  });
}

Future<void> _pump(
  WidgetTester tester, {
  required Future<StencilImageResult> Function() load,
  Future<StencilWriteResult> Function(String filename, Uint8List bytes)? upload,
  Future<StencilWriteResult> Function()? remove,
  Future<StencilPickResult> Function()? pick,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: HeaderStencilPanel(
          load: load,
          upload: upload ?? (filename, bytes) async => const StencilWriteResult(status: 200),
          remove: remove ?? () async => const StencilWriteResult(status: 204),
          pickFile: pick,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}
