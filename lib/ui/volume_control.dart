import 'package:flutter/material.dart';

double volumeStep(double value) => (value.clamp(0, 100) / 5).round() * 5.0;

class VolumeControl extends StatelessWidget {
  const VolumeControl({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
  });
  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final volume = volumeStep(value);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '音量 ${volume.round()}% · 静音 / 恢复',
          onPressed: () {
            final next = volume == 0 ? 70.0 : 0.0;
            onChanged(next);
            onChangeEnd?.call(next);
          },
          icon: Icon(
            volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          ),
        ),
        SizedBox(
          width: 90,
          child: Slider(
            value: volume,
            max: 100,
            divisions: 20,
            label: '${volume.round()}%',
            semanticFormatterCallback: (value) =>
                '${volumeStep(value).round()}%',
            onChanged: (value) => onChanged(volumeStep(value)),
            onChangeEnd: (value) => onChangeEnd?.call(volumeStep(value)),
          ),
        ),
        SizedBox(
          width: 48,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${volume.round()}%',
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
