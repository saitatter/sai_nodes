import 'package:flutter/widgets.dart';
import 'package:sai_nodes_core/sai_nodes_core.dart';

/// What a context menu was opened on; ids are null when nothing was hit.
final class GraphMenuTarget {
  const GraphMenuTarget({
    required this.position,
    this.nodeId,
    this.connectionId,
    this.frameId,
  });

  /// World coordinates of the pointer.
  final GraphPoint position;
  final String? nodeId, connectionId, frameId;
}

/// One context menu row. Consecutive actions that share a [section] stay
/// together; a divider separates different sections.
final class GraphMenuAction {
  const GraphMenuAction({
    required this.id,
    required this.label,
    this.icon,
    this.shortcut,
    this.section = 0,
    this.onSelected,
  });
  final String id, label;
  final IconData? icon;
  final String? shortcut;
  final int section;

  /// Host behavior. When null, the editor performs the built-in action [id].
  final VoidCallback? onSelected;

  GraphMenuAction copyWith({
    String? label,
    IconData? icon,
    int? section,
    VoidCallback? onSelected,
  }) => GraphMenuAction(
    id: id,
    label: label ?? this.label,
    icon: icon ?? this.icon,
    shortcut: shortcut,
    section: section ?? this.section,
    onSelected: onSelected ?? this.onSelected,
  );
}
