import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';

typedef NotificationBuilder = Widget Function(
  BuildContext context,
  NotificationEntryController controller,
);

enum NotificationsOrientation { top, bottom }

enum NotificationState { opening, closing, open }
class NotificationEntry {
  final String id;
  final NotificationBuilder builder;
  final Duration? duration;
  final AnimationController controller;
  final AnimationController closeAnimationController;
  final Map<String, Tween<dynamic>> animations = {};
  final Timer? autoCloseTimer;
  NotificationState state;
  NotificationEntry({
    required this.id,
    required this.builder,
    this.duration,
    required this.controller,
    required this.closeAnimationController,
    this.autoCloseTimer,
    this.state = NotificationState.open,
  });
}

class NotificationEntryController {
  final String id;
  final VoidCallback close;

  NotificationEntryController({required this.id, required this.close});
}

class NotificationsController extends ChangeNotifier {
  _NotificationsDeckState? _state;

  void _attach(_NotificationsDeckState state) {
    _state = state;
  }

  void _detach() {
    _state = null;
  }

  /// Push a new notification to the deck. Newest become frontal.
  void push(NotificationBuilder builder, {Duration? duration}) {
    _state?._push(builder, duration: duration);
  }

  /// Remove a notification by id (if present).
  void removeById(String id) {
    _state?._removeById(id);
  }

  /// Remove the front notification.
  void removeFront() {
    _state?._removeFront();
  }

  /// Clear all notifications (behavior depends on collapsed/expanded)
  void clearAll() {
    _state?._clearAll();
  }

  void expand() {
    _state?._setExpanded(true);
  }

  void collapse() {
    _state?._setExpanded(false);
  }

  void toggleExpand() {
    _state?._setExpanded(!_state!._expanded);
  }
}

class NotificationsDeck extends StatefulWidget {
  final NotificationsController controller;
  final NotificationsOrientation orientation;
  final int maxStackCount;
  final double cardElevation;
  final EdgeInsets padding;
  final double cardHeight;
  final Duration animationDuration;

  const NotificationsDeck({
    super.key,
    required this.controller,
    this.orientation = NotificationsOrientation.top,
    this.maxStackCount = 3,
    this.cardElevation = 6.0,
    this.padding = const EdgeInsets.all(12.0),
    this.animationDuration = const Duration(milliseconds: 300),
    this.cardHeight = 120.0,
  });

  @override
  State<NotificationsDeck> createState() => _NotificationsDeckState();
}

