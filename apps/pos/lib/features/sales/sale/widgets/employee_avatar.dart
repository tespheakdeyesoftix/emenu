import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../shared/network_cached_image_widget.dart';

class EmployeeAvatar extends StatelessWidget {
  const EmployeeAvatar({
    super.key,
    required this.name,
    this.photo,
    this.size = 40,
  });

  final String name;
  final Future<Uint8List?>? photo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = NetworkCachedImageWidget(imageUrl: null, label: name);
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipOval(
          child: photo == null
              ? fallback
              : FutureBuilder(
                  key: ObjectKey(photo),
                  future: photo,
                  builder: (context, snapshot) {
                    final bytes = snapshot.data;
                    return bytes == null
                        ? fallback
                        : Image.memory(
                            bytes,
                            fit: BoxFit.cover,
                            cacheWidth: cacheWidth,
                            errorBuilder: (_, _, _) => fallback,
                          );
                  },
                ),
        ),
      ),
    );
  }
}
