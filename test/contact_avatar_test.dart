import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/contact_tile.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/editor.dart';
import 'package:tapcall_two/photo_cropper.dart';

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
    expect(maxWidth, 1200);
    expect(maxHeight, 1200);
    expect(requestFullMetadata, false);
    // Three vertical bands: red, green and blue.
    final stripes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAGAAAAAgCAIAAABiouoDAAAAbklEQVR4nO2QwQkAMAyEsv/S7RSJCMK9T3HezOp23w8Adv8C0QC7f4FogN2/QDTA7l8gGmD3LxANsPsXiAbY/QtEA+z+BaIBdv8C0QC7f4FogN2/QDTA7l8gGmD3LxANsPsXiAbY/QtEA+z+24APC2z0poy+bIMAAAAASUVORK5CYII=',
    );
    return XFile.fromData(stripes, mimeType: 'image/png');
  }
}

void main() {
  Person? saved;

  Future<void> open(WidgetTester t, {Person? person}) async {
    saved = null;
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

  // Codec and PNG encoding callbacks need the real engine event loop.
  Future<void> tapAndWait(
    WidgetTester t,
    String label,
    bool Function() ready,
  ) async {
    await t.runAsync(() async {
      await t.tap(find.text(label));
      final elapsed = Stopwatch()..start();
      while (!ready() && elapsed.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        await t.pump(const Duration(milliseconds: 32));
      }
      expect(ready(), isTrue);
    });
    await t.pumpAndSettle();
  }

  testWidgets('gallery crop supports zoom, pan and icon shape selection', (
    t,
  ) async {
    await open(t, person: const Person('Anna', '85223456789'));
    await tapAndWait(
      t,
      'Choose photo',
      () => find.byType(PhotoCropperPage).evaluate().isNotEmpty,
    );
    await t.tap(find.byTooltip('Rounded square'));
    await t.tap(find.byType(Slider));
    await t.pump();
    expect(t.widget<Slider>(find.byType(Slider)).value, greaterThan(1));
    await t.drag(
      find.byWidgetPredicate(
        (w) => w is GestureDetector && w.onScaleStart != null,
      ),
      const Offset(2000, 0),
    );
    await tapAndWait(
      t,
      'Confirm',
      () => find.byType(PhotoCropperPage).evaluate().isEmpty,
    );
    await save(t);
    expect(saved!.avatarShape, AvatarShape.roundedSquare);
    final png = ByteData.sublistView(saved!.photo!);
    expect([png.getUint32(16), png.getUint32(20)], [224, 224]);
    await t.runAsync(() async {
      final codec = await ui.instantiateImageCodec(saved!.photo!);
      final frame = await codec.getNextFrame();
      try {
        final rgba = await frame.image.toByteData();
        // Panning fully right selects the leftmost (red) band.
        expect(rgba!.getUint32(4 * (112 * 224 + 112)), 0xff0000ff);
      } finally {
        frame.image.dispose();
        codec.dispose();
      }
    });
  });

  testWidgets('removing a photo restores the initial', (t) async {
    await open(
      t,
      person: Person('Anna', '85223456789', pixel, AvatarShape.roundedSquare),
    );
    await t.tap(find.text('Remove'));
    await t.pump();
    expect(find.text('A'), findsOneWidget);
    await t.tap(find.byTooltip('Round'));
    await save(t);
    expect(saved!.photo, isNull);
    expect(saved!.avatarShape, AvatarShape.circle);
  });

  testWidgets('contact book persists shapes and home tile sizes to 25% area', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final book = ContactBook();
    await book.write([
      Person('Square', '85212345678', pixel, AvatarShape.roundedSquare),
      Person('Round', '85287654321', pixel, AvatarShape.circle),
    ]);
    final stored = (await book.read()).cast<Person>();
    expect(stored.first.avatarShape, AvatarShape.roundedSquare);
    expect(stored.last.avatarShape, AvatarShape.circle);
    for (final shape in AvatarShape.values) {
      await t.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 240,
              height: 120,
              child: HomeActionTile(
                item: Person('A', '123', pixel, shape),
                onTap: () {},
              ),
            ),
          ),
        ),
      );
      final image = find.byType(Image);
      expect(
        find.ancestor(
          of: image,
          matching: find.byType(
            shape == AvatarShape.circle ? ClipOval : ClipRRect,
          ),
        ),
        findsOneWidget,
      );
      const area = 240 * 120 * .25;
      expect(
        t.getSize(image).width,
        closeTo(
          math.sqrt(area / (shape == AvatarShape.circle ? math.pi / 4 : 1)),
          .01,
        ),
      );
    }
  });
}