class _NotificationsDeckState extends State<NotificationsDeck>
    with TickerProviderStateMixin {
  final List<NotificationEntry> _entries = [];

  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    widget.controller._attach(this);
  }

  @override
  void didUpdateWidget(covariant NotificationsDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._detach();
      widget.controller._attach(this);
    }
  }

  @override
  void dispose() {
    widget.controller._detach();
    for (final e in _entries) {
      e.controller.dispose();
      e.closeAnimationController.dispose();
      e.autoCloseTimer?.cancel();
    }
    super.dispose();
  }
  List<dynamic> _animationsFromIndex(int index) {
    var minOpacity = 0.0;
    var minScale = 0.0;
    return[
      clampDouble(1.0 - 0.2 * index, minOpacity, 1.0),
      clampDouble(1.0 - 0.2 * index, minScale, 1.0),
      20.0 * index,
    ];
  }
  // Public API used by controller -------------------------------------------------
  void _push(NotificationBuilder builder, {Duration? duration}) {
    final id = UniqueKey().toString();

    final entry = NotificationEntry(
      id: id, 
      builder: builder, 
      duration: duration, 
      closeAnimationController: AnimationController(
        vsync: this,
        duration: widget.animationDuration,
        value: 1.0,
      ),
      controller: AnimationController(
        vsync: this,
        duration: widget.animationDuration,
      ),
      autoCloseTimer: duration != null ? Timer(duration, () {
        if (mounted) _removeById(id);
      }) : null,
      state: NotificationState.opening
    );
    entry.animations.addAll({
      'opacity': Tween<double>(begin: 0.0, end: 1.0),
      'scale': Tween<double>(begin: 0.8, end: 1.0),
      'translate': Tween<double>(begin: -100.0, end: 0.0),
    });

    for (int i = 0; i < _entries.length; i++) {
      final e = _entries[i];
      var animations = _animationsFromIndex(i + 1);
      var currentOpacity = (e.animations['opacity'] as Tween<double>).evaluate(e.controller);
      var currentScale = (e.animations['scale'] as Tween<double>).evaluate(e.controller);
      var currentTranslate = (e.animations['translate'] as Tween<double>).evaluate(e.controller);
      e.controller.reset();
      e.animations['opacity'] = Tween<double>(begin: currentOpacity, end: animations[0]);
      e.animations['scale'] = Tween<double>(begin: currentScale, end: animations[1]);
      e.animations['translate'] = Tween<double>(begin: currentTranslate, end: animations[2]);
      e.controller.forward().whenComplete((){
        e.state = NotificationState.open;
      });
    }
    setState(() {
      _entries.insert(0, entry); // front is at index 0
    });

    entry.controller.forward().then((_){
      entry.state = NotificationState.open;
    });
  }

  void _removeById(String id) {
    var removeIndex = _entries.indexWhere((e) => e.id == id);
    var entry = _entries[removeIndex];
    if (entry.state == NotificationState.closing) {
      return;
    }

    // Play reverse animation and remove after complete
    final completer = Completer<void>();
    void statusListener(AnimationStatus s) {
      if (s == AnimationStatus.dismissed) {
        completer.complete();
      }
    }
    entry.autoCloseTimer?.cancel();
    entry.closeAnimationController.addStatusListener(statusListener);
    entry.closeAnimationController.reverse();
    setState(() {
      entry.state = NotificationState.closing;
    });
    var targetIndex = 0;
    for (var i = 0; i < _entries.length; i++) {
      final e = _entries[i];
       
      if (i > removeIndex) {
        var animations = _animationsFromIndex(targetIndex);
        var currentOpacity = (e.animations['opacity'] as Tween<double>).evaluate(e.controller);
        var currentScale = (e.animations['scale'] as Tween<double>).evaluate(e.controller);
        var currentTranslate = (e.animations['translate'] as Tween<double>).evaluate(e.controller);
        e.controller.reset();
        e.animations['opacity'] = Tween<double>(begin: currentOpacity, end: animations[0]);
        e.animations['scale'] = Tween<double>(begin: currentScale, end: animations[1]);
        e.animations['translate'] = Tween<double>(begin: currentTranslate, end: animations[2]);
        e.controller.forward();
      }
      if (e.state != NotificationState.closing) {
        targetIndex ++;
      }
    }
   
 
    completer.future.whenComplete(() {
      entry.closeAnimationController.removeStatusListener(statusListener);
      entry.closeAnimationController.dispose();
      entry.controller.dispose();
      setState(() {
        _entries.removeWhere((e) => e.id == id);
      });
    });
    
  }

  void _removeFront() {
    if (_entries.isEmpty) return;
    _removeById(_entries.first.id);
  }

  void _setExpanded(bool value) {
    if (_expanded == value) return;
    setState(() {
      _expanded = value;
    });
  }

  Future<void> _clearAll() async {
    if (_entries.isEmpty) return;

    if (!_expanded) {
      
    } else {
     
    }
  }

  // UI helpers ------------------------------------------------------------------
  Widget _buildCollapsed(BuildContext context) {
    if (_entries.isEmpty) return const SizedBox.shrink();

    final front = _entries.first;
    final back = _entries.skip(1).take(widget.maxStackCount).toList();

    // Stack layout: back cards then front
    final cardList = <Widget>[];

    for (var i = back.length - 1; i >= 0; i--) {
      cardList.add(
        IgnorePointer(
          child: _buildStackCard(context, back[i]),
        )
      );
    }

    // Front card
    cardList.add(_buildStackCard(context, front));

    final columnChildren = <Widget>[];

    // For top orientation: stack above, then buttons below
    if (widget.orientation == NotificationsOrientation.top) {
      columnChildren.add(Stack(children: cardList));
      columnChildren.add(const SizedBox(height: 8));
      if (_entries.length > 1) {
        columnChildren.add(_buildActionRow());
      }
    } else {
      // bottom: buttons first
      if (_entries.length > 1) {
        columnChildren.add(_buildActionRow());
      }
      columnChildren.add(const SizedBox(height: 8));
      columnChildren.add(Stack(children: cardList));
    }

    return Padding(
      padding: widget.padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: columnChildren,
      ),
    );
  }

  Widget _buildStackCard(BuildContext context, NotificationEntry entry) {
    final ac = entry.controller;
    final translate =( entry.animations['translate'] as Tween<double>).animate(CurvedAnimation(parent: ac, curve: Curves.easeOut));
    final fade = (entry.animations['opacity'] as Tween<double>).animate(CurvedAnimation(parent: ac, curve: Curves.easeOut));
    final scale = (entry.animations['scale'] as Tween<double>).animate(CurvedAnimation(parent: ac, curve: Curves.easeOut));
    Widget card = ScaleTransition(
      scale:  CurvedAnimation(parent: entry.closeAnimationController, curve: Curves.easeOut),
        child: Material(
          elevation: widget.cardElevation,
          borderRadius: BorderRadius.circular(12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: entry.builder(
              context,
              NotificationEntryController(
                id: entry.id,
                close: () => _removeById(entry.id),
              ),
            ),
          ),
        )
    );
  

    return AnimatedBuilder(
      animation: translate,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(0, translate.value),
          child: FadeTransition(opacity: fade, child: 
            ScaleTransition(
              scale: scale,
              child: card
            )
          ),
        );
      },
    );
    
  }

  // Widget _buildExpanded(BuildContext context) {
  //   return Padding(
  //     padding: widget.padding,
  //     child: Column(
  //       mainAxisSize: MainAxisSize.min,
  //       children: [
  //         if (widget.orientation == NotificationsOrientation.bottom) _buildActionRow(),
  //         ConstrainedBox(
  //           constraints: const BoxConstraints(maxHeight: 320),
  //           child: ListView.builder(
  //             shrinkWrap: true,
  //             itemCount: _entries.length,
  //             itemBuilder: (context, index) {
  //               final entry = _entries[index];
  //               return Padding(
  //                 padding: const EdgeInsets.symmetric(vertical: 6.0),
  //                 child: Material(
  //                   elevation: widget.cardElevation,
  //                   borderRadius: BorderRadius.circular(10),
  //                   child: ClipRRect(
  //                     borderRadius: BorderRadius.circular(10),
  //                     child: entry.builder(
  //                       context,
  //                       NotificationEntryController(
  //                         id: entry.id,
  //                         close: () => _removeById(entry.id),
  //                       ),
  //                     ),
  //                   ),
  //                 ),
  //               );
  //             },
  //           ),
  //         ),
  //         if (widget.orientation == NotificationsOrientation.top) _buildActionRow(),
  //       ],
  //     ),
  //   );
  // }

  Widget _buildActionRow() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ElevatedButton(
          onPressed: () => widget.controller.toggleExpand(),
          child: Text(_expanded ? 'Cerrar lista' : 'Mostrar todas'),
        ),
        const SizedBox(width: 8),
        ElevatedButton(
          onPressed: () => widget.controller.clearAll(),
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
          child: const Text('Eliminar todas'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Position the deck within a Column anchored to top or bottom via Align
    final content = AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: _expanded ? _buildCollapsed(context) : _buildCollapsed(context),
    );

    return Align(
      alignment: widget.orientation == NotificationsOrientation.top ? Alignment.topCenter : Alignment.bottomCenter,
      child: SafeArea(child: content),
    );
  }
}
