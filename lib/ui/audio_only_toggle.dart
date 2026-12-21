import 'package:flutter/material.dart';

class AudioOnlyToggle extends StatelessWidget {
  const AudioOnlyToggle({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: FilterChip(
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      labelPadding: const EdgeInsets.symmetric(horizontal: 3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      label: Text(label),
      selected: selected,
      avatar: const Icon(Icons.headphones_rounded, size: 16),
      onSelected: onSelected,
    ),
  );
}
