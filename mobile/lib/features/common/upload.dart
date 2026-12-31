import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../core/i18n.dart';

/// Takes or picks a photo, makes it smaller, and uploads it. Returns {id, url} or null.
/// Uses the Android photo picker and the camera app, so the app needs no storage permission.
Future<Json?> pickAndUpload(BuildContext context, String purpose) async {
  final src = await sheet<ImageSource>(
    context,
    (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Tr('Add a photo', style: Tx.d(24)),
      const SizedBox(height: 10),
      RowTile(icon: Icons.photo_camera_outlined, title: 'Take a photo', onTap: () => Navigator.pop(ctx, ImageSource.camera)),
      RowTile(icon: Icons.photo_library_outlined, title: 'Choose from photos', divider: false, onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
    ]),
  );
  if (src == null) return null;
  XFile? x;
  try {
    x = await ImagePicker().pickImage(source: src, maxWidth: 1600, maxHeight: 1600, imageQuality: 78);
  } catch (_) {
    toast('Could not open the camera or photos.');
    return null;
  }
  if (x == null) return null;
  final bytes = await x.readAsBytes();
  if (bytes.length > 2500000) {
    toast('The photo is too big. Try another one.');
    return null;
  }
  final name = x.name.toLowerCase();
  final mime = x.mimeType ?? (name.endsWith('.png') ? 'image/png' : name.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
  return run(() => api.post('/files', {'purpose': purpose, 'mime': mime, 'data': base64Encode(bytes)}));
}

/// A picture from the JalLink server (business photos, banners, documents).
class NetPic extends StatelessWidget {
  const NetPic(this.path, {super.key, this.height = 140, this.width = double.infinity, this.radius = 16, this.private = false});
  final String? path;
  final double height, width, radius;
  final bool private;
  @override
  Widget build(BuildContext context) {
    final p = path;
    final ph = Container(height: height, width: width, color: C.tealTint, child: const Icon(Icons.image_outlined, color: C.muted));
    if (p == null || p.isEmpty) return ClipRRect(borderRadius: BorderRadius.circular(radius), child: ph);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.network(api.url(p), height: height, width: width, fit: BoxFit.cover, headers: private ? api.authHeaders : null, errorBuilder: (_, _, _) => ph),
    );
  }
}
