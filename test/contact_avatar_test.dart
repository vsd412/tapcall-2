import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tapcall_two/caregiver.dart' show deviceTools;
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/editor.dart';

final pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGN4WzENAARRAfw/lqImAAAAAElFTkSuQmCC',
);

class _Gallery extends Fake implements ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    expect(source, ImageSource.gallery);
    return XFile.fromData(pixel, mimeType: 'image/png');
  }
}

void main() {
  final requests = <String>[];
  Person? saved;

  Future<void> open(WidgetTester t, {Uint8List? lookup, Person? person}) async {
    saved = null;
    requests.clear();
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      expect(call.method, 'contactPhoto');
      requests.add(call.arguments as String);
      return lookup;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () async {
                saved = await Navigator.push<Person>(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        ContactEditor(person: person, picker: _Gallery()),
                  ),
                );
              },
              child: const Text('Open'),
            );
          },
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    if (person == null) {
      await t.enterText(find.byType(TextField).first, 'Anna');
      await t.enterText(find.byType(TextField).last, '2345 6789');
    }
  }

  Future<void> save(WidgetTester t) async {
    await t.ensureVisible(find.text('Save'));
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(saved?.name, 'Anna');
    expect(saved?.number, '85223456789');
  }

  testWidgets('new contact imports the normalized number’s photo once', (
    t,
  ) async {
    await open(t, lookup: pixel);
    await save(t);
    expect(saved!.photo, pixel);
    expect(requests, ['85223456789']);
  });

  testWidgets('missing photo still saves the new contact', (t) async {
    await open(t);
    await save(t);
    expect(saved!.photo, isNull);
    expect(requests, ['85223456789']);
  });

  testWidgets('gallery choice skips automatic lookup', (t) async {
    await open(t);
    final button = t.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Choose photo'),
    );
    await t.runAsync(button.onPressed! as Future<void> Function());
    await t.pump();
    expect(find.text('Remove'), findsOneWidget);
    await save(t);
    expect(saved!.photo, isNotEmpty);
    expect(requests, isEmpty);
  });

  testWidgets('removing a fetched photo suppresses automatic re-import', (
    t,
  ) async {
    await open(t, lookup: pixel);
    await t.tap(find.text('Contacts photo'));
    await t.pump();
    await t.tap(find.text('Remove'));
    await t.pump();
    expect(find.text('A'), findsOneWidget);
    await save(t);
    expect(saved!.photo, isNull);
    expect(requests, ['85223456789']);
  });

  testWidgets('editing a contact with no photo keeps the initial', (t) async {
    await open(t, lookup: pixel, person: const Person('Anna', '85223456789'));
    await save(t);
    expect(saved!.photo, isNull);
    expect(requests, isEmpty);
  });
}
