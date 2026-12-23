import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity_attachment.dart';
import 'package:planitvibe_frontend/utils/activity_attachment.dart';
import 'package:planitvibe_frontend/utils/attachment_picker.dart';
import 'package:planitvibe_frontend/widgets/activity_attachments.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

ActivityAttachment _file({
  required String id,
  required String filename,
  required String uploadedBy,
  String mimeType = 'image/png',
  int size = 1536,
}) {
  return ActivityAttachment(
    id: id,
    activityId: '',
    planId: 'plan-1',
    uploadedBy: uploadedBy,
    filename: filename,
    mimeType: mimeType,
    size: size,
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required String? role,
  required String? userId,
  required List<ActivityAttachment> items,
  Future<ActivityAttachmentWriteResult> Function(
    String filename,
    Uint8List bytes,
  )?
  upload,
  Future<ActivityAttachmentWriteResult> Function(String attachmentId)? remove,
}) async {
  var current = List<ActivityAttachment>.of(items);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ActivityAttachmentsPanel(
          title: 'Plan Attachments',
          storedRole: role,
          userId: userId,
          canDeleteItem: (_) => canDeletePlanAttachment(role),
          loadAttachments: () async {
            return ActivityAttachmentListResult(
              status: 200,
              attachments: current,
            );
          },
          uploadAttachment: (filename, bytes) async {
            if (upload != null) return upload(filename, bytes);
            current = [
              ...current,
              _file(id: 'new', filename: filename, uploadedBy: userId ?? ''),
            ];
            return const ActivityAttachmentWriteResult(status: 201);
          },
          fetchFile: (id) async => ActivityAttachmentFileResult(
            status: 200,
            bytes: Uint8List.fromList(base64Decode(_png)),
            mimeType: 'image/png',
          ),
          deleteAttachment: (id) async {
            if (remove != null) return remove(id);
            current = [
              for (final item in current)
                if (item.id != id) item,
            ];
            return const ActivityAttachmentWriteResult(status: 200);
          },
          pickFile: () async => AttachmentPickResult.file(
            PickedAttachmentFile(
              filename: 'note.pdf',
              bytes: Uint8List.fromList(const [37, 80, 68, 70]),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('a guest sees plan files and View, and no Add or Delete', (
    tester,
  ) async {
    await _pump(
      tester,
      role: 'Guest',
      userId: 'gus',
      items: [
        _file(
          id: '1',
          filename: 'itinerary.pdf',
          uploadedBy: 'ada',
          mimeType: 'application/pdf',
        ),
      ],
    );

    expect(find.text('Plan Attachments'), findsOneWidget);
    expect(find.text('itinerary.pdf'), findsOneWidget);
    expect(find.text('View'), findsOneWidget);
    expect(find.text('Add attachment'), findsNothing);
    expect(find.byTooltip('Delete attachment'), findsNothing);
  });

  testWidgets('an owner can add a plan file', (tester) async {
    await _pump(
      tester,
      role: 'Owner',
      userId: 'ada',
      items: [_file(id: '1', filename: 'photo.jpg', uploadedBy: 'ada')],
    );

    expect(find.text('Add attachment'), findsOneWidget);
    expect(find.byTooltip('Delete attachment'), findsOneWidget);

    await tester.tap(find.text('Add attachment'));
    await tester.pump();
    await tester.pump();

    expect(find.text('note.pdf'), findsOneWidget);
    expect(find.text('photo.jpg'), findsOneWidget);
  });

  testWidgets('a collaborator can delete a plan file they did not upload', (
    tester,
  ) async {
    String? deleted;
    await _pump(
      tester,
      role: 'Collaborator',
      userId: 'ada',
      items: [
        _file(id: 'theirs', filename: 'theirs.png', uploadedBy: 'gus'),
      ],
      remove: (id) async {
        deleted = id;
        return const ActivityAttachmentWriteResult(status: 200);
      },
    );

    expect(find.byTooltip('Delete attachment'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete attachment'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pump();
    await tester.pump();

    expect(deleted, 'theirs');
  });
}
