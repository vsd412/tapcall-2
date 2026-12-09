import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'avatar.dart';
import 'contacts.dart';
import 'photo_cropper.dart';
import 'words.dart';

class ContactEditor extends StatefulWidget {
  const ContactEditor({super.key, this.person, this.picker});
  final Person? person;
  final ImagePicker? picker;
  @override
  State<ContactEditor> createState() => _ContactEditorState();
}

class _ContactEditorState extends State<ContactEditor> {
  late final name = TextEditingController(text: widget.person?.name);
  late final number = TextEditingController(
    text: widget.person == null ? '' : '+${widget.person!.number}',
  );
  late Uint8List? photo = widget.person?.photo;
  bool invalid = false;
  bool busy = false;
  late AvatarShape shape = widget.person?.avatarShape ?? AvatarShape.circle;

  Future<void> choosePhoto() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final file = await (widget.picker ?? ImagePicker()).pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
        requestFullMetadata: false,
      );
      if (file == null) return;
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      try {
        final frame = await codec.getNextFrame();
        if (!mounted) {
          frame.image.dispose();
          return;
        }
        final route = MaterialPageRoute<CropResult>(
          builder: (_) => PhotoCropperPage(frame.image, shape),
        );
        final result = await Navigator.push(context, route);
        unawaited(route.completed.whenComplete(frame.image.dispose));
        if (result != null && mounted) {
          setState(() {
            photo = result.bytes;
            shape = result.shape;
          });
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(Words(context).error)));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    number.dispose();
    super.dispose();
  }

  void save() {
    if (busy) return;
    final digits = Person.parseNumber(number.text);
    if (name.text.trim().isEmpty || digits == null) {
      setState(() => invalid = true);
      return;
    }
    Navigator.pop(context, Person(name.text.trim(), digits, photo, shape));
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.person == null ? w.add : w.edit)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Center(
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: name,
                builder: (_, value, _) {
                  final initial = value.text.trim().characters;
                  return clipAvatar(
                    shape,
                    88,
                    SizedBox.square(
                      dimension: 88,
                      child: photo != null
                          ? Image.memory(photo!, fit: BoxFit.cover)
                          : ColoredBox(
                              color: Theme.of(
                                context,
                              ).colorScheme.secondaryContainer,
                              child: Center(
                                child: initial.isEmpty
                                    ? const Icon(Icons.person_outline, size: 42)
                                    : Text(
                                        initial.first,
                                        style: const TextStyle(fontSize: 32),
                                      ),
                              ),
                            ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: AvatarShapeSelector(
                shape,
                busy ? null : (s) => setState(() => shape = s),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: busy ? null : choosePhoto,
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: Text(w.photo),
                ),
                if (photo != null)
                  TextButton(
                    onPressed: busy ? null : () => setState(() => photo = null),
                    child: Text(w.clearPhoto),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            TextField(
              readOnly: busy,
              controller: name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: w.name,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              readOnly: busy,
              controller: number,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: w.phone,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text(w.hint, style: const TextStyle(fontSize: 16)),
            if (invalid)
              Semantics(
                liveRegion: true,
                child: Text(
                  w.invalid,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 32),
            FilledButton(
              onPressed: busy ? null : save,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              child: Text(w.save, style: const TextStyle(fontSize: 20)),
            ),
          ],
        ),
      ),
    );
  }
}
