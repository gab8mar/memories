import 'package:flutter_riverpod/flutter_riverpod.dart';

class SelectionState {
  const SelectionState({
    this.active = false,
    this.selectedIds = const {},
  });

  final bool active;
  final Set<String> selectedIds;
}

class SelectionController extends Notifier<SelectionState> {
  @override
  SelectionState build() => const SelectionState();

  void start(String assetId) {
    state = SelectionState(active: true, selectedIds: {assetId});
  }

  void toggle(String assetId) {
    final next = Set<String>.from(state.selectedIds);
    if (!next.add(assetId)) {
      next.remove(assetId);
    }
    state = SelectionState(active: true, selectedIds: next);
  }

  void selectAll(Iterable<String> assetIds) {
    state = SelectionState(active: true, selectedIds: assetIds.toSet());
  }

  void clearSelectionOnly() {
    state = const SelectionState(active: true, selectedIds: {});
  }

  void exit() {
    state = const SelectionState();
  }
}

final gallerySelectionProvider =
    NotifierProvider<SelectionController, SelectionState>(
  SelectionController.new,
);
