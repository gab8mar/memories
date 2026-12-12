import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/features/gallery/data/gallery_repository.dart';
import 'package:photo_manager/photo_manager.dart';

class GalleryState {
  const GalleryState({
    this.items = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.album,
    this.error,
  });

  final List<AssetEntity> items;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final AssetPathEntity? album;
  final String? error;

  GalleryState copyWith({
    List<AssetEntity>? items,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    AssetPathEntity? album,
    String? error,
    bool clearError = false,
  }) {
    return GalleryState(
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      album: album ?? this.album,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class GalleryController extends Notifier<GalleryState> {
  bool _initialized = false;
  bool _isRefreshing = false;
  bool _pendingRefresh = false;

  @override
  GalleryState build() {
    if (!_initialized) {
      _initialized = true;
      Future.microtask(() => _runFetch(initial: true));
    }
    return const GalleryState(isLoading: true);
  }

  GalleryRepository get _repo => ref.read(galleryRepositoryProvider);

  Future<void> _runFetch({required bool initial}) async {
    if (_isRefreshing) {
      _pendingRefresh = true;
      return;
    }
    _isRefreshing = true;
    try {
      final batchSize = initial
          ? GalleryRepository.initialPageSize
          : (state.items.length > GalleryRepository.defaultPageSize
                ? state.items.length
                : GalleryRepository.defaultPageSize);
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final album = await _repo.getAllMediaAlbum();
          if (album == null) {
            state = const GalleryState(isLoading: false, hasMore: false);
            return;
          }
          final fetched = await _repo.fetchRange(
            album,
            start: 0,
            end: batchSize,
          );
          state = GalleryState(
            items: fetched,
            isLoading: false,
            hasMore: fetched.length >= batchSize,
            album: album,
          );
          return;
        } catch (e) {
          if (attempt == 0) {
            await Future<void>.delayed(const Duration(milliseconds: 350));
            continue;
          }
          final msg = friendlyErrorMessage(
            e,
            fallback: 'No se pudieron cargar tus fotos. Toca reintentar.',
          );
          if (initial || state.items.isEmpty) {
            state = GalleryState(
              isLoading: false,
              hasMore: false,
              error: msg,
            );
          } else {
            state = state.copyWith(isLoading: false, error: msg);
          }
        }
      }
    } finally {
      _isRefreshing = false;
      if (_pendingRefresh) {
        _pendingRefresh = false;
        unawaited(_runFetch(initial: false));
      }
    }
  }

  Future<void> refresh() => _runFetch(initial: false);

  Future<void> loadMore() async {
    final album = state.album;
    if (state.isLoading ||
        state.isLoadingMore ||
        !state.hasMore ||
        album == null) {
      return;
    }

    state = state.copyWith(isLoadingMore: true, clearError: true);
    final start = state.items.length;
    final end = start + GalleryRepository.defaultPageSize;
    try {
      final fetched = await _repo.fetchRange(album, start: start, end: end);
      final existingIds = state.items.map((e) => e.id).toSet();
      final uniqueNew =
          fetched.where((e) => !existingIds.contains(e.id)).toList();

      state = state.copyWith(
        items: [...state.items, ...uniqueNew],
        isLoadingMore: false,
        hasMore: fetched.length >= GalleryRepository.defaultPageSize,
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingMore: false,
        error: friendlyErrorMessage(
          e,
          fallback: 'No se pudieron cargar más elementos.',
        ),
      );
    }
  }
}

final galleryControllerProvider =
    NotifierProvider<GalleryController, GalleryState>(GalleryController.new);
