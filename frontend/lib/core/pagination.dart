import 'package:flutter/material.dart';

import 'page_size.dart';

/// Navigation for server-paginated lists using a one-record lookahead.
class Pagination extends StatelessWidget {
  const Pagination({
    super.key,
    required this.offset,
    required this.count,
    required this.change,
  });
  final int offset, count;
  final ValueChanged<int> change;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Página anterior',
        onPressed: offset == 0 ? null : () => change(offset - recordPageSize),
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: Text(
          'Página ${offset ~/ recordPageSize + 1}',
          textAlign: TextAlign.center,
        ),
      ),
      IconButton(
        tooltip: 'Página siguiente',
        onPressed: count <= recordPageSize
            ? null
            : () => change(offset + recordPageSize),
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

/// For bounded collections already supplied as part of a detail response or
/// form. The selection/model stays in the parent, including off-page records.
class RecordPages<T> extends StatefulWidget {
  const RecordPages({super.key, required this.items, required this.builder});
  final Iterable<T> items;
  final Widget Function(BuildContext context, List<T> page, int start) builder;

  @override
  State<RecordPages<T>> createState() => _RecordPagesState<T>();
}

class _RecordPagesState<T> extends State<RecordPages<T>> {
  int offset = 0, size = recordPageSize;

  @override
  void didUpdateWidget(covariant RecordPages<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final total = widget.items.length;
    final last = total == 0 ? 0 : ((total - 1) ~/ size) * size;
    offset = offset.clamp(0, last).toInt();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items.toList(growable: false);
    final total = items.length;
    // A removal or filter change can make the former last page invalid.
    final last = total == 0 ? 0 : ((total - 1) ~/ size) * size;
    final start = offset.clamp(0, last).toInt();
    final page = items.skip(start).take(size).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        widget.builder(context, page, start),
        if (total > 5) ...[
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${start + 1}–${start + page.length} de $total'),
              DropdownButton<int>(
                value: size,
                items: const [
                  DropdownMenuItem(value: 5, child: Text('5 por página')),
                  DropdownMenuItem(
                    value: recordPageSize,
                    child: Text('10 por página'),
                  ),
                ],
                onChanged: (value) => setState(() {
                  size = value ?? recordPageSize;
                  offset = 0;
                }),
              ),
            ],
          ),
          if (total > size)
            Row(
              children: [
                IconButton(
                  tooltip: 'Página anterior',
                  onPressed: start == 0
                      ? null
                      : () => setState(() => offset = start - size),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    'Página ${start ~/ size + 1}',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Página siguiente',
                  onPressed: start + page.length >= total
                      ? null
                      : () => setState(() => offset = start + size),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
        ],
      ],
    );
  }
}
