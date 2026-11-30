import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'contacts.dart';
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
  bool photoChanged = false;

  void setPhoto(Uint8List? bytes) => setState(() {
    photo = bytes;
    photoChanged = true;
  });

  Future<void> fetchPhoto() async {
    if (busy) return;
    final digits = Person.parseNumber(number.text);
    if (digits == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(Words(context).hint)));
      return;
    }
    setState(() => busy = true);
    final bytes = await Person.contactPhoto(digits);
    if (!mounted) return;
    setState(() => busy = false);
    if (bytes != null) {
      setPhoto(bytes);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(Words(context).noContactPhoto)));
    }
  }

  Future<void> choosePhoto() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final file = await (widget.picker ?? ImagePicker()).pickImage(
        source: ImageSource.gallery,
        maxWidth: 192,
        maxHeight: 192,
        requestFullMetadata: false,
      );
      if (file == null) return;
      // Store only a small thumbnail. An editor cancellation discards it.
      final codec = await ui.instantiateImageCodec(
        await file.readAsBytes(),
        targetWidth: 96,
        allowUpscaling: false,
      );
      final frame = await codec.getNextFrame();
      try {
        final bytes = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (mounted && bytes != null) {
          setPhoto(bytes.buffer.asUint8List());
        }
      } finally {
        frame.image.dispose();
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

  Future<void> save() async {
    if (busy) return;
    final digits = Person.parseNumber(number.text);
    if (name.text.trim().isEmpty || digits == null) {
      setState(() => invalid = true);
      return;
    }
    final label = name.text.trim();
    setState(() => busy = true);
    final avatar = widget.person == null && !photoChanged
        ? await Person.contactPhoto(digits)
        : photo;
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, Person(label, digits, avatar));
    }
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
                  return CircleAvatar(
                    radius: 44,
                    backgroundImage: photo == null ? null : MemoryImage(photo!),
                    child: photo != null
                        ? null
                        : initial.isEmpty
                        ? const Icon(Icons.person_outline, size: 42)
                        : Text(
                            initial.first,
                            style: const TextStyle(fontSize: 32),
                          ),
                  );
                },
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
                OutlinedButton.icon(
                  onPressed: busy ? null : fetchPhoto,
                  icon: const Icon(Icons.contacts_outlined),
                  label: Text(w.contactsPhoto),
                ),
                if (photo != null)
                  TextButton(
                    onPressed: busy ? null : () => setPhoto(null),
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
              child: busy
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(),
                    )
                  : Text(w.save, style: const TextStyle(fontSize: 20)),
            ),
          ],
        ),
      ),
    );
  }
}
