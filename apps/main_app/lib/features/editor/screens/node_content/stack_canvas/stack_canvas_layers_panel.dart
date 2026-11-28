import 'package:canvas_app/core/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:mnd_core/models/content_item.dart';

/// Панель слоёв в стиле Figma: z-порядок сверху вниз, сворачиваемое дерево
/// вложенных стеков, бейджи триггеров и «потерянных» слоёв.
class StackCanvasLayersPanel extends StatefulWidget {
  const StackCanvasLayersPanel({
    super.key,
    required this.children,
    required this.isSelected,
    required this.labelOf,
    required this.iconOf,
    required this.wiringOf,
    required this.lostReasonOf,
    required this.layerWord,
    required this.onSelect,
    required this.onReorder,
    required this.onToggleLock,
    required this.onToggleHidden,
    required this.onMoveOrder,
    required this.onRestoreLost,
    required this.onEnterNestedStack,
    required this.onAddNestedStack,
    this.onAddLayer,
    this.emptyFolders = const <String>[],
    this.selectedIds = const <String>{},
    this.onAddFolder,
    this.onRenameFolder,
    this.onDissolveFolder,
    this.onToggleFolderHidden,
    this.onToggleFolderLocked,
    this.onAssignSelectedToFolder,
    this.onMoveChildToFolder,
    this.isBottomSheet = false,
    required this.onClose,
    this.showClose = true,
  });

  final List<ContentItem> children;
  final bool Function(String id) isSelected;
  final String Function(ContentItem child) labelOf;
  final IconData Function(String type) iconOf;
  final List<String> Function(ContentItem child) wiringOf;
  final String? Function(ContentItem child) lostReasonOf;
  final String Function(int count) layerWord;
  final void Function(String id) onSelect;
  final void Function(int oldIndex, int newIndex) onReorder;
  final void Function(ContentItem child) onToggleLock;
  final void Function(ContentItem child) onToggleHidden;
  final void Function(String id, {required bool forward}) onMoveOrder;
  final void Function(String id) onRestoreLost;
  final void Function(ContentItem stackChild) onEnterNestedStack;
  final VoidCallback onAddNestedStack;
  final VoidCallback? onAddLayer;
  final List<String> emptyFolders;
  final Set<String> selectedIds;
  final VoidCallback? onAddFolder;
  final void Function(String folder)? onRenameFolder;
  final void Function(String folder)? onDissolveFolder;
  final void Function(String folder, bool hidden)? onToggleFolderHidden;
  final void Function(String folder, bool locked)? onToggleFolderLocked;
  final void Function(String folder)? onAssignSelectedToFolder;
  final void Function(ContentItem child)? onMoveChildToFolder;
  final bool isBottomSheet;
  final VoidCallback onClose;
  final bool showClose;

  @override
  State<StackCanvasLayersPanel> createState() => _StackCanvasLayersPanelState();
}

class _StackCanvasLayersPanelState extends State<StackCanvasLayersPanel> {
  final Set<String> _expandedStacks = <String>{};
  final Set<String> _collapsedFolders = <String>{};
  String? _lastTapId;
  DateTime? _lastTapAt;

