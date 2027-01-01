import 'dart:convert';

import 'package:flutter/material.dart';

import 'avatars.dart';
import 'bridge_stub.dart' if (dart.library.js_interop) 'bridge.dart' as bridge;

typedef Picture = ({String? avatar, String? photo});
const noPicture = (avatar: null, photo: null);

Picture pictureOf(Map<String, dynamic>? person) =>
    (avatar: person?['avatar'] as String?, photo: person?['photo'] as String?);
void setPicture(Map<String, dynamic> person, Picture value) {
  person.remove('avatar');
  person.remove('photo');
  if (value.photo != null)
    person['photo'] = value.photo;
  else if (value.avatar != null)
    person['avatar'] = value.avatar;
}

const _prefix = 'data:image/jpeg;base64,';
Widget pictureOr(Picture value, Widget fallback, double size) {
  final photo = value.photo;
  if (photo != null &&
      photo.startsWith(_prefix) &&
      photo.length <= _prefix.length + 32768) {
    try {
      final bytes = base64Decode(photo.substring(_prefix.length));
      if (bytes.length >= 4 && bytes[0] == 255 && bytes[1] == 216) {
        return ClipOval(
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            cacheWidth: 192,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      }
    } on FormatException {
      return fallback;
    }
  }
  return avatarChoices.containsKey(value.avatar)
      ? NestAvatar(id: value.avatar!, size: size)
      : fallback;
}

/// A draft picture. The caller decides when to save it to the family.
class PicturePicker extends StatefulWidget {
  const PicturePicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.capture = bridge.takeProfilePhoto,
  });
  final Picture value;
  final ValueChanged<Picture> onChanged;
  final Future<String?> Function() capture;
  @override
  State<PicturePicker> createState() => _PicturePickerState();
}

class _PicturePickerState extends State<PicturePicker> {
  bool expanded = false, loading = false;
  String? error;
  void choose(Picture value) {
    setState(() {
      error = null;
      expanded = false;
    });
    widget.onChanged(value);
  }

  Future<void> take() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final value = await widget.capture();
      if (!mounted || value == null) return;
      if (!value.startsWith(_prefix) || value.length > _prefix.length + 32768)
        throw const FormatException('Choose a smaller photo.');
      choose((photo: value, avatar: null));
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted)
        setState(
          () => error = 'Camera unavailable. Choose an avatar or try again.',
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPicture = widget.value != noPicture;
    return Material(
      color: const Color(0xfff8f6ff),
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                pictureOr(
                  widget.value,
                  const CircleAvatar(
                    radius: 28,
                    backgroundColor: Color(0xffebe6ff),
                    child: Icon(
                      Icons.face_rounded,
                      size: 31,
                      color: Color(0xff6334e9),
                    ),
                  ),
                  56,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.value.photo != null
                            ? 'Profile photo'
                            : avatarChoices[widget.value.avatar] ??
                                  'Profile picture',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                          color: Color(0xff211833),
                        ),
                      ),
                      const Text(
                        'Visible to your family',
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xff675f77),
                        ),
                      ),
                    ],
                  ),
                ),
                if (hasPicture)
                  IconButton(
                    tooltip: 'Remove picture',
                    onPressed: loading ? null : () => choose(noPicture),
                    icon: const Icon(Icons.close_rounded),
                  ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.spaceAround,
              children: [
                TextButton.icon(
                  onPressed: loading
                      ? null
                      : () => setState(() => expanded = !expanded),
                  icon: const Icon(Icons.face_retouching_natural, size: 18),
                  label: Text(expanded ? 'Hide avatars' : 'Choose avatar'),
                ),
                TextButton.icon(
                  onPressed: loading ? null : take,
                  icon: const Icon(Icons.camera_alt_outlined, size: 18),
                  label: const Text('Take a photo'),
                ),
              ],
            ),
            if (loading) const LinearProgressIndicator(),
            if (expanded)
              AvatarGallery(
                selected: widget.value.avatar ?? '',
                onChanged: (id) => choose((avatar: id, photo: null)),
              ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: const TextStyle(color: Color(0xffb52245)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
