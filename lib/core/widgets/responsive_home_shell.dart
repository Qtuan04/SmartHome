import 'package:flutter/material.dart';

/// Uses a desktop sidebar when space permits and keeps mobile navigation below.
class ResponsiveHomeShell extends StatefulWidget {
  final int selected;
  final ValueChanged<int> onSelected;
  final String title, subtitle;
  final bool online;
  final List<Widget> actions, children;
  const ResponsiveHomeShell(
      {super.key,
      required this.selected,
      required this.onSelected,
      required this.title,
      required this.subtitle,
      required this.online,
      required this.actions,
      required this.children});
  @override
  State<ResponsiveHomeShell> createState() => _ResponsiveHomeShellState();
}

class _ResponsiveHomeShellState extends State<ResponsiveHomeShell> {
  final scroll = ScrollController();
  static const labels = ['Nhà', 'Tự động', 'Hoạt động', 'Cài đặt'];
  static const icons = [
    Icons.home_outlined,
    Icons.bolt_outlined,
    Icons.monitor_heart_outlined,
    Icons.settings_outlined
  ];
  Widget subtitle() {
    final colors = Theme.of(context).colorScheme;
    if (widget.selected == 0) {
      return Wrap(spacing: 12, runSpacing: 4, children: [
        Text(widget.online ? '● Trực tuyến' : '● Ngoại tuyến',
            style: TextStyle(
                fontSize: 12,
                color:
                    widget.online ? colors.primary : colors.onSurfaceVariant)),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.schedule_outlined,
              size: 13, color: colors.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(widget.subtitle.split('   ').last.replaceFirst('◷ ', ''),
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
        ]),
      ]);
    }
    return Text(widget.subtitle,
        style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant));
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ResponsiveHomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.jumpTo(0);
      });
    }
  }

  Widget header(bool desktop) => Padding(
      padding: EdgeInsets.fromLTRB(
          desktop ? 32 : 20, desktop ? 32 : 28, desktop ? 32 : 20, 24),
      child: Row(children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.title,
              style: TextStyle(
                  fontSize: desktop ? 30 : 28, fontWeight: FontWeight.w700)),
          const SizedBox(height: 7),
          subtitle(),
        ])),
        ...widget.actions
      ]));
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, viewport) {
        final desktop = viewport.maxWidth >= 840;
        final extended = viewport.maxWidth >= 1100;
        final colors = Theme.of(context).colorScheme;
        final dark = colors.brightness == Brightness.dark;
        final edge = colors.outlineVariant.withValues(alpha: .35);
        final list = Scrollbar(
            controller: scroll,
            thumbVisibility: desktop,
            child: ListView(
                controller: scroll,
                padding: EdgeInsets.fromLTRB(
                    desktop ? 32 : 20, desktop ? 4 : 0, desktop ? 32 : 20, 28),
                children: [
                  if (!desktop)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 24),
                        child: Row(children: [
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(widget.title,
                                    style: const TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w700)),
                                const SizedBox(height: 7),
                                subtitle(),
                              ])),
                          ...widget.actions
                        ])),
                  ...widget.children
                ]));
        final content = desktop
            ? Column(children: [header(true), Expanded(child: list)])
            : list;
        return Scaffold(
            body: SafeArea(
                child: Row(children: [
          if (desktop)
            Container(
                width: extended ? 232 : 88,
                decoration: BoxDecoration(
                    color: dark ? const Color(0xFF10171E) : colors.surface,
                    border: Border(right: BorderSide(color: edge))),
                padding: EdgeInsets.symmetric(
                    horizontal: extended ? 16 : 10, vertical: 28),
                child: Column(children: [
                  Padding(
                      padding: const EdgeInsets.only(bottom: 36),
                      child: Row(
                          mainAxisAlignment: extended
                              ? MainAxisAlignment.start
                              : MainAxisAlignment.center,
                          children: [
                            Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                    color:
                                        colors.primary.withValues(alpha: .13),
                                    borderRadius: BorderRadius.circular(14)),
                                child: Icon(Icons.home_rounded,
                                    color: colors.primary, size: 25)),
                            if (extended) ...[
                              const SizedBox(width: 12),
                              const Expanded(
                                  child: Text('Smart Home',
                                      style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1)))
                            ]
                          ])),
                  for (var index = 0; index < labels.length; index++)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Material(
                            color: widget.selected == index
                                ? colors.primary.withValues(alpha: .13)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                                key: ValueKey('desktop-nav-$index'),
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => widget.onSelected(index),
                                child: Tooltip(
                                    message: labels[index],
                                    child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 15, horizontal: 14),
                                        child: Row(
                                            mainAxisAlignment: extended
                                                ? MainAxisAlignment.start
                                                : MainAxisAlignment.center,
                                            children: [
                                              Icon(icons[index],
                                                  size: 22,
                                                  color: widget.selected ==
                                                          index
                                                      ? colors.primary
                                                      : colors
                                                          .onSurfaceVariant),
                                              if (extended) ...[
                                                const SizedBox(width: 14),
                                                Text(labels[index],
                                                    style: TextStyle(
                                                        fontWeight: widget
                                                                    .selected ==
                                                                index
                                                            ? FontWeight.w700
                                                            : FontWeight.w500,
                                                        color: widget
                                                                    .selected ==
                                                                index
                                                            ? colors.primary
                                                            : colors
                                                                .onSurfaceVariant))
                                              ],
                                            ])))))),
                  const Spacer(),
                  if (extended)
                    Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                            border: Border.all(color: edge),
                            borderRadius: BorderRadius.circular(16)),
                        child: Row(children: [
                          Icon(Icons.circle,
                              size: 8,
                              color: widget.online
                                  ? colors.primary
                                  : colors.onSurfaceVariant),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text(
                                  widget.online
                                      ? 'ESP32 đang trực tuyến'
                                      : 'ESP32 ngoại tuyến',
                                  style: const TextStyle(fontSize: 11)))
                        ])),
                ])),
          Expanded(
              child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                      constraints:
                          BoxConstraints(maxWidth: desktop ? 1360 : 620),
                      child: Column(children: [
                        if (!desktop) const SizedBox(height: 28),
                        Expanded(child: content),
                        if (!desktop)
                          Container(
                              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              decoration: BoxDecoration(
                                  color: colors.surface,
                                  borderRadius: BorderRadius.circular(28),
                                  border: Border.all(color: edge)),
                              child: NavigationBar(
                                  height: 68,
                                  backgroundColor: Colors.transparent,
                                  indicatorColor:
                                      colors.primary.withValues(alpha: .15),
                                  selectedIndex: widget.selected,
                                  onDestinationSelected: widget.onSelected,
                                  destinations: [
                                    for (var i = 0; i < labels.length; i++)
                                      NavigationDestination(
                                          icon: Icon(icons[i]),
                                          label: labels[i])
                                  ]))
                      ])))),
        ])));
      });
}
