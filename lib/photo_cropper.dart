import 'dart:async';
import 'package:image_picker/image_picker.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'avatar.dart';
import 'contacts.dart';
import 'words.dart';

typedef CropResult = ({Uint8List bytes, AvatarShape shape});

Future<CropResult?> chooseAvatarPhoto(
  BuildContext context,
  AvatarShape shape, {
  ImagePicker? picker,
  required double maxSize,
}) async {
  final file = await (picker ?? ImagePicker()).pickImage(
    source: ImageSource.gallery,
    maxWidth: maxSize,
    maxHeight: maxSize,
    requestFullMetadata: false,
  );
  if (file == null) return null;
  final codec = await ui.instantiateImageCodec(await file.readAsBytes());
  try {
    final frame = await codec.getNextFrame();
    if (!context.mounted) {
      frame.image.dispose();
      return null;
    }
    final route = MaterialPageRoute<CropResult>(
      builder: (_) => PhotoCropperPage(frame.image, shape),
    );
    final result = Navigator.push(context, route);
    unawaited(route.completed.whenComplete(frame.image.dispose));
    return await result;
  } finally {
    codec.dispose();
  }
}

class PhotoCropperPage extends StatefulWidget {
  const PhotoCropperPage(this.image, this.shape, {super.key});
  final ui.Image image;
  final AvatarShape shape;
  @override
  State<PhotoCropperPage> createState() => _PhotoCropperPageState();
}

class _PhotoCropperPageState extends State<PhotoCropperPage> {
  late var shape = widget.shape;
  late final image = widget.image;
  late Offset center = Offset(image.width / 2, image.height / 2);
  double zoom = 1, startZoom = 1;
  Offset anchor = Offset.zero;
  bool exporting = false;
  double get side => math.min(image.width, image.height) / zoom;
  Rect get source => Rect.fromCenter(center: center, width: side, height: side);

  void transform(double scale, Offset focus, Offset relative) {
    setState(() {
      zoom = scale.clamp(1, 4);
      final position = focus - relative * side;
      center = Offset(
        position.dx.clamp(side / 2, image.width - side / 2),
        position.dy.clamp(side / 2, image.height - side / 2),
      );
    });
  }

  Future<void> confirm() async {
    if (exporting) return;
    setState(() => exporting = true);
    final selection = shape;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      source,
      const Rect.fromLTWH(0, 0, 224, 224),
      Paint()..filterQuality = FilterQuality.high,
    );
    final picture = recorder.endRecording();
    try {
      final output = await picture.toImage(224, 224);
      try {
        final data = await output.toByteData(format: ui.ImageByteFormat.png);
        if (mounted && data != null && ModalRoute.of(context)!.isCurrent) {
          Navigator.pop(context, (
            bytes: data.buffer.asUint8List(),
            shape: selection,
          ));
        }
      } finally {
        output.dispose();
      }
    } finally {
      picture.dispose();
      if (mounted) setState(() => exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    return Scaffold(
      appBar: AppBar(title: Text(w.pick('Crop photo', '裁切相片', '裁剪照片'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final size = math.min(bounds.maxWidth, bounds.maxHeight);
                  Offset relative(Offset p) => p / size - const Offset(.5, .5);
                  return Center(
                    child: GestureDetector(
                      onScaleStart: (d) {
                        startZoom = zoom;
                        anchor = center + relative(d.localFocalPoint) * side;
                      },
                      onScaleUpdate: (d) => transform(
                        startZoom * d.scale,
                        anchor,
                        relative(d.localFocalPoint),
                      ),
                      child: CustomPaint(
                        size: Size.square(size),
                        painter: _CropPreview(image, source, shape),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Column(
                children: [
                  AvatarShapeSelector(shape, (s) => setState(() => shape = s)),
                  const SizedBox(height: 8),
                  Slider(
                    value: zoom,
                    min: 1,
                    max: 4,
                    onChanged: (v) => transform(v, center, Offset.zero),
                  ),
                  const SizedBox(height: 4),
                  FilledButton(
                    onPressed: exporting ? null : confirm,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: Text(
                      w.pick('Confirm', '確認', '确认'),
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropPreview extends CustomPainter {
  _CropPreview(this.image, this.source, this.shape);
  final ui.Image image;
  final Rect source;
  final AvatarShape shape;
  @override
  void paint(Canvas canvas, Size size) {
    final frame = Offset.zero & size;
    canvas.drawImageRect(
      image,
      source,
      frame,
      Paint()..filterQuality = FilterQuality.high,
    );
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(frame);
    if (shape == AvatarShape.circle) {
      mask.addOval(frame);
    } else {
      mask.addRRect(
        RRect.fromRectAndRadius(frame, Radius.circular(size.width * .22)),
      );
    }
    canvas.drawPath(mask, Paint()..color = Colors.black54);
  }

  @override
  bool shouldRepaint(_CropPreview old) =>
      source != old.source || shape != old.shape || image != old.image;
}
