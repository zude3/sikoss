import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'theme.dart';
import 'widgets.dart';

class PhotoField extends StatelessWidget {
  const PhotoField({
    super.key,
    required this.onChanged,
    this.file,
    this.maxMegabytes = 5,
    this.allowWebp = false,
    this.existing = false,
    this.onRemove,
    this.enabled = true,
  });
  final ValueChanged<XFile> onChanged;
  final XFile? file;
  final int maxMegabytes;
  final bool allowWebp;
  final bool existing;
  final VoidCallback? onRemove;
  final bool enabled;

  Future<void> _pick(BuildContext context, ImageSource source) async {
    try {
      final selection = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1800,
        imageQuality: 87,
      );
      if (selection == null || !context.mounted) return;
      if (await selection.length() > maxMegabytes * 1024 * 1024) {
        if (context.mounted) {
          showMessage(context, 'Ukuran foto maksimum $maxMegabytes MB.');
        }
        return;
      }
      if (context.mounted) onChanged(selection);
    } catch (_) {
      if (context.mounted) {
        showMessage(context, 'Kamera atau galeri tidak dapat dibuka.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Glyph('79ba7', color: primary),
        const SizedBox(height: 5),
        Text(
          file?.name ?? (existing ? 'Foto tersimpan' : 'Tambahkan foto'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        Text(
          '${allowWebp ? 'JPG, PNG, atau WebP' : 'JPG atau PNG'} · maks. $maxMegabytes MB',
          style: const TextStyle(color: muted, fontSize: 12),
        ),
        if (file != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FutureBuilder<Uint8List>(
              future: file!.readAsBytes(),
              builder: (context, state) => state.data == null
                  ? const SizedBox.shrink()
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        state.data!,
                        width: double.infinity,
                        height: 112,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const Text('Pratinjau foto tidak tersedia.'),
                      ),
                    ),
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: enabled
                    ? () => _pick(context, ImageSource.camera)
                    : null,
                icon: const Glyph('abd5f', size: 16),
                label: const Text('Kamera'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: enabled
                    ? () => _pick(context, ImageSource.gallery)
                    : null,
                icon: const Glyph('d2985', size: 16),
                label: const Text('Galeri'),
              ),
            ),
          ],
        ),
        if (onRemove != null && (existing || file != null))
          TextButton(onPressed: onRemove, child: const Text('Hapus foto')),
      ],
    ),
  );
}

Future<void> openPhoto(
  BuildContext context,
  String title,
  Future<Uint8List> bytes,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (context) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: FutureBuilder<Uint8List>(
          future: bytes,
          builder: (context, state) {
            if (state.hasError) {
              return Text(state.error.toString(), textAlign: TextAlign.center);
            }
            if (state.data == null) return const CircularProgressIndicator();
            return InteractiveViewer(
              child: Image.memory(
                state.data!,
                errorBuilder: (_, _, _) =>
                    const Text('Foto tidak dapat ditampilkan.'),
              ),
            );
          },
        ),
      ),
    ),
  ),
);