  void _handleTileTap(ContentItem child, VoidCallback? onSelect, VoidCallback? onOpenStack) {
    final now = DateTime.now();
    if (onOpenStack != null &&
        _lastTapId == child.id &&
        _lastTapAt != null &&
        now.difference(_lastTapAt!) <= const Duration(milliseconds: 350)) {
      _lastTapId = null;
      _lastTapAt = null;
      onOpenStack();
      return;
    }
    _lastTapId = child.id;
    _lastTapAt = now;
    onSelect?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final layers = widget.children.reversed.toList();
    final lostCount = layers
        .where((child) => widget.lostReasonOf(child) != null)
        .length;

    return Material(
      color: scheme.surface.withValues(alpha: 0.98),
      type: MaterialType.card,
      shape: widget.isBottomSheet
          ? RoundedRectangleBorder(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
              side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
            )
          : RoundedRectangleBorder(
              side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
            ),
      clipBehavior: widget.isBottomSheet ? Clip.antiAlias : Clip.none,
      child: SafeArea(
        top: !widget.isBottomSheet,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.isBottomSheet)
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 8, bottom: 2),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 6, 6),
              child: Row(
                children: [
                  Icon(Icons.layers_rounded, size: 17, color: scheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      trf('Слои · {p0}', {'p0': layers.length}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  if (widget.onAddLayer != null) ...[
                    _headerChip(
                      scheme,
                      tooltip: tr('Добавить слой'),
                      label: tr('Слой'),
                      onTap: widget.onAddLayer!,
                      primary: true,
                    ),
                    const SizedBox(width: 6),
                  ],
                  _headerChip(
                    scheme,
                    tooltip: tr('Добавить вложенный стек'),
                    label: tr('Стек'),
                    onTap: widget.onAddNestedStack,
                  ),
                  if (widget.onAddFolder != null) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: tr('Создать папку слоёв'),
                      child: InkWell(
                        key: const ValueKey('layers_add_folder'),
                        onTap: widget.onAddFolder,
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Icon(
                            Icons.create_new_folder_outlined,
                            size: 15,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (widget.showClose) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: tr('Закрыть панель слоёв'),
                      iconSize: 18,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.close_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                      onPressed: widget.onClose,
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            if (lostCount > 0)
              Padding(
                key: const ValueKey('layers_lost_hint'),
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Text(
                  trf(
                    '{lostCount} {p0} не видно на холсте — тап по красному значку в строке вернёт слой в центр',
                    {'lostCount': lostCount, 'p0': widget.layerWord(lostCount)},
                  ),
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFFE53935),
                  ),
                ),
              ),
            if (widget.emptyFolders.isNotEmpty)
              for (final folder in widget.emptyFolders)
                _folderHeaderRow(
                  scheme,
                  folder: folder,
                  items: const <ContentItem>[],
                ),
            if (layers.isEmpty && widget.emptyFolders.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  tr('В стеке пока нет объектов.'),
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              )
            else if (layers.isNotEmpty)
              Expanded(
                child: ReorderableListView.builder(
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: layers.length,
                  buildDefaultDragHandles: false,
                  onReorderItem: widget.onReorder,
                  itemBuilder: (context, i) => _buildTopLevelRow(
                    scheme,
                    layers,
                    layers[i],
                    i,
                    layers.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _headerChip(
    ColorScheme scheme, {
    required String tooltip,
    required String label,
    required VoidCallback onTap,
    bool primary = false,
  }) {
    final bg = primary
        ? scheme.primary
        : scheme.primaryContainer.withValues(alpha: 0.7);
    final fg = primary ? scheme.onPrimary : scheme.onPrimaryContainer;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_rounded, size: 14, color: fg),
              const SizedBox(width: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopLevelRow(
    ColorScheme scheme,
    List<ContentItem> layers,
    ContentItem child,
    int index,
    int count,
  ) {
    final folder = child.folderName;
    final startsFolderHeader =
        folder != null && (index == 0 || layers[index - 1].folderName != folder);
    final folderCollapsed =
        folder != null && _collapsedFolders.contains(folder);

    if (folder != null && folderCollapsed && !startsFolderHeader) {
      return SizedBox.shrink(key: ValueKey(child.id));
    }

    final nested = child.type == 'stack'
        ? (child.children ?? const <ContentItem>[]).reversed.toList()
        : const <ContentItem>[];
    final expanded = nested.isNotEmpty && _expandedStacks.contains(child.id);
    final folderItems = folder == null
        ? const <ContentItem>[]
        : layers.where((c) => c.folderName == folder).toList();

    final rowContent = _layerTile(
      scheme,
      child,
      depth: folder != null ? 1 : 0,
      isTopLevel: true,
      hasChildren: nested.isNotEmpty,
      expanded: expanded,
      onToggleExpand: nested.isEmpty
          ? null
          : () => setState(() {
              if (expanded) {
                _expandedStacks.remove(child.id);
              } else {
                _expandedStacks.add(child.id);
              }
            }),
      onSelect: () => widget.onSelect(child.id),
      onOpenStack: child.type == 'stack'
          ? () => widget.onEnterNestedStack(child)
          : null,
      trailing: [
        _layerAction(
          tooltip: child.locked
              ? tr('Разблокировать слой: его снова можно выделить')
              : tr('Заблокировать слой: не выделяется тапом, рамкой и Ctrl+A'),
          icon: child.locked ? Icons.lock_rounded : Icons.lock_open_rounded,
          color: child.locked ? scheme.primary : _mutedColor(scheme, child),
          onPressed: () => widget.onToggleLock(child),
        ),
        _layerAction(
          tooltip: child.isHidden ? tr('Показать слой') : tr('Скрыть слой'),
          icon: child.isHidden
              ? Icons.visibility_off_rounded
              : Icons.visibility_rounded,
          color: _mutedColor(scheme, child),
          onPressed: () => widget.onToggleHidden(child),
        ),
        _layerAction(
          tooltip: tr('На слой выше'),
          icon: Icons.arrow_upward_rounded,
          color: _mutedColor(scheme, child),
          onPressed: index > 0
              ? () => widget.onMoveOrder(child.id, forward: true)
              : null,
        ),
        _layerAction(
          tooltip: tr('На слой ниже'),
          icon: Icons.arrow_downward_rounded,
          color: _mutedColor(scheme, child),
          onPressed: index < count - 1
              ? () => widget.onMoveOrder(child.id, forward: false)
              : null,
        ),
      ],
    );

    return ReorderableDelayedDragStartListener(
      key: ValueKey(child.id),
      index: index,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (startsFolderHeader)
            _folderHeaderRow(scheme, folder: folder, items: folderItems),
          if (!folderCollapsed) ...[
            rowContent,
            if (expanded) ..._buildNestedChildren(scheme, nested, depth: 2),
          ],
        ],
      ),
    );
  }

  Widget _folderHeaderRow(
    ColorScheme scheme, {
    required String folder,
    required List<ContentItem> items,
  }) {
    final collapsed = _collapsedFolders.contains(folder);
    final allHidden = items.isNotEmpty && items.every((c) => c.isHidden);
    final allLocked = items.isNotEmpty && items.every((c) => c.locked);
    final hasSelection = widget.selectedIds.isNotEmpty;

    return Container(
      key: ValueKey('layer_folder_$folder'),
      margin: const EdgeInsets.fromLTRB(6, 4, 6, 1),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: () => setState(() {
              if (collapsed) {
                _collapsedFolders.remove(folder);
              } else {
                _collapsedFolders.add(folder);
              }
            }),
            borderRadius: BorderRadius.circular(4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  collapsed
                      ? Icons.chevron_right_rounded
                      : Icons.expand_more_rounded,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 2),
                Icon(
                  collapsed
                      ? Icons.folder_outlined
                      : Icons.folder_open_outlined,
                  size: 16,
                  color: const Color(0xFFFFB74D),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: InkWell(
              onTap: () => setState(() {
                if (collapsed) {
                  _collapsedFolders.remove(folder);
                } else {
                  _collapsedFolders.add(folder);
                }
              }),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      folder,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: allHidden ? scheme.outline : scheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '${items.length}',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (items.isNotEmpty) ...[
            _layerAction(
              tooltip: allLocked
                  ? tr('Разблокировать папку')
                  : tr('Заблокировать папку'),
              icon: allLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
              color: allLocked ? scheme.primary : scheme.onSurfaceVariant,
              onPressed: widget.onToggleFolderLocked == null
                  ? null
                  : () => widget.onToggleFolderLocked!(folder, !allLocked),
            ),
            _layerAction(
              tooltip: allHidden ? tr('Показать папку') : tr('Скрыть папку'),
              icon: allHidden
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded,
              color: allHidden ? scheme.outline : scheme.onSurfaceVariant,
              onPressed: widget.onToggleFolderHidden == null
                  ? null
                  : () => widget.onToggleFolderHidden!(folder, !allHidden),
            ),
          ],
          PopupMenuButton<String>(
            tooltip: tr('Действия с папкой'),
            padding: EdgeInsets.zero,
            menuPadding: const EdgeInsets.symmetric(vertical: 4),
            icon: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.more_horiz_rounded,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ),
            onSelected: (action) {
              if (action == 'assign') {
                widget.onAssignSelectedToFolder?.call(folder);
              } else if (action == 'rename') {
                widget.onRenameFolder?.call(folder);
              } else if (action == 'dissolve') {
                widget.onDissolveFolder?.call(folder);
              }
            },
            itemBuilder: (_) => [
              if (hasSelection)
                PopupMenuItem(
                  value: 'assign',
                  child: Text(tr('Поместить выделенные сюда')),
                ),
              PopupMenuItem(
                value: 'rename',
                child: Text(tr('Переименовать папку')),
              ),
              PopupMenuItem(
                value: 'dissolve',
                child: Text(tr('Расформировать папку')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildNestedChildren(
    ColorScheme scheme,
    List<ContentItem> children, {
    required int depth,
  }) {
    final widgets = <Widget>[];
    for (final item in children) {
      final sub = item.type == 'stack'
          ? (item.children ?? const <ContentItem>[]).reversed.toList()
          : const <ContentItem>[];
      final expanded = sub.isNotEmpty && _expandedStacks.contains(item.id);
      widgets.add(
        _layerTile(
          scheme,
          item,
          depth: depth,
          isTopLevel: false,
          hasChildren: sub.isNotEmpty,
          expanded: expanded,
          onToggleExpand: sub.isEmpty
              ? null
              : () => setState(() {
                  if (expanded) {
                    _expandedStacks.remove(item.id);
                  } else {
                    _expandedStacks.add(item.id);
                  }
                }),
          onSelect: item.type == 'stack'
              ? () => widget.onEnterNestedStack(item)
              : null,
          onOpenStack: item.type == 'stack'
              ? () => widget.onEnterNestedStack(item)
              : null,
          trailing: const [],
        ),
      );
      if (expanded) {
        widgets.addAll(_buildNestedChildren(scheme, sub, depth: depth + 1));
      }
    }
    return widgets;
  }

  Color _mutedColor(ColorScheme scheme, ContentItem child) =>
      child.isHidden ? scheme.outline : scheme.onSurfaceVariant;

  Widget _layerTile(
    ColorScheme scheme,
    ContentItem child, {
    required int depth,
    required bool isTopLevel,
    required bool hasChildren,
    required bool expanded,
    VoidCallback? onToggleExpand,
    VoidCallback? onSelect,
    VoidCallback? onOpenStack,
    required List<Widget> trailing,
  }) {
    final selected = isTopLevel && widget.isSelected(child.id);
    final muted = _mutedColor(scheme, child);
    final leftPad = 4.0 + depth * 12.0;
    final tile = ListTile(
      dense: true,
      minLeadingWidth: 20,
      contentPadding: EdgeInsets.fromLTRB(leftPad, 0, 4, 0),
      selected: selected,
      selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.24),
      onTap: (onSelect != null || onOpenStack != null)
          ? () => _handleTileTap(child, onSelect, onOpenStack)
          : null,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasChildren)
            InkWell(
              onTap: onToggleExpand,
              child: Icon(
                expanded
                    ? Icons.expand_more_rounded
                    : Icons.chevron_right_rounded,
                size: 16,
                color: muted,
              ),
            )
          else if (child.type == 'stack')
            const SizedBox(width: 16),
          _layerLeading(
            child,
            scheme: scheme,
            selected: selected,
            muted: muted,
            checkLost: isTopLevel,
          ),
        ],
      ),
      title: Text(
        widget.labelOf(child),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: child.type == 'stack' ? FontWeight.w600 : null,
          color: muted,
        ),
      ),
      subtitle: child.groupName == null
          ? null
          : Text(
              child.groupName!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                color: selected ? scheme.primary : scheme.outline,
              ),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onOpenStack != null)
            _layerAction(
              tooltip: tr('Открыть вложенный стек'),
              icon: Icons.open_in_new_rounded,
              color: scheme.primary,
              onPressed: onOpenStack,
            ),
          ...trailing,
        ],
      ),
    );
    if (!isTopLevel || widget.onMoveChildToFolder == null) return tile;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (_) => widget.onMoveChildToFolder!(child),
      child: tile,
    );
  }

  Widget _layerLeading(
    ContentItem child, {
    required ColorScheme scheme,
    required bool selected,
    required Color muted,
    required bool checkLost,
  }) {
    final icon = Icon(
      widget.iconOf(child.type),
      size: 18,
      color: selected
          ? scheme.primary
          : (child.type == 'stack' ? const Color(0xFF7AA8FF) : muted),
    );
    final wiring = widget.wiringOf(child);
    final lost = checkLost ? widget.lostReasonOf(child) : null;
    if (wiring.isEmpty && lost == null) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        if (wiring.isNotEmpty)
          Positioned(
            right: -3,
            bottom: -3,
            child: Tooltip(
              key: ValueKey('layer_wiring_${child.id}'),
              message: trf('На слое действие: {p0}', {'p0': wiring.join(' · ')}),
              child: Icon(
                Icons.bolt_rounded,
                size: 11,
                color: const Color(0xFFFFC400),
              ),
            ),
          ),
        if (lost != null)
          Positioned(
            left: -3,
            top: -3,
            child: Tooltip(
              key: ValueKey('layer_lost_${child.id}'),
              waitDuration: const Duration(milliseconds: 300),
              message: trf(
                'Слоя не видно на холсте: {reason}. Тап по значку — разместить по центру холста.',
                {'reason': lost},
              ),
              child: InkWell(
                key: ValueKey('layer_lost_tap_${child.id}'),
                onTap: () => widget.onRestoreLost(child.id),
                customBorder: const CircleBorder(),
                child: const SizedBox.square(
                  dimension: 18,
                  child: Center(
                    child: Icon(
                      Icons.error_rounded,
                      size: 14,
                      color: Color(0xFFE53935),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _layerAction({
    required String tooltip,
    required IconData icon,
    required Color color,
    VoidCallback? onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox.square(
          dimension: 24,
          child: Center(child: Icon(icon, size: 17, color: color)),
        ),
      ),
    );
  }
}
