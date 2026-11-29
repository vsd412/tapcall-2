import 'package:image_picker/image_picker.dart';

Future<XFile?> pickGalleryPhoto({required double maxSize}) =>
    ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: maxSize,
      maxHeight: maxSize,
      requestFullMetadata: false,
    );
