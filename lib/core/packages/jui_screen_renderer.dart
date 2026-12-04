import 'dart:convert';
import 'dart:typed_data';

import 'package:jarrlyyui_language/jarrlyyui_language.dart';
import 'package:material_ui/material_ui.dart';

import 'game_package_repository.dart';

/// Renders the bounded JUI v1 widget tree using native Flutter widgets.
/// Actions and data bindings are supplied by the trusted Dart host.
class JuiScreenRenderer extends StatelessWidget {
  const JuiScreenRenderer({
    super.key,
    required this.package,
    required this.bindings,
    this.inputControllers = const {},
    required this.onAction,
    required this.onBindingChanged,
  });

  final LoadedGamePackage package;
  final Map<String, Object?> bindings;
  final Map<String, TextEditingController> inputControllers;
  final ValueChanged<String> onAction;
  final void Function(String binding, Object? value) onBindingChanged;

  Map<String, String> get _strings {
    final source = package.files['localization/en_us.json'];
    if (source == null) return const {};
    try {
      final decoded = jsonDecode(source);
      final values = decoded is Map ? decoded['strings'] : null;
      if (values is! Map) return const {};
      return values.map(
        (key, value) => MapEntry(key.toString(), value.toString()),
      );
    } on FormatException {
      return const {};
    }
  }

  String _localized(String key) => _strings[key] ?? key;

  String _textFor(JuiNode node) {
    if (node.key != null) return _localized(node.key!);
    final binding = node.binding;
    if (binding == null) return '';
    final value = bindings[binding];
    return value?.toString() ?? '';
  }

  TextStyle? _textStyle(BuildContext context, String? style) {
    final theme = Theme.of(context).textTheme;
    return switch (style) {
      'headline' => theme.headlineMedium,
      'title' => theme.titleLarge,
      'value' => theme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      'label' => theme.labelLarge,
      _ => theme.bodyLarge,
    };
  }

  List<Widget> _withGap(List<Widget> children, double gap, Axis axis) {
    if (children.length < 2 || gap <= 0) return children;
    return [
      for (var index = 0; index < children.length; index++) ...[
        if (index > 0)
          SizedBox(
            width: axis == Axis.horizontal ? gap : 0,
            height: axis == Axis.vertical ? gap : 0,
          ),
        children[index],
      ],
    ];
  }

  Widget _render(BuildContext context, JuiNode node) {
    final children = node.children
        .map((child) => _render(context, child))
        .toList(growable: false);
    final gap = (node.attributes['gap'] as num?)?.toDouble() ?? 0;
    final label = node.attributes['label'] as String?;
    switch (node.kind) {
      case 'column':
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _withGap(children, gap, Axis.vertical),
        );
      case 'row':
        final rowChildren = [
          for (var index = 0; index < children.length; index++)
            if (node.children[index].kind == 'panel' ||
                node.children[index].kind == 'dialog')
              Expanded(child: children[index])
            else
              children[index],
        ];
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: _withGap(rowChildren, gap, Axis.horizontal),
        );
      case 'stack':
        return Stack(alignment: Alignment.center, children: children);
      case 'scroll':
        final screenWidth = MediaQuery.sizeOf(context).width;
        final contentWidth = screenWidth > 720 ? 720.0 : screenWidth;
        return SizedBox(
          width: contentWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _withGap(children, gap, Axis.vertical),
          ),
        );
      case 'panel':
      case 'dialog':
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _withGap(children, gap, Axis.vertical),
            ),
          ),
        );
      case 'list':
        final value = bindings[node.binding];
        final items = value is List
            ? value.map((item) => Text(item.toString())).toList()
            : <Widget>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...items, ...children],
        );
      case 'text':
        return Text(_textFor(node), style: _textStyle(context, node.style));
      case 'input':
        final binding = node.binding!;
        final type = node.type ?? 'text';
        return TextField(
          key: ValueKey(node.id),
          controller: inputControllers[binding],
          keyboardType: type == 'integer' || type == 'number'
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          onChanged: (value) => onBindingChanged(
            binding,
            type == 'integer' ? int.tryParse(value) ?? value : value,
          ),
        );
      case 'button':
        final action = node.action;
        final enabledBinding = node.attributes['enabled'] as String?;
        final enabled =
            enabledBinding == null || bindings[enabledBinding] != false;
        return FilledButton(
          onPressed: action == null || !enabled ? null : () => onAction(action),
          child: children.isEmpty
              ? Text(
                  node.key == null
                      ? label ?? action ?? 'Continue'
                      : _localized(node.key!),
                )
              : Column(mainAxisSize: MainAxisSize.min, children: children),
        );
      case 'toggle':
        final binding = node.binding!;
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label ?? node.id ?? binding),
          value: bindings[binding] == true,
          onChanged: (value) => onBindingChanged(binding, value),
        );
      case 'image':
        final Uint8List? bytes = package.binaryFiles[node.asset];
        return bytes == null
            ? const Icon(Icons.broken_image_outlined)
            : Image.memory(bytes, fit: BoxFit.contain);
      case 'icon':
        final icon = switch (node.style ?? node.asset) {
          'check' || 'success' => Icons.check_circle_outline_rounded,
          'money' || 'wallet' => Icons.account_balance_wallet_outlined,
          'guess' => Icons.tag_rounded,
          'upgrade' => Icons.upgrade_rounded,
          'star' => Icons.star_outline_rounded,
          _ => Icons.auto_awesome_rounded,
        };
        return Icon(icon);
      case 'spacer':
        final extent = (node.attributes['extent'] as num?)?.toDouble() ?? 16;
        return SizedBox(height: extent);
      case 'divider':
        return const Divider();
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('GTN2')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth > 720
                ? 720.0
                : constraints.maxWidth;
            return Center(
              child: SizedBox(
                width: width,
                child: SingleChildScrollView(
                  child: _render(
                    context,
                    JuiNode(
                      kind: 'column',
                      attributes: const {},
                      children: package.entryScreen.children,
                      span: package.entryScreen.span,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
